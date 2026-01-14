defmodule Pds.Repo.Mst.NodeTest do
  use ExUnit.Case, async: true

  alias Pds.Repo.Mst.Node
  alias Pds.Data.Cid

  describe "new/0" do
    test "creates empty node" do
      node = Node.new()
      assert node.left == nil
      assert node.entries == []
    end
  end

  describe "new/2" do
    test "creates node with left and entries" do
      left_cid = Cid.from_dag_cbor("left")
      value_cid = Cid.from_dag_cbor("value")

      entry = Node.entry(0, "key", value_cid)
      node = Node.new(left_cid, [entry])

      assert node.left == left_cid
      assert length(node.entries) == 1
    end
  end

  describe "entry/4" do
    test "creates entry without tree" do
      value_cid = Cid.from_dag_cbor("value")
      entry = Node.entry(5, "suffix", value_cid)

      assert entry.prefix_len == 5
      assert entry.key_suffix == "suffix"
      assert entry.value == value_cid
      assert entry.tree == nil
    end

    test "creates entry with tree" do
      value_cid = Cid.from_dag_cbor("value")
      tree_cid = Cid.from_dag_cbor("tree")
      entry = Node.entry(0, "key", value_cid, tree_cid)

      assert entry.tree == tree_cid
    end
  end

  describe "to_cbor/1 and from_cbor/1" do
    test "roundtrip empty node" do
      node = Node.new()
      {:ok, bytes} = Node.to_cbor(node)
      {:ok, decoded} = Node.from_cbor(bytes)

      assert decoded.left == nil
      assert decoded.entries == []
    end

    test "roundtrip node with left subtree" do
      left_cid = Cid.from_dag_cbor("left subtree")
      node = Node.new(left_cid, [])

      {:ok, bytes} = Node.to_cbor(node)
      {:ok, decoded} = Node.from_cbor(bytes)

      assert decoded.left.hash == left_cid.hash
    end

    test "roundtrip node with entries" do
      value1 = Cid.from_dag_cbor("value1")
      value2 = Cid.from_dag_cbor("value2")
      tree_cid = Cid.from_dag_cbor("subtree")

      entries = [
        Node.entry(0, "apple", value1),
        Node.entry(2, "ple/record", value2, tree_cid)
      ]

      node = Node.new(nil, entries)
      {:ok, bytes} = Node.to_cbor(node)
      {:ok, decoded} = Node.from_cbor(bytes)

      assert length(decoded.entries) == 2
      [e1, e2] = decoded.entries

      assert e1.prefix_len == 0
      assert e1.key_suffix == "apple"
      assert e1.value.hash == value1.hash
      assert e1.tree == nil

      assert e2.prefix_len == 2
      assert e2.key_suffix == "ple/record"
      assert e2.value.hash == value2.hash
      assert e2.tree.hash == tree_cid.hash
    end
  end

  describe "expand_keys/1" do
    test "expands empty entries" do
      node = Node.new()
      assert Node.expand_keys(node) == []
    end

    test "expands single entry" do
      value = Cid.from_dag_cbor("value")
      node = Node.new(nil, [Node.entry(0, "mykey", value)])

      [{key, val_cid, tree}] = Node.expand_keys(node)
      assert key == "mykey"
      assert val_cid.hash == value.hash
      assert tree == nil
    end

    test "expands compressed entries" do
      v1 = Cid.from_dag_cbor("v1")
      v2 = Cid.from_dag_cbor("v2")
      v3 = Cid.from_dag_cbor("v3")

      # Keys: "app.bsky.feed/1", "app.bsky.feed/2", "app.bsky.graph/1"
      # Prefix lengths: 0, 14 (shares "app.bsky.feed/"), 9 (shares "app.bsky." with prev)
      entries = [
        Node.entry(0, "app.bsky.feed/1", v1),
        Node.entry(14, "2", v2),
        Node.entry(9, "graph/1", v3)
      ]

      node = Node.new(nil, entries)
      expanded = Node.expand_keys(node)

      assert [
               {"app.bsky.feed/1", _, _},
               {"app.bsky.feed/2", _, _},
               {"app.bsky.graph/1", _, _}
             ] = expanded
    end
  end

  describe "compress_keys/1" do
    test "compresses empty list" do
      assert Node.compress_keys([]) == []
    end

    test "compresses single key" do
      value = Cid.from_dag_cbor("value")
      entries = Node.compress_keys([{"mykey", value, nil}])

      assert [entry] = entries
      assert entry.prefix_len == 0
      assert entry.key_suffix == "mykey"
    end

    test "compresses multiple keys with common prefixes" do
      v1 = Cid.from_dag_cbor("v1")
      v2 = Cid.from_dag_cbor("v2")
      v3 = Cid.from_dag_cbor("v3")

      keys = [
        {"app.bsky.feed/1", v1, nil},
        {"app.bsky.feed/2", v2, nil},
        {"app.bsky.graph/1", v3, nil}
      ]

      entries = Node.compress_keys(keys)

      assert [e1, e2, e3] = entries

      # First entry: no prefix
      assert e1.prefix_len == 0
      assert e1.key_suffix == "app.bsky.feed/1"

      # Second entry: shares "app.bsky.feed/" (14 chars)
      assert e2.prefix_len == 14
      assert e2.key_suffix == "2"

      # Third entry: shares "app.bsky." (9 chars) with previous
      # Wait, "app.bsky.feed/2" vs "app.bsky.graph/1"
      # Common prefix is "app.bsky." = 9 chars
      assert e3.prefix_len == 9
      assert e3.key_suffix == "graph/1"
    end
  end

  describe "common_prefix_length/2" do
    test "returns 0 for no common prefix" do
      assert Node.common_prefix_length("abc", "xyz") == 0
    end

    test "returns length of common prefix" do
      assert Node.common_prefix_length("hello", "help") == 3
      assert Node.common_prefix_length("app.bsky.feed", "app.bsky.graph") == 9
    end

    test "handles empty strings" do
      assert Node.common_prefix_length("", "abc") == 0
      assert Node.common_prefix_length("abc", "") == 0
      assert Node.common_prefix_length("", "") == 0
    end

    test "handles identical strings" do
      assert Node.common_prefix_length("same", "same") == 4
    end
  end

  describe "empty?/1" do
    test "returns true for empty node" do
      assert Node.empty?(Node.new())
    end

    test "returns false for node with left" do
      left = Cid.from_dag_cbor("left")
      refute Node.empty?(Node.new(left, []))
    end

    test "returns false for node with entries" do
      value = Cid.from_dag_cbor("value")
      entry = Node.entry(0, "key", value)
      refute Node.empty?(Node.new(nil, [entry]))
    end
  end

  describe "entry_count/1" do
    test "returns 0 for empty node" do
      assert Node.entry_count(Node.new()) == 0
    end

    test "returns correct count" do
      v1 = Cid.from_dag_cbor("v1")
      v2 = Cid.from_dag_cbor("v2")

      entries = [
        Node.entry(0, "key1", v1),
        Node.entry(0, "key2", v2)
      ]

      node = Node.new(nil, entries)
      assert Node.entry_count(node) == 2
    end
  end

  describe "roundtrip expand/compress" do
    test "compress then expand returns original keys" do
      v1 = Cid.from_dag_cbor("v1")
      v2 = Cid.from_dag_cbor("v2")
      v3 = Cid.from_dag_cbor("v3")
      tree = Cid.from_dag_cbor("tree")

      original = [
        {"com.atproto.repo/abc123", v1, nil},
        {"com.atproto.repo/def456", v2, tree},
        {"com.atproto.sync/xyz789", v3, nil}
      ]

      entries = Node.compress_keys(original)
      node = Node.new(nil, entries)
      expanded = Node.expand_keys(node)

      assert length(expanded) == 3

      for {{orig_key, orig_val, orig_tree}, {exp_key, exp_val, exp_tree}} <-
            Enum.zip(original, expanded) do
        assert orig_key == exp_key
        assert orig_val.hash == exp_val.hash

        if orig_tree do
          assert orig_tree.hash == exp_tree.hash
        else
          assert exp_tree == nil
        end
      end
    end
  end
end
