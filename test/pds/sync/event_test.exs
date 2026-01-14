defmodule Pds.Sync.EventTest do
  use ExUnit.Case, async: true

  alias Pds.Sync.Event
  alias Pds.Data.Cid

  @test_did "did:plc:testuser123"
  @test_handle "alice.example.com"

  describe "commit/4" do
    test "creates a commit event with minimal options" do
      {:ok, cid} = Cid.from_string("bafyreib2rxk3rybloqtderdvlgdaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")

      event = Event.commit(1, @test_did, cid)

      assert event.seq == 1
      assert event.repo == @test_did
      assert event.commit == cid
      assert event.rebase == false
      assert event.tooBig == false
      assert event.ops == []
      assert event.blobs == []
      assert is_binary(event.time)
    end

    test "creates a commit event with all options" do
      {:ok, commit_cid} = Cid.from_string("bafyreib2rxk3rybloqtderdvlgdaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
      {:ok, prev_cid} = Cid.from_string("bafyreib2rxk3rybloqtderdvlgdbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")

      event =
        Event.commit(42, @test_did, commit_cid,
          prev: prev_cid,
          rev: "3jzfcijpj2z2a",
          since: "3jzfcijpj2z2a",
          blocks: <<1, 2, 3>>,
          ops: [%{action: "create", path: "app.bsky.feed.post/123"}],
          blobs: [commit_cid],
          rebase: true,
          tooBig: false,
          time: "2024-01-15T12:00:00Z"
        )

      assert event.seq == 42
      assert event.prev == prev_cid
      assert event.rev == "3jzfcijpj2z2a"
      assert event.blocks == <<1, 2, 3>>
      assert event.rebase == true
      assert event.time == "2024-01-15T12:00:00Z"
    end
  end

  describe "commit_op/3" do
    test "creates a create operation" do
      {:ok, cid} = Cid.from_string("bafyreib2rxk3rybloqtderdvlgdaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
      op = Event.commit_op("create", "app.bsky.feed.post/123", cid)

      assert op.action == "create"
      assert op.path == "app.bsky.feed.post/123"
      assert op.cid == cid
    end

    test "creates a delete operation without cid" do
      op = Event.commit_op("delete", "app.bsky.feed.post/123")

      assert op.action == "delete"
      assert op.path == "app.bsky.feed.post/123"
      refute Map.has_key?(op, :cid)
    end
  end

  describe "identity/3" do
    test "creates an identity event" do
      event = Event.identity(5, @test_did, handle: @test_handle)

      assert event.seq == 5
      assert event.did == @test_did
      assert event.handle == @test_handle
      assert is_binary(event.time)
    end

    test "creates an identity event without optional handle" do
      event = Event.identity(5, @test_did)

      assert event.seq == 5
      assert event.did == @test_did
      assert event.handle == nil
    end
  end

  describe "account/4" do
    test "creates an account activation event" do
      event = Event.account(10, @test_did, true)

      assert event.seq == 10
      assert event.did == @test_did
      assert event.active == true
      assert event.status == nil
    end

    test "creates an account deactivation event with status" do
      event = Event.account(10, @test_did, false, status: "suspended")

      assert event.seq == 10
      assert event.did == @test_did
      assert event.active == false
      assert event.status == "suspended"
    end
  end

  describe "handle/4" do
    test "creates a handle event" do
      event = Event.handle(15, @test_did, @test_handle)

      assert event.seq == 15
      assert event.did == @test_did
      assert event.handle == @test_handle
      assert is_binary(event.time)
    end
  end

  describe "encode/2" do
    test "encodes a commit event" do
      {:ok, cid} = Cid.from_string("bafyreib2rxk3rybloqtderdvlgdaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
      event = Event.commit(1, @test_did, cid, time: "2024-01-15T12:00:00Z")

      assert {:ok, binary} = Event.encode(:commit, event)
      assert is_binary(binary)
      assert byte_size(binary) > 1
    end

    test "encodes an identity event" do
      event = Event.identity(5, @test_did, time: "2024-01-15T12:00:00Z")

      assert {:ok, binary} = Event.encode(:identity, event)
      assert is_binary(binary)
    end

    test "encodes an account event" do
      event = Event.account(10, @test_did, true, time: "2024-01-15T12:00:00Z")

      assert {:ok, binary} = Event.encode(:account, event)
      assert is_binary(binary)
    end

    test "encodes a handle event" do
      event = Event.handle(15, @test_did, @test_handle, time: "2024-01-15T12:00:00Z")

      assert {:ok, binary} = Event.encode(:handle, event)
      assert is_binary(binary)
    end
  end

  describe "encode_error/2" do
    test "encodes an error frame" do
      assert {:ok, binary} = Event.encode_error("FutureCursor", "Cursor is in the future")
      assert is_binary(binary)
    end
  end

  describe "decode/1" do
    test "decodes an encoded identity event" do
      event = Event.identity(5, @test_did, time: "2024-01-15T12:00:00Z")
      {:ok, encoded} = Event.encode(:identity, event)

      assert {:ok, :identity, decoded} = Event.decode(encoded)
      assert decoded["seq"] == 5
      assert decoded["did"] == @test_did
    end

    test "decodes an encoded account event" do
      event = Event.account(10, @test_did, true, time: "2024-01-15T12:00:00Z")
      {:ok, encoded} = Event.encode(:account, event)

      assert {:ok, :account, decoded} = Event.decode(encoded)
      assert decoded["seq"] == 10
      assert decoded["active"] == true
    end

    test "returns error for invalid frame" do
      assert {:error, :invalid_frame} = Event.decode(<<>>)
      assert {:error, :invalid_frame} = Event.decode("")
    end
  end

  describe "op_code_for_type/1" do
    test "returns correct codes" do
      assert Event.op_code_for_type(:commit) == 1
      assert Event.op_code_for_type(:identity) == 2
      assert Event.op_code_for_type(:account) == 3
      assert Event.op_code_for_type(:handle) == 4
    end
  end

  describe "type_string/1" do
    test "returns correct type strings" do
      assert Event.type_string(:commit) == "com.atproto.sync.subscribeRepos#commit"
      assert Event.type_string(:identity) == "com.atproto.sync.subscribeRepos#identity"
      assert Event.type_string(:account) == "com.atproto.sync.subscribeRepos#account"
      assert Event.type_string(:handle) == "com.atproto.sync.subscribeRepos#handle"
    end
  end

  describe "roundtrip" do
    test "identity event roundtrips" do
      original = Event.identity(42, @test_did, handle: @test_handle, time: "2024-01-15T12:00:00Z")
      {:ok, encoded} = Event.encode(:identity, original)
      {:ok, :identity, decoded} = Event.decode(encoded)

      assert decoded["seq"] == original.seq
      assert decoded["did"] == original.did
      assert decoded["handle"] == original.handle
      assert decoded["time"] == original.time
    end

    test "account event roundtrips" do
      original = Event.account(100, @test_did, false, status: "deactivated", time: "2024-01-15T12:00:00Z")
      {:ok, encoded} = Event.encode(:account, original)
      {:ok, :account, decoded} = Event.decode(encoded)

      assert decoded["seq"] == original.seq
      assert decoded["did"] == original.did
      assert decoded["active"] == original.active
      assert decoded["status"] == original.status
    end
  end
end
