defmodule Pds.Blob.RefTest do
  use ExUnit.Case, async: true

  alias Pds.Blob.Ref

  @test_did "did:plc:testuser123"
  @test_uri "at://did:plc:testuser123/app.bsky.feed.post/abc123"
  @test_cid1 "bafkreiaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  @test_cid2 "bafkreibbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  @test_cid3 "bafkreicccccccccccccccccccccccccccccccccccccccccccccccccc"

  defp start_ref(_context) do
    {:ok, ref} = Ref.start_link(name: nil)

    on_exit(fn ->
      if Process.alive?(ref), do: Ref.stop(ref)
    end)

    %{ref: ref}
  end

  describe "add_refs/4" do
    setup [:start_ref]

    test "adds blob references for a record", %{ref: ref} do
      :ok = Ref.add_refs(ref, @test_did, @test_uri, [@test_cid1, @test_cid2])

      assert Ref.referenced?(ref, @test_cid1)
      assert Ref.referenced?(ref, @test_cid2)
    end

    test "allows same blob to be referenced by multiple records", %{ref: ref} do
      uri1 = "at://#{@test_did}/app.bsky.feed.post/1"
      uri2 = "at://#{@test_did}/app.bsky.feed.post/2"

      :ok = Ref.add_refs(ref, @test_did, uri1, [@test_cid1])
      :ok = Ref.add_refs(ref, @test_did, uri2, [@test_cid1])

      refs = Ref.get_refs(ref, @test_cid1)
      assert length(refs) == 2
    end
  end

  describe "remove_refs/3" do
    setup [:start_ref]

    test "removes all blob references for a record", %{ref: ref} do
      :ok = Ref.add_refs(ref, @test_did, @test_uri, [@test_cid1, @test_cid2])
      assert Ref.referenced?(ref, @test_cid1)

      :ok = Ref.remove_refs(ref, @test_did, @test_uri)

      refute Ref.referenced?(ref, @test_cid1)
      refute Ref.referenced?(ref, @test_cid2)
    end

    test "only removes refs for specified record", %{ref: ref} do
      uri1 = "at://#{@test_did}/app.bsky.feed.post/1"
      uri2 = "at://#{@test_did}/app.bsky.feed.post/2"

      :ok = Ref.add_refs(ref, @test_did, uri1, [@test_cid1])
      :ok = Ref.add_refs(ref, @test_did, uri2, [@test_cid1])

      :ok = Ref.remove_refs(ref, @test_did, uri1)

      # Still referenced by uri2
      assert Ref.referenced?(ref, @test_cid1)
      assert Ref.ref_count(ref, @test_cid1) == 1
    end

    test "succeeds for non-existent record", %{ref: ref} do
      assert :ok = Ref.remove_refs(ref, @test_did, "non-existent")
    end
  end

  describe "update_refs/4" do
    setup [:start_ref]

    test "replaces old refs with new ones", %{ref: ref} do
      :ok = Ref.add_refs(ref, @test_did, @test_uri, [@test_cid1, @test_cid2])

      :ok = Ref.update_refs(ref, @test_did, @test_uri, [@test_cid2, @test_cid3])

      refute Ref.referenced?(ref, @test_cid1)
      assert Ref.referenced?(ref, @test_cid2)
      assert Ref.referenced?(ref, @test_cid3)
    end
  end

  describe "get_refs/2" do
    setup [:start_ref]

    test "returns all records referencing a blob", %{ref: ref} do
      uri1 = "at://#{@test_did}/app.bsky.feed.post/1"
      uri2 = "at://#{@test_did}/app.bsky.feed.post/2"

      :ok = Ref.add_refs(ref, @test_did, uri1, [@test_cid1])
      :ok = Ref.add_refs(ref, @test_did, uri2, [@test_cid1])

      refs = Ref.get_refs(ref, @test_cid1)
      assert length(refs) == 2

      uris = Enum.map(refs, & &1.record_uri)
      assert uri1 in uris
      assert uri2 in uris
    end

    test "returns empty list for unreferenced blob", %{ref: ref} do
      assert Ref.get_refs(ref, @test_cid1) == []
    end

    test "includes metadata", %{ref: ref} do
      :ok = Ref.add_refs(ref, @test_did, @test_uri, [@test_cid1])

      [ref_info] = Ref.get_refs(ref, @test_cid1)
      assert ref_info.did == @test_did
      assert ref_info.record_uri == @test_uri
      assert is_integer(ref_info.created_at)
    end
  end

  describe "referenced?/2" do
    setup [:start_ref]

    test "returns true for referenced blob", %{ref: ref} do
      :ok = Ref.add_refs(ref, @test_did, @test_uri, [@test_cid1])
      assert Ref.referenced?(ref, @test_cid1)
    end

    test "returns false for unreferenced blob", %{ref: ref} do
      refute Ref.referenced?(ref, @test_cid1)
    end
  end

  describe "get_repo_blobs/2" do
    setup [:start_ref]

    test "returns all blobs for a repository", %{ref: ref} do
      uri1 = "at://#{@test_did}/app.bsky.feed.post/1"
      uri2 = "at://#{@test_did}/app.bsky.feed.post/2"

      :ok = Ref.add_refs(ref, @test_did, uri1, [@test_cid1, @test_cid2])
      :ok = Ref.add_refs(ref, @test_did, uri2, [@test_cid2, @test_cid3])

      blobs = Ref.get_repo_blobs(ref, @test_did)

      assert @test_cid1 in blobs
      assert @test_cid2 in blobs
      assert @test_cid3 in blobs
      # cid2 is in both records but should appear once
      assert length(blobs) == 3
    end

    test "returns empty list for unknown repo", %{ref: ref} do
      assert Ref.get_repo_blobs(ref, "did:plc:unknown") == []
    end
  end

  describe "get_record_blobs/3" do
    setup [:start_ref]

    test "returns blobs for a specific record", %{ref: ref} do
      :ok = Ref.add_refs(ref, @test_did, @test_uri, [@test_cid1, @test_cid2])

      blobs = Ref.get_record_blobs(ref, @test_did, @test_uri)
      assert @test_cid1 in blobs
      assert @test_cid2 in blobs
    end

    test "returns empty list for unknown record", %{ref: ref} do
      assert Ref.get_record_blobs(ref, @test_did, "unknown") == []
    end
  end

  describe "get_unreferenced/2" do
    setup [:start_ref]

    test "returns blobs not referenced by any record", %{ref: ref} do
      :ok = Ref.add_refs(ref, @test_did, @test_uri, [@test_cid1])

      all_cids = [@test_cid1, @test_cid2, @test_cid3]
      unreferenced = Ref.get_unreferenced(ref, all_cids)

      refute @test_cid1 in unreferenced
      assert @test_cid2 in unreferenced
      assert @test_cid3 in unreferenced
    end

    test "returns all cids when nothing referenced", %{ref: ref} do
      all_cids = [@test_cid1, @test_cid2]
      unreferenced = Ref.get_unreferenced(ref, all_cids)

      assert unreferenced == all_cids
    end
  end

  describe "ref_count/2" do
    setup [:start_ref]

    test "returns number of references to a blob", %{ref: ref} do
      uri1 = "at://#{@test_did}/app.bsky.feed.post/1"
      uri2 = "at://#{@test_did}/app.bsky.feed.post/2"
      uri3 = "at://#{@test_did}/app.bsky.feed.post/3"

      :ok = Ref.add_refs(ref, @test_did, uri1, [@test_cid1])
      :ok = Ref.add_refs(ref, @test_did, uri2, [@test_cid1])
      :ok = Ref.add_refs(ref, @test_did, uri3, [@test_cid1])

      assert Ref.ref_count(ref, @test_cid1) == 3
    end

    test "returns 0 for unreferenced blob", %{ref: ref} do
      assert Ref.ref_count(ref, @test_cid1) == 0
    end
  end

  describe "multi-repo" do
    setup [:start_ref]

    test "tracks refs across multiple repos", %{ref: ref} do
      did1 = "did:plc:user1"
      did2 = "did:plc:user2"
      uri1 = "at://#{did1}/app.bsky.feed.post/1"
      uri2 = "at://#{did2}/app.bsky.feed.post/1"

      # Same blob used by different repos (rare but possible)
      :ok = Ref.add_refs(ref, did1, uri1, [@test_cid1])
      :ok = Ref.add_refs(ref, did2, uri2, [@test_cid1])

      assert Ref.ref_count(ref, @test_cid1) == 2

      blobs1 = Ref.get_repo_blobs(ref, did1)
      blobs2 = Ref.get_repo_blobs(ref, did2)

      assert @test_cid1 in blobs1
      assert @test_cid1 in blobs2
    end
  end
end
