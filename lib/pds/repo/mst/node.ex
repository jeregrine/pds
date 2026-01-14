defmodule Pds.Repo.Mst.Node do
  @moduledoc """
  MST (Merkle Search Tree) node structure for AT Protocol repositories.

  Nodes are stored as DAG-CBOR with the following structure:
  - `l`: Optional CID link to left subtree (keys < first entry)
  - `e`: Array of entries, each with:
    - `p`: Prefix length (bytes shared with previous key)
    - `k`: Key suffix (remaining bytes after prefix)
    - `v`: CID link to the record value
    - `t`: Optional CID link to right subtree

  Keys are compressed using prefix elision - each entry stores only
  the bytes that differ from the previous key.
  """

  alias Pds.Data.{Cbor, Cid}

  defstruct [:left, :entries]

  @type entry :: %{
          prefix_len: non_neg_integer(),
          key_suffix: binary(),
          value: Cid.t(),
          tree: Cid.t() | nil
        }

  @type t :: %__MODULE__{
          left: Cid.t() | nil,
          entries: [entry()]
        }

  @doc """
  Create a new empty MST node.
  """
  @spec new() :: t()
  def new do
    %__MODULE__{left: nil, entries: []}
  end

  @doc """
  Create a node with a left subtree and entries.
  """
  @spec new(Cid.t() | nil, [entry()]) :: t()
  def new(left, entries) do
    %__MODULE__{left: left, entries: entries}
  end

  @doc """
  Create an entry for the MST.
  """
  @spec entry(non_neg_integer(), binary(), Cid.t(), Cid.t() | nil) :: entry()
  def entry(prefix_len, key_suffix, value, tree \\ nil) do
    %{
      prefix_len: prefix_len,
      key_suffix: key_suffix,
      value: value,
      tree: tree
    }
  end

  @doc """
  Encode a node to DAG-CBOR bytes.

  Returns `{:ok, bytes}` or `{:error, reason}`.
  """
  @spec to_cbor(t()) :: {:ok, binary()} | {:error, term()}
  def to_cbor(%__MODULE__{left: left, entries: entries}) do
    # Build the CBOR map with single-character keys
    data = %{}

    data =
      if left do
        Map.put(data, "l", left)
      else
        data
      end

    data =
      if entries != [] do
        encoded_entries =
          Enum.map(entries, fn e ->
            entry_map = %{
              "p" => e.prefix_len,
              "k" => e.key_suffix,
              "v" => e.value
            }

            if e.tree do
              Map.put(entry_map, "t", e.tree)
            else
              entry_map
            end
          end)

        Map.put(data, "e", encoded_entries)
      else
        data
      end

    Cbor.encode(data)
  end

  @doc """
  Encode a node to DAG-CBOR bytes, raising on error.
  """
  @spec to_cbor!(t()) :: binary()
  def to_cbor!(%__MODULE__{} = node) do
    case to_cbor(node) do
      {:ok, bytes} -> bytes
      {:error, reason} -> raise "Failed to encode MST node: #{inspect(reason)}"
    end
  end

  @doc """
  Decode a node from DAG-CBOR bytes.
  """
  @spec from_cbor(binary()) :: {:ok, t()} | {:error, term()}
  def from_cbor(bytes) when is_binary(bytes) do
    case Cbor.decode(bytes) do
      {:ok, data} when is_map(data) ->
        parse_node(data)

      {:ok, _} ->
        {:error, :invalid_node_structure}

      {:error, _} = error ->
        error
    end
  end

  defp parse_node(data) do
    left = Map.get(data, "l")

    entries =
      data
      |> Map.get("e", [])
      |> Enum.map(fn e ->
        %{
          prefix_len: Map.get(e, "p", 0),
          key_suffix: Map.get(e, "k", <<>>),
          value: Map.fetch!(e, "v"),
          tree: Map.get(e, "t")
        }
      end)

    {:ok, %__MODULE__{left: left, entries: entries}}
  rescue
    e -> {:error, {:parse_error, e}}
  end

  @doc """
  Expand compressed keys in entries to full keys.

  Returns a list of `{full_key, value_cid, tree_cid}` tuples.
  """
  @spec expand_keys(t()) :: [{binary(), Cid.t(), Cid.t() | nil}]
  def expand_keys(%__MODULE__{entries: entries}) do
    {expanded, _} =
      Enum.reduce(entries, {[], <<>>}, fn entry, {acc, prev_key} ->
        # Reconstruct full key from prefix + suffix
        prefix = binary_part(prev_key, 0, min(entry.prefix_len, byte_size(prev_key)))
        full_key = prefix <> entry.key_suffix
        {[{full_key, entry.value, entry.tree} | acc], full_key}
      end)

    Enum.reverse(expanded)
  end

  @doc """
  Compress full keys into prefix-elided entries.

  Takes a list of `{key, value_cid, tree_cid}` tuples (must be sorted by key).
  """
  @spec compress_keys([{binary(), Cid.t(), Cid.t() | nil}]) :: [entry()]
  def compress_keys(key_value_trees) do
    {entries, _} =
      Enum.reduce(key_value_trees, {[], <<>>}, fn {key, value, tree}, {acc, prev_key} ->
        prefix_len = common_prefix_length(prev_key, key)
        suffix = binary_part(key, prefix_len, byte_size(key) - prefix_len)

        entry = %{
          prefix_len: prefix_len,
          key_suffix: suffix,
          value: value,
          tree: tree
        }

        {[entry | acc], key}
      end)

    Enum.reverse(entries)
  end

  @doc """
  Calculate the common prefix length between two binaries.
  """
  @spec common_prefix_length(binary(), binary()) :: non_neg_integer()
  def common_prefix_length(a, b) do
    do_common_prefix(a, b, 0)
  end

  defp do_common_prefix(<<c, rest_a::binary>>, <<c, rest_b::binary>>, len) do
    do_common_prefix(rest_a, rest_b, len + 1)
  end

  defp do_common_prefix(_, _, len), do: len

  @doc """
  Check if a node is empty (no left subtree and no entries).
  """
  @spec empty?(t()) :: boolean()
  def empty?(%__MODULE__{left: nil, entries: []}), do: true
  def empty?(_), do: false

  @doc """
  Count the number of entries in a node.
  """
  @spec entry_count(t()) :: non_neg_integer()
  def entry_count(%__MODULE__{entries: entries}), do: length(entries)
end
