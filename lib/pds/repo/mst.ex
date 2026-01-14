defmodule Pds.Repo.Mst do
  @moduledoc """
  Merkle Search Tree (MST) implementation for AT Protocol repositories.

  The MST is a deterministic search tree that allows for efficient
  key-value storage with cryptographic verification. Keys are distributed
  across tree levels based on the leading zero count of their SHA-256 hash.

  Key properties:
  - Fanout of 4 (2-bit prefix matching)
  - Keys at level N have N leading zero pairs in their hash
  - Deterministic structure for any given set of keys
  - Efficient diff computation between trees

  Reference: https://atproto.com/specs/repository#mst-structure
  """

  alias Pds.Data.Cid
  alias Pds.Repo.Mst.Node

  @type key :: binary()
  @type block_store :: %{Cid.t() => binary()}

  @doc """
  Calculate the tree depth (layer) for a given key.

  The depth is determined by counting leading zero pairs in the SHA-256 hash.
  Each pair of leading zero bits increases the depth by 1.

  ## Examples

      iex> Pds.Repo.Mst.key_depth("app.bsky.feed.post/abc123")
      0

  """
  @spec key_depth(binary()) :: non_neg_integer()
  def key_depth(key) when is_binary(key) do
    hash = :crypto.hash(:sha256, key)
    count_leading_zero_pairs(hash)
  end

  @doc """
  Count leading zero pairs (2-bit chunks) in a binary.

  Returns the number of consecutive 00 pairs from the start.
  """
  @spec count_leading_zero_pairs(binary()) :: non_neg_integer()
  def count_leading_zero_pairs(<<0::2, rest::bitstring>>) do
    1 + count_leading_zero_pairs(rest)
  end

  def count_leading_zero_pairs(_), do: 0

  @doc """
  Create an empty MST.

  Returns `nil` to represent an empty tree (no root node).
  """
  @spec empty() :: nil
  def empty, do: nil

  @doc """
  Create an MST from a sorted list of key-value pairs.

  Keys must be sorted lexicographically. Values are CIDs pointing to records.
  Returns `{root_cid, blocks}` where blocks is a map of CID -> CBOR bytes.

  ## Examples

      iex> v1 = Pds.Data.Cid.from_dag_cbor("record1")
      iex> v2 = Pds.Data.Cid.from_dag_cbor("record2")
      iex> {root, blocks} = Pds.Repo.Mst.from_sorted([{"key1", v1}, {"key2", v2}])
      iex> is_binary(Pds.Data.Cid.to_string(root))
      true

  """
  @spec from_sorted([{key(), Cid.t()}]) :: {Cid.t() | nil, block_store()}
  def from_sorted([]), do: {nil, %{}}

  def from_sorted(entries) when is_list(entries) do
    # Group entries by their depth
    blocks = %{}
    build_tree(entries, 0, blocks)
  end

  @doc """
  Insert a key-value pair into the MST.

  Returns `{new_root_cid, updated_blocks}`.
  """
  @spec insert(Cid.t() | nil, key(), Cid.t(), block_store()) ::
          {Cid.t(), block_store()}
  def insert(nil, key, value, blocks) do
    # Empty tree - create a single-entry root
    depth = key_depth(key)
    create_single_entry_tree(key, value, depth, blocks)
  end

  def insert(root_cid, key, value, blocks) do
    key_layer = key_depth(key)
    do_insert(root_cid, key, value, key_layer, 0, blocks)
  end

  @doc """
  Delete a key from the MST.

  Returns `{new_root_cid, updated_blocks}` where root may be nil if tree becomes empty.
  """
  @spec delete(Cid.t() | nil, key(), block_store()) :: {Cid.t() | nil, block_store()}
  def delete(nil, _key, blocks), do: {nil, blocks}

  def delete(root_cid, key, blocks) do
    key_layer = key_depth(key)
    do_delete(root_cid, key, key_layer, 0, blocks)
  end

  @doc """
  Look up a value by key in the MST.

  Returns `{:ok, value_cid}` if found, `:error` otherwise.
  """
  @spec lookup(Cid.t() | nil, key(), block_store()) :: {:ok, Cid.t()} | :error
  def lookup(nil, _key, _blocks), do: :error

  def lookup(root_cid, key, blocks) do
    key_layer = key_depth(key)
    do_lookup(root_cid, key, key_layer, 0, blocks)
  end

  @doc """
  Get all key-value pairs from the MST in sorted order.

  Returns a list of `{key, value_cid}` tuples.
  """
  @spec entries(Cid.t() | nil, block_store()) :: [{key(), Cid.t()}]
  def entries(nil, _blocks), do: []

  def entries(root_cid, blocks) do
    collect_entries(root_cid, blocks)
    |> Enum.sort_by(fn {k, _v} -> k end)
  end

  @doc """
  Compute the diff between two MSTs.

  Returns `{added, updated, deleted}` where:
  - added: keys present in new but not old
  - updated: keys present in both but with different values
  - deleted: keys present in old but not new
  """
  @spec diff(Cid.t() | nil, Cid.t() | nil, block_store()) ::
          {[{key(), Cid.t()}], [{key(), Cid.t(), Cid.t()}], [{key(), Cid.t()}]}
  def diff(old_root, new_root, blocks) do
    old_entries = entries(old_root, blocks) |> Map.new()
    new_entries = entries(new_root, blocks) |> Map.new()

    added =
      new_entries
      |> Enum.filter(fn {k, _v} -> not Map.has_key?(old_entries, k) end)
      |> Enum.sort()

    deleted =
      old_entries
      |> Enum.filter(fn {k, _v} -> not Map.has_key?(new_entries, k) end)
      |> Enum.sort()

    updated =
      new_entries
      |> Enum.filter(fn {k, v} ->
        case Map.get(old_entries, k) do
          nil -> false
          old_v -> old_v.hash != v.hash
        end
      end)
      |> Enum.map(fn {k, v} -> {k, Map.get(old_entries, k), v} end)
      |> Enum.sort()

    {added, updated, deleted}
  end

  @doc """
  Verify the integrity of an MST by checking all CID references.

  Returns `:ok` if valid, `{:error, reason}` otherwise.
  """
  @spec verify(Cid.t() | nil, block_store()) :: :ok | {:error, term()}
  def verify(nil, _blocks), do: :ok

  def verify(root_cid, blocks) do
    case Map.get(blocks, root_cid) do
      nil ->
        {:error, {:missing_block, root_cid}}

      bytes ->
        # Verify CID matches content
        computed_cid = Cid.from_dag_cbor(bytes)

        if computed_cid.hash == root_cid.hash do
          verify_node(bytes, blocks)
        else
          {:error, {:cid_mismatch, root_cid, computed_cid}}
        end
    end
  end

  # Private implementation

  defp build_tree([], _layer, blocks) do
    {nil, blocks}
  end

  defp build_tree(entries, layer, blocks) do
    # Separate entries that belong at this layer vs deeper
    {at_layer, deeper} =
      Enum.split_with(entries, fn {key, _value} ->
        key_depth(key) == layer
      end)

    # Build subtrees for entries that go deeper
    {subtree_links, blocks} = build_subtrees(deeper, layer + 1, blocks)

    # Merge layer entries with subtree links
    {node, blocks} = create_node(at_layer, subtree_links, blocks)

    if Node.empty?(node) and map_size(subtree_links) == 0 do
      {nil, blocks}
    else
      # Serialize and store node
      {:ok, node_bytes} = Node.to_cbor(node)
      node_cid = Cid.from_dag_cbor(node_bytes)
      blocks = Map.put(blocks, node_cid, node_bytes)

      {node_cid, blocks}
    end
  end

  defp build_subtrees(entries, layer, blocks) do
    # Group entries by their position relative to keys at current layer
    # For simplicity, we'll build one subtree containing all deeper entries
    if Enum.empty?(entries) do
      {%{}, blocks}
    else
      {subtree_cid, blocks} = build_tree(entries, layer, blocks)

      if subtree_cid do
        {%{left: subtree_cid}, blocks}
      else
        {%{}, blocks}
      end
    end
  end

  defp create_node(layer_entries, subtree_links, blocks) do
    # Convert layer entries to node entries with proper compression
    expanded =
      Enum.map(layer_entries, fn {key, value} ->
        {key, value, nil}
      end)

    entries = Node.compress_keys(expanded)

    left = Map.get(subtree_links, :left)
    node = Node.new(left, entries)

    {node, blocks}
  end

  defp create_single_entry_tree(key, value, target_depth, blocks) do
    # Create nodes from root down to target depth
    create_path_to_key(key, value, 0, target_depth, blocks)
  end

  defp create_path_to_key(key, value, current_depth, target_depth, blocks)
       when current_depth == target_depth do
    # At the target depth - create node with the entry
    entry = Node.entry(0, key, value)
    node = Node.new(nil, [entry])
    {:ok, node_bytes} = Node.to_cbor(node)
    node_cid = Cid.from_dag_cbor(node_bytes)
    {node_cid, Map.put(blocks, node_cid, node_bytes)}
  end

  defp create_path_to_key(key, value, current_depth, target_depth, blocks) do
    # Create child node first
    {child_cid, blocks} =
      create_path_to_key(key, value, current_depth + 1, target_depth, blocks)

    # Create node at this level with child as left subtree
    node = Node.new(child_cid, [])
    {:ok, node_bytes} = Node.to_cbor(node)
    node_cid = Cid.from_dag_cbor(node_bytes)
    {node_cid, Map.put(blocks, node_cid, node_bytes)}
  end

  defp do_insert(node_cid, key, value, key_layer, current_layer, blocks) do
    node_bytes = Map.fetch!(blocks, node_cid)
    {:ok, node} = Node.from_cbor(node_bytes)

    cond do
      key_layer > current_layer ->
        # Key belongs in a subtree
        insert_into_subtree(node, key, value, key_layer, current_layer, blocks)

      key_layer == current_layer ->
        # Key belongs at this level
        insert_at_level(node, key, value, blocks)

      true ->
        # Should not happen - key_layer < current_layer means we went too deep
        raise "Invalid tree structure: key_layer #{key_layer} < current_layer #{current_layer}"
    end
  end

  defp insert_into_subtree(node, key, value, key_layer, current_layer, blocks) do
    # Find appropriate subtree based on key position
    expanded = Node.expand_keys(node)

    # Find where the key would be inserted
    {left_entries, right_entries} =
      Enum.split_while(expanded, fn {k, _v, _t} -> k < key end)

    # Determine which subtree to use
    subtree_cid =
      case right_entries do
        [] ->
          # Key goes after all entries - use last entry's tree or nil
          case List.last(left_entries) do
            nil -> node.left
            {_k, _v, tree} -> tree || node.left
          end

        [{_k, _v, _t} | _] ->
          # Key goes before some entries
          case List.last(left_entries) do
            nil -> node.left
            {_k, _v, tree} -> tree
          end
      end

    # Insert into the subtree (create new if nil)
    {new_subtree_cid, blocks} =
      if subtree_cid do
        do_insert(subtree_cid, key, value, key_layer, current_layer + 1, blocks)
      else
        create_path_to_key(key, value, current_layer + 1, key_layer, blocks)
      end

    # Rebuild node with updated subtree reference
    rebuild_node_with_subtree(
      node,
      expanded,
      left_entries,
      right_entries,
      new_subtree_cid,
      blocks
    )
  end

  defp insert_at_level(node, key, value, blocks) do
    expanded = Node.expand_keys(node)

    # Check if key already exists
    existing_idx = Enum.find_index(expanded, fn {k, _v, _t} -> k == key end)

    new_expanded =
      if existing_idx do
        # Update existing entry
        List.update_at(expanded, existing_idx, fn {k, _v, t} -> {k, value, t} end)
      else
        # Insert new entry in sorted position
        {before, after_} = Enum.split_while(expanded, fn {k, _v, _t} -> k < key end)
        before ++ [{key, value, nil}] ++ after_
      end

    # Rebuild node
    entries = Node.compress_keys(new_expanded)
    new_node = Node.new(node.left, entries)
    {:ok, node_bytes} = Node.to_cbor(new_node)
    node_cid = Cid.from_dag_cbor(node_bytes)
    {node_cid, Map.put(blocks, node_cid, node_bytes)}
  end

  defp rebuild_node_with_subtree(_node, _expanded, [], right_entries, new_subtree_cid, blocks) do
    # New subtree goes to left position
    new_expanded =
      Enum.map(right_entries, fn {k, v, t} ->
        {k, v, t}
      end)

    entries = Node.compress_keys(new_expanded)
    new_node = Node.new(new_subtree_cid, entries)
    {:ok, node_bytes} = Node.to_cbor(new_node)
    node_cid = Cid.from_dag_cbor(node_bytes)
    {node_cid, Map.put(blocks, node_cid, node_bytes)}
  end

  defp rebuild_node_with_subtree(node, _expanded, left_entries, right_entries, new_subtree_cid, blocks) do
    # Update the last left entry's tree pointer
    {prefix, [last]} = Enum.split(left_entries, -1)
    {last_key, last_value, _old_tree} = last
    updated_last = {last_key, last_value, new_subtree_cid}

    new_expanded = prefix ++ [updated_last] ++ right_entries
    entries = Node.compress_keys(new_expanded)
    new_node = Node.new(node.left, entries)
    {:ok, node_bytes} = Node.to_cbor(new_node)
    node_cid = Cid.from_dag_cbor(node_bytes)
    {node_cid, Map.put(blocks, node_cid, node_bytes)}
  end

  defp do_delete(node_cid, key, key_layer, current_layer, blocks) do
    node_bytes = Map.fetch!(blocks, node_cid)
    {:ok, node} = Node.from_cbor(node_bytes)

    cond do
      key_layer > current_layer ->
        # Key is in a subtree
        delete_from_subtree(node, key, key_layer, current_layer, blocks)

      key_layer == current_layer ->
        # Key is at this level
        delete_at_level(node, key, blocks)

      true ->
        # Key not found at expected level
        {node_cid, blocks}
    end
  end

  defp delete_from_subtree(node, key, key_layer, current_layer, blocks) do
    expanded = Node.expand_keys(node)

    {left_entries, right_entries} =
      Enum.split_while(expanded, fn {k, _v, _t} -> k < key end)

    subtree_cid =
      case right_entries do
        [] ->
          case List.last(left_entries) do
            nil -> node.left
            {_k, _v, tree} -> tree || node.left
          end

        [{_k, _v, _t} | _] ->
          case List.last(left_entries) do
            nil -> node.left
            {_k, _v, tree} -> tree
          end
      end

    if subtree_cid do
      {new_subtree_cid, blocks} =
        do_delete(subtree_cid, key, key_layer, current_layer + 1, blocks)

      rebuild_node_with_subtree(
        node,
        expanded,
        left_entries,
        right_entries,
        new_subtree_cid,
        blocks
      )
    else
      # Key not found - return the current node unchanged
      {:ok, node_bytes} = Node.to_cbor(node)
      {Cid.from_dag_cbor(node_bytes), blocks}
    end
  end

  defp delete_at_level(node, key, blocks) do
    expanded = Node.expand_keys(node)

    # Remove the key if it exists
    new_expanded = Enum.reject(expanded, fn {k, _v, _t} -> k == key end)

    if length(new_expanded) == length(expanded) do
      # Key was not found
      {:ok, node_bytes} = Node.to_cbor(node)
      {Cid.from_dag_cbor(node_bytes), blocks}
    else
      # Rebuild node without the key
      if Enum.empty?(new_expanded) and node.left == nil do
        {nil, blocks}
      else
        entries = Node.compress_keys(new_expanded)
        new_node = Node.new(node.left, entries)
        {:ok, node_bytes} = Node.to_cbor(new_node)
        node_cid = Cid.from_dag_cbor(node_bytes)
        {node_cid, Map.put(blocks, node_cid, node_bytes)}
      end
    end
  end

  defp do_lookup(node_cid, key, key_layer, current_layer, blocks) do
    node_bytes = Map.fetch!(blocks, node_cid)
    {:ok, node} = Node.from_cbor(node_bytes)

    cond do
      key_layer > current_layer ->
        # Key is in a subtree
        lookup_in_subtree(node, key, key_layer, current_layer, blocks)

      key_layer == current_layer ->
        # Key should be at this level
        lookup_at_level(node, key)

      true ->
        :error
    end
  end

  defp lookup_in_subtree(node, key, key_layer, current_layer, blocks) do
    expanded = Node.expand_keys(node)

    {left_entries, right_entries} =
      Enum.split_while(expanded, fn {k, _v, _t} -> k < key end)

    subtree_cid =
      case right_entries do
        [] ->
          case List.last(left_entries) do
            nil -> node.left
            {_k, _v, tree} -> tree || node.left
          end

        [{_k, _v, _t} | _] ->
          case List.last(left_entries) do
            nil -> node.left
            {_k, _v, tree} -> tree
          end
      end

    if subtree_cid do
      do_lookup(subtree_cid, key, key_layer, current_layer + 1, blocks)
    else
      :error
    end
  end

  defp lookup_at_level(node, key) do
    expanded = Node.expand_keys(node)

    case Enum.find(expanded, fn {k, _v, _t} -> k == key end) do
      {_k, value, _t} -> {:ok, value}
      nil -> :error
    end
  end

  defp collect_entries(node_cid, blocks) do
    node_bytes = Map.fetch!(blocks, node_cid)
    {:ok, node} = Node.from_cbor(node_bytes)

    # Get entries from left subtree
    left_entries =
      if node.left do
        collect_entries(node.left, blocks)
      else
        []
      end

    # Get entries from this node and recurse into right subtrees
    node_entries =
      node
      |> Node.expand_keys()
      |> Enum.flat_map(fn {key, value, tree} ->
        tree_entries =
          if tree do
            collect_entries(tree, blocks)
          else
            []
          end

        [{key, value} | tree_entries]
      end)

    left_entries ++ node_entries
  end

  defp verify_node(bytes, blocks) do
    case Node.from_cbor(bytes) do
      {:ok, node} ->
        # Verify left subtree
        with :ok <- verify_subtree(node.left, blocks),
             :ok <- verify_entries(node.entries, blocks) do
          :ok
        end

      {:error, reason} ->
        {:error, {:invalid_node, reason}}
    end
  end

  defp verify_subtree(nil, _blocks), do: :ok

  defp verify_subtree(cid, blocks) do
    verify(cid, blocks)
  end

  defp verify_entries(entries, blocks) do
    Enum.reduce_while(entries, :ok, fn entry, :ok ->
      case verify_subtree(entry.tree, blocks) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end
end
