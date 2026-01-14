defmodule Pds.Repo.IntegrationTest do
  @moduledoc """
  Integration tests for the repository core (Phase 2).

  Tests the complete flow of creating a repository, adding records,
  creating commits, and exporting to CAR format.
  """
  use ExUnit.Case, async: true

  alias Pds.Data.{Car, Cbor, Cid}
  alias Pds.Repo.{Commit, Mst, Storage}
  alias Pds.Crypto.Key

  describe "repository workflow" do
    setup do
      {:ok, storage} = Storage.start_link()
      key = Key.generate(:secp256k1)
      did = "did:plc:test123abc"

      on_exit(fn ->
        if Process.alive?(storage) do
          Storage.stop(storage)
        end
      end)

      {:ok, storage: storage, key: key, did: did}
    end

    test "create empty repo, add records, commit", %{storage: storage, key: key, did: did} do
      # Start with empty MST
      root = nil
      blocks = %{}

      # Create some records
      record1 = %{"text" => "Hello, world!", "createdAt" => "2024-01-01T00:00:00Z"}
      record2 = %{"text" => "Second post", "createdAt" => "2024-01-02T00:00:00Z"}

      {:ok, record1_bytes} = Cbor.encode(record1)
      {:ok, record2_bytes} = Cbor.encode(record2)

      record1_cid = Cid.from_dag_cbor(record1_bytes)
      record2_cid = Cid.from_dag_cbor(record2_bytes)

      # Store record blocks
      Storage.put_block(storage, record1_cid, record1_bytes)
      Storage.put_block(storage, record2_cid, record2_bytes)
      blocks = Map.put(blocks, record1_cid, record1_bytes)
      blocks = Map.put(blocks, record2_cid, record2_bytes)

      # Insert records into MST
      {root, blocks} = Mst.insert(root, "app.bsky.feed.post/abc123", record1_cid, blocks)
      {root, blocks} = Mst.insert(root, "app.bsky.feed.post/def456", record2_cid, blocks)

      # Verify records can be looked up
      assert {:ok, found1} = Mst.lookup(root, "app.bsky.feed.post/abc123", blocks)
      assert {:ok, found2} = Mst.lookup(root, "app.bsky.feed.post/def456", blocks)
      assert found1.hash == record1_cid.hash
      assert found2.hash == record2_cid.hash

      # Create a commit
      commit = Commit.new(did, root)
      {:ok, signed_commit} = Commit.sign(commit, key)

      # Verify the commit
      assert Commit.verify(signed_commit, key)

      # Store commit block
      {:ok, commit_bytes} = Commit.to_cbor(signed_commit)
      commit_cid = Cid.from_dag_cbor(commit_bytes)
      blocks = Map.put(blocks, commit_cid, commit_bytes)

      # Import all blocks into storage
      Storage.import_blocks(storage, blocks)

      # Verify storage has all blocks
      assert Storage.block_count(storage) > 0
      assert Storage.has_block?(storage, commit_cid)
      assert Storage.has_block?(storage, record1_cid)
      assert Storage.has_block?(storage, record2_cid)
    end

    test "export repo to CAR file", %{storage: storage, key: key, did: did} do
      # Build a small repo
      record = %{"text" => "Test record"}
      {:ok, record_bytes} = Cbor.encode(record)
      record_cid = Cid.from_dag_cbor(record_bytes)

      blocks = %{record_cid => record_bytes}

      {root, blocks} = Mst.insert(nil, "test/record/1", record_cid, blocks)

      commit = Commit.new(did, root)
      {:ok, signed_commit} = Commit.sign(commit, key)
      {:ok, commit_bytes} = Commit.to_cbor(signed_commit)
      commit_cid = Cid.from_dag_cbor(commit_bytes)
      blocks = Map.put(blocks, commit_cid, commit_bytes)

      # Export to CAR
      {:ok, car_bytes} = Car.encode([commit_cid], blocks)

      # Verify CAR can be decoded
      {:ok, roots, decoded_blocks} = Car.decode(car_bytes)

      assert length(roots) == 1
      [decoded_root] = roots
      assert decoded_root.hash == commit_cid.hash

      # Verify all blocks are in the CAR
      assert map_size(decoded_blocks) == map_size(blocks)
    end

    test "modify repo and create new commit", %{storage: storage, key: key, did: did} do
      # Create initial commit
      record1 = %{"text" => "Initial"}
      {:ok, record1_bytes} = Cbor.encode(record1)
      record1_cid = Cid.from_dag_cbor(record1_bytes)

      blocks = %{record1_cid => record1_bytes}
      {root1, blocks} = Mst.insert(nil, "test/1", record1_cid, blocks)

      commit1 = Commit.new(did, root1)
      {:ok, signed_commit1} = Commit.sign(commit1, key)
      {:ok, commit1_bytes} = Commit.to_cbor(signed_commit1)
      commit1_cid = Cid.from_dag_cbor(commit1_bytes)
      blocks = Map.put(blocks, commit1_cid, commit1_bytes)

      # Add another record
      record2 = %{"text" => "Second"}
      {:ok, record2_bytes} = Cbor.encode(record2)
      record2_cid = Cid.from_dag_cbor(record2_bytes)
      blocks = Map.put(blocks, record2_cid, record2_bytes)

      {root2, blocks} = Mst.insert(root1, "test/2", record2_cid, blocks)

      # Create second commit with prev reference
      commit2 = Commit.new(did, root2, prev: commit1_cid)
      {:ok, signed_commit2} = Commit.sign(commit2, key)

      # Verify the chain
      assert signed_commit2.prev.hash == commit1_cid.hash
      assert Commit.verify(signed_commit2, key)

      # Compute diff between commits
      {added, updated, deleted} = Mst.diff(root1, root2, blocks)

      assert length(added) == 1
      [{added_key, added_val}] = added
      assert added_key == "test/2"
      assert added_val.hash == record2_cid.hash

      assert updated == []
      assert deleted == []
    end

    test "delete record from repo", %{storage: storage, key: key, did: did} do
      # Create repo with two records
      r1 = %{"text" => "Record 1"}
      r2 = %{"text" => "Record 2"}

      {:ok, r1_bytes} = Cbor.encode(r1)
      {:ok, r2_bytes} = Cbor.encode(r2)

      r1_cid = Cid.from_dag_cbor(r1_bytes)
      r2_cid = Cid.from_dag_cbor(r2_bytes)

      blocks = %{r1_cid => r1_bytes, r2_cid => r2_bytes}

      {root, blocks} = Mst.insert(nil, "rec/1", r1_cid, blocks)
      {root, blocks} = Mst.insert(root, "rec/2", r2_cid, blocks)

      # Verify both records exist
      assert {:ok, _} = Mst.lookup(root, "rec/1", blocks)
      assert {:ok, _} = Mst.lookup(root, "rec/2", blocks)

      # Delete one record
      {new_root, blocks} = Mst.delete(root, "rec/1", blocks)

      # Verify deletion
      assert Mst.lookup(new_root, "rec/1", blocks) == :error
      assert {:ok, _} = Mst.lookup(new_root, "rec/2", blocks)

      # Compute diff
      {added, updated, deleted} = Mst.diff(root, new_root, blocks)

      assert added == []
      assert updated == []
      assert length(deleted) == 1
      [{deleted_key, _}] = deleted
      assert deleted_key == "rec/1"
    end

    test "repo with many records", %{storage: storage, key: key, did: did} do
      # Create 100 records
      records =
        for i <- 1..100 do
          key = "app.bsky.feed.post/#{String.pad_leading(Integer.to_string(i), 5, "0")}"
          record = %{"text" => "Post #{i}", "index" => i}
          {:ok, bytes} = Cbor.encode(record)
          cid = Cid.from_dag_cbor(bytes)
          {key, cid, bytes}
        end

      # Build blocks map and insert into MST
      {root, blocks} =
        Enum.reduce(records, {nil, %{}}, fn {key, cid, bytes}, {root, blocks} ->
          blocks = Map.put(blocks, cid, bytes)
          Mst.insert(root, key, cid, blocks)
        end)

      # Verify all records can be looked up
      for {key, cid, _} <- records do
        assert {:ok, found} = Mst.lookup(root, key, blocks)
        assert found.hash == cid.hash
      end

      # Verify entries are returned in sorted order
      entries = Mst.entries(root, blocks)
      assert length(entries) == 100

      keys = Enum.map(entries, fn {k, _} -> k end)
      assert keys == Enum.sort(keys)

      # Create and verify commit
      commit = Commit.new(did, root)
      {:ok, signed} = Commit.sign(commit, key)
      assert Commit.verify(signed, key)

      # Export to CAR
      {:ok, commit_bytes} = Commit.to_cbor(signed)
      commit_cid = Cid.from_dag_cbor(commit_bytes)
      blocks = Map.put(blocks, commit_cid, commit_bytes)

      {:ok, car_bytes} = Car.encode([commit_cid], blocks)

      # Verify CAR size is reasonable
      assert byte_size(car_bytes) > 0
    end
  end
end
