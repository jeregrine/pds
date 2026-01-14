defmodule Pds.Repo.StorageTest do
  use ExUnit.Case, async: true

  alias Pds.Repo.Storage
  alias Pds.Data.Cid

  setup do
    {:ok, storage} = Storage.start_link()

    on_exit(fn ->
      if Process.alive?(storage) do
        Storage.stop(storage)
      end
    end)

    {:ok, storage: storage}
  end

  describe "start_link/1" do
    test "starts with default options", %{storage: _} do
      {:ok, storage2} = Storage.start_link()
      assert is_pid(storage2)
      Storage.stop(storage2)
    end

    test "starts with a name", %{storage: _} do
      {:ok, storage2} = Storage.start_link(name: :test_storage)
      assert Process.whereis(:test_storage) == storage2
      Storage.stop(storage2)
    end
  end

  describe "put_block/3 and get_block/2" do
    test "stores and retrieves a block", %{storage: storage} do
      block = "test block content"
      cid = Cid.from_dag_cbor(block)

      assert :ok = Storage.put_block(storage, cid, block)
      assert {:ok, ^block} = Storage.get_block(storage, cid)
    end

    test "returns error for missing block", %{storage: storage} do
      cid = Cid.from_dag_cbor("nonexistent")
      assert {:error, :not_found} = Storage.get_block(storage, cid)
    end

    test "overwrites existing block", %{storage: storage} do
      block1 = "original content"
      block2 = "updated content"
      cid = Cid.from_dag_cbor(block1)

      Storage.put_block(storage, cid, block1)
      Storage.put_block(storage, cid, block2)

      assert {:ok, ^block2} = Storage.get_block(storage, cid)
    end
  end

  describe "has_block?/2" do
    test "returns true for existing block", %{storage: storage} do
      block = "test content"
      cid = Cid.from_dag_cbor(block)

      Storage.put_block(storage, cid, block)
      assert Storage.has_block?(storage, cid) == true
    end

    test "returns false for missing block", %{storage: storage} do
      cid = Cid.from_dag_cbor("missing")
      assert Storage.has_block?(storage, cid) == false
    end
  end

  describe "delete_block/2" do
    test "deletes an existing block", %{storage: storage} do
      block = "to be deleted"
      cid = Cid.from_dag_cbor(block)

      Storage.put_block(storage, cid, block)
      assert Storage.has_block?(storage, cid) == true

      Storage.delete_block(storage, cid)
      assert Storage.has_block?(storage, cid) == false
    end

    test "is no-op for missing block", %{storage: storage} do
      cid = Cid.from_dag_cbor("missing")
      assert :ok = Storage.delete_block(storage, cid)
    end
  end

  describe "get_all_blocks/1" do
    test "returns empty map for empty storage", %{storage: storage} do
      assert Storage.get_all_blocks(storage) == %{}
    end

    test "returns all stored blocks", %{storage: storage} do
      block1 = "content 1"
      block2 = "content 2"
      cid1 = Cid.from_dag_cbor(block1)
      cid2 = Cid.from_dag_cbor(block2)

      Storage.put_block(storage, cid1, block1)
      Storage.put_block(storage, cid2, block2)

      blocks = Storage.get_all_blocks(storage)
      assert map_size(blocks) == 2

      # Check blocks by hash since CID struct comparison needs hash matching
      cids = Map.keys(blocks) |> Enum.map(& &1.hash) |> Enum.sort()
      expected_cids = [cid1.hash, cid2.hash] |> Enum.sort()
      assert cids == expected_cids
    end
  end

  describe "import_blocks/2" do
    test "imports blocks from a map", %{storage: storage} do
      block1 = "imported 1"
      block2 = "imported 2"
      cid1 = Cid.from_dag_cbor(block1)
      cid2 = Cid.from_dag_cbor(block2)

      blocks = %{cid1 => block1, cid2 => block2}

      assert :ok = Storage.import_blocks(storage, blocks)
      assert {:ok, ^block1} = Storage.get_block(storage, cid1)
      assert {:ok, ^block2} = Storage.get_block(storage, cid2)
    end
  end

  describe "block_count/1" do
    test "returns 0 for empty storage", %{storage: storage} do
      assert Storage.block_count(storage) == 0
    end

    test "returns correct count", %{storage: storage} do
      for i <- 1..5 do
        block = "block #{i}"
        cid = Cid.from_dag_cbor(block)
        Storage.put_block(storage, cid, block)
      end

      assert Storage.block_count(storage) == 5
    end
  end

  describe "clear/1" do
    test "removes all blocks", %{storage: storage} do
      for i <- 1..3 do
        block = "block #{i}"
        cid = Cid.from_dag_cbor(block)
        Storage.put_block(storage, cid, block)
      end

      assert Storage.block_count(storage) == 3

      Storage.clear(storage)

      assert Storage.block_count(storage) == 0
    end
  end

  describe "persistence" do
    @tag :tmp_dir
    test "persists blocks to DETS", %{tmp_dir: tmp_dir} do
      dets_path = Path.join(tmp_dir, "test.dets")

      {:ok, storage1} = Storage.start_link(persist: true, dets_path: dets_path, name: :persist_test_1)

      block = "persistent content"
      cid = Cid.from_dag_cbor(block)

      Storage.put_block(storage1, cid, block)
      Storage.sync(storage1)
      Storage.stop(storage1)

      # Start a new storage instance with same DETS file
      {:ok, storage2} = Storage.start_link(persist: true, dets_path: dets_path, name: :persist_test_2)

      assert {:ok, ^block} = Storage.get_block(storage2, cid)
      Storage.stop(storage2)
    end
  end
end
