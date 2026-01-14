defmodule Pds.Repo.MstTest do
  use ExUnit.Case, async: true

  alias Pds.Repo.Mst
  alias Pds.Data.Cid

  describe "key_depth/1" do
    test "returns 0 for most keys" do
      # Most keys will have depth 0 (no leading zero pairs)
      assert Mst.key_depth("app.bsky.feed.post/abc123") == 0
      assert Mst.key_depth("com.atproto.repo/xyz") == 0
    end

    test "returns consistent depth for same key" do
      key = "test/key/12345"
      depth1 = Mst.key_depth(key)
      depth2 = Mst.key_depth(key)
      assert depth1 == depth2
    end
  end

  describe "count_leading_zero_pairs/1" do
    test "returns 0 for binary starting with non-zero" do
      assert Mst.count_leading_zero_pairs(<<0b11000000>>) == 0
      assert Mst.count_leading_zero_pairs(<<0b01000000>>) == 0
      assert Mst.count_leading_zero_pairs(<<0b10000000>>) == 0
    end

    test "returns 1 for one leading zero pair" do
      # 00xxxxxx = one leading zero pair
      assert Mst.count_leading_zero_pairs(<<0b00110000>>) == 1
      assert Mst.count_leading_zero_pairs(<<0b00100000>>) == 1
    end

    test "returns 2 for two leading zero pairs" do
      # 0000xxxx = two leading zero pairs
      assert Mst.count_leading_zero_pairs(<<0b00001100>>) == 2
      assert Mst.count_leading_zero_pairs(<<0b00001000>>) == 2
    end

    test "returns count across byte boundaries" do
      # First byte all zeros (4 pairs), second byte starts with 00
      assert Mst.count_leading_zero_pairs(<<0x00, 0b00110000>>) == 5
    end
  end

  describe "empty/0" do
    test "returns nil" do
      assert Mst.empty() == nil
    end
  end

  describe "from_sorted/1" do
    test "creates empty tree from empty list" do
      {root, blocks} = Mst.from_sorted([])
      assert root == nil
      assert blocks == %{}
    end

    test "creates tree with single entry" do
      value = Cid.from_dag_cbor("test value")
      {root, blocks} = Mst.from_sorted([{"mykey", value}])

      assert root != nil
      assert map_size(blocks) >= 1
      assert Map.has_key?(blocks, root)
    end

    test "creates tree with multiple entries" do
      v1 = Cid.from_dag_cbor("value1")
      v2 = Cid.from_dag_cbor("value2")
      v3 = Cid.from_dag_cbor("value3")

      entries = [
        {"app.bsky.feed/1", v1},
        {"app.bsky.feed/2", v2},
        {"app.bsky.graph/1", v3}
      ]

      {root, blocks} = Mst.from_sorted(entries)

      assert root != nil
      assert map_size(blocks) >= 1
    end
  end

  describe "insert/4" do
    test "inserts into empty tree" do
      value = Cid.from_dag_cbor("test value")
      {root, blocks} = Mst.insert(nil, "mykey", value, %{})

      assert root != nil
      assert map_size(blocks) >= 1
    end

    test "inserts multiple keys" do
      v1 = Cid.from_dag_cbor("value1")
      v2 = Cid.from_dag_cbor("value2")

      {root1, blocks1} = Mst.insert(nil, "key1", v1, %{})
      {root2, blocks2} = Mst.insert(root1, "key2", v2, blocks1)

      assert root2 != nil
      assert map_size(blocks2) >= map_size(blocks1)
    end

    test "updates existing key" do
      v1 = Cid.from_dag_cbor("value1")
      v2 = Cid.from_dag_cbor("value2")

      {root1, blocks1} = Mst.insert(nil, "key1", v1, %{})
      {root2, blocks2} = Mst.insert(root1, "key1", v2, blocks1)

      # Root should change since value changed
      assert root2 != nil
      # Should be able to look up the new value
      assert {:ok, found} = Mst.lookup(root2, "key1", blocks2)
      assert found.hash == v2.hash
    end
  end

  describe "lookup/3" do
    test "returns error for empty tree" do
      assert Mst.lookup(nil, "key", %{}) == :error
    end

    test "finds inserted key" do
      value = Cid.from_dag_cbor("test value")
      {root, blocks} = Mst.insert(nil, "mykey", value, %{})

      assert {:ok, found} = Mst.lookup(root, "mykey", blocks)
      assert found.hash == value.hash
    end

    test "returns error for missing key" do
      value = Cid.from_dag_cbor("test value")
      {root, blocks} = Mst.insert(nil, "mykey", value, %{})

      assert Mst.lookup(root, "otherkey", blocks) == :error
    end

    test "finds all inserted keys" do
      v1 = Cid.from_dag_cbor("value1")
      v2 = Cid.from_dag_cbor("value2")
      v3 = Cid.from_dag_cbor("value3")

      {root, blocks} =
        %{}
        |> then(&Mst.insert(nil, "aaa", v1, &1))
        |> then(fn {r, b} -> Mst.insert(r, "bbb", v2, b) end)
        |> then(fn {r, b} -> Mst.insert(r, "ccc", v3, b) end)

      assert {:ok, f1} = Mst.lookup(root, "aaa", blocks)
      assert {:ok, f2} = Mst.lookup(root, "bbb", blocks)
      assert {:ok, f3} = Mst.lookup(root, "ccc", blocks)

      assert f1.hash == v1.hash
      assert f2.hash == v2.hash
      assert f3.hash == v3.hash
    end
  end

  describe "delete/3" do
    test "deletes from empty tree" do
      {root, blocks} = Mst.delete(nil, "key", %{})
      assert root == nil
      assert blocks == %{}
    end

    test "deletes existing key" do
      value = Cid.from_dag_cbor("test value")
      {root1, blocks1} = Mst.insert(nil, "mykey", value, %{})
      {root2, blocks2} = Mst.delete(root1, "mykey", blocks1)

      # Tree may or may not be empty depending on structure
      # But key should not be found
      assert Mst.lookup(root2, "mykey", blocks2) == :error
    end

    test "delete of non-existent key is no-op" do
      value = Cid.from_dag_cbor("test value")
      {root1, blocks1} = Mst.insert(nil, "mykey", value, %{})
      {root2, blocks2} = Mst.delete(root1, "otherkey", blocks1)

      # Original key should still be found
      assert {:ok, _} = Mst.lookup(root2, "mykey", blocks2)
    end
  end

  describe "entries/2" do
    test "returns empty list for empty tree" do
      assert Mst.entries(nil, %{}) == []
    end

    test "returns all entries in sorted order" do
      v1 = Cid.from_dag_cbor("value1")
      v2 = Cid.from_dag_cbor("value2")
      v3 = Cid.from_dag_cbor("value3")

      # Insert in non-sorted order
      {root, blocks} =
        %{}
        |> then(&Mst.insert(nil, "ccc", v3, &1))
        |> then(fn {r, b} -> Mst.insert(r, "aaa", v1, b) end)
        |> then(fn {r, b} -> Mst.insert(r, "bbb", v2, b) end)

      entries = Mst.entries(root, blocks)

      assert length(entries) == 3
      keys = Enum.map(entries, fn {k, _v} -> k end)
      assert keys == ["aaa", "bbb", "ccc"]
    end
  end

  describe "diff/3" do
    test "diff of two empty trees" do
      {added, updated, deleted} = Mst.diff(nil, nil, %{})

      assert added == []
      assert updated == []
      assert deleted == []
    end

    test "diff shows additions" do
      v1 = Cid.from_dag_cbor("value1")
      {root, blocks} = Mst.insert(nil, "key1", v1, %{})

      {added, updated, deleted} = Mst.diff(nil, root, blocks)

      assert length(added) == 1
      assert updated == []
      assert deleted == []

      [{key, value}] = added
      assert key == "key1"
      assert value.hash == v1.hash
    end

    test "diff shows deletions" do
      v1 = Cid.from_dag_cbor("value1")
      {root, blocks} = Mst.insert(nil, "key1", v1, %{})

      {added, updated, deleted} = Mst.diff(root, nil, blocks)

      assert added == []
      assert updated == []
      assert length(deleted) == 1

      [{key, value}] = deleted
      assert key == "key1"
      assert value.hash == v1.hash
    end

    test "diff shows updates" do
      v1 = Cid.from_dag_cbor("value1")
      v2 = Cid.from_dag_cbor("value2")

      {root1, blocks1} = Mst.insert(nil, "key1", v1, %{})
      {root2, blocks2} = Mst.insert(root1, "key1", v2, blocks1)

      {added, updated, deleted} = Mst.diff(root1, root2, blocks2)

      assert added == []
      assert length(updated) == 1
      assert deleted == []

      [{key, old_val, new_val}] = updated
      assert key == "key1"
      assert old_val.hash == v1.hash
      assert new_val.hash == v2.hash
    end
  end

  describe "verify/2" do
    test "verifies empty tree" do
      assert Mst.verify(nil, %{}) == :ok
    end

    test "verifies valid tree" do
      v1 = Cid.from_dag_cbor("value1")
      v2 = Cid.from_dag_cbor("value2")

      {root, blocks} =
        %{}
        |> then(&Mst.insert(nil, "key1", v1, &1))
        |> then(fn {r, b} -> Mst.insert(r, "key2", v2, b) end)

      assert Mst.verify(root, blocks) == :ok
    end

    test "returns error for missing block" do
      fake_cid = Cid.from_dag_cbor("fake")
      assert {:error, {:missing_block, _}} = Mst.verify(fake_cid, %{})
    end
  end

  describe "roundtrip" do
    test "insert then lookup roundtrip" do
      keys = for i <- 1..20, do: "key/#{String.pad_leading(Integer.to_string(i), 3, "0")}"
      values = for k <- keys, do: Cid.from_dag_cbor("value for #{k}")
      entries = Enum.zip(keys, values)

      # Build tree by inserting all entries
      {root, blocks} =
        Enum.reduce(entries, {nil, %{}}, fn {k, v}, {r, b} ->
          Mst.insert(r, k, v, b)
        end)

      # Verify all entries can be looked up
      for {key, expected_value} <- entries do
        assert {:ok, found} = Mst.lookup(root, key, blocks)
        assert found.hash == expected_value.hash
      end
    end

    test "from_sorted produces same entries" do
      v1 = Cid.from_dag_cbor("v1")
      v2 = Cid.from_dag_cbor("v2")
      v3 = Cid.from_dag_cbor("v3")

      input = [
        {"aaa", v1},
        {"bbb", v2},
        {"ccc", v3}
      ]

      {root, blocks} = Mst.from_sorted(input)
      output = Mst.entries(root, blocks)

      assert length(output) == 3

      for {{in_k, in_v}, {out_k, out_v}} <- Enum.zip(input, output) do
        assert in_k == out_k
        assert in_v.hash == out_v.hash
      end
    end
  end
end
