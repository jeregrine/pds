defmodule Pds.Blob.StoreTest do
  use ExUnit.Case, async: true

  alias Pds.Blob.Store
  alias Pds.Data.Cid

  @test_data "Hello, this is test blob data!"
  @test_mime_type "text/plain"

  setup context do
    # Use temp directory for each test
    tmp_dir = context[:tmp_dir] || System.tmp_dir!()
    blob_dir = Path.join(tmp_dir, "test_blobs_#{:rand.uniform(100_000)}")
    File.mkdir_p!(blob_dir)

    on_exit(fn ->
      File.rm_rf!(blob_dir)
    end)

    %{blob_dir: blob_dir}
  end

  describe "put/2" do
    test "stores blob and returns CID and reference", %{blob_dir: blob_dir} do
      assert {:ok, cid, ref} =
               Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)

      assert %Cid{} = cid
      assert ref["$type"] == "blob"
      assert ref["mimeType"] == @test_mime_type
      assert ref["size"] == byte_size(@test_data)
      assert ref["ref"]["$link"] == Cid.to_string(cid)
    end

    test "same data produces same CID", %{blob_dir: blob_dir} do
      {:ok, cid1, _} = Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)
      {:ok, cid2, _} = Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)

      assert Cid.to_string(cid1) == Cid.to_string(cid2)
    end

    test "different data produces different CIDs", %{blob_dir: blob_dir} do
      {:ok, cid1, _} = Store.put("data one", mime_type: @test_mime_type, blob_dir: blob_dir)
      {:ok, cid2, _} = Store.put("data two", mime_type: @test_mime_type, blob_dir: blob_dir)

      assert Cid.to_string(cid1) != Cid.to_string(cid2)
    end

    test "rejects blobs exceeding max size", %{blob_dir: blob_dir} do
      large_data = String.duplicate("x", 1000)

      assert {:error, {:too_large, 1000, 100}} =
               Store.put(large_data, mime_type: @test_mime_type, blob_dir: blob_dir, max_size: 100)
    end

    test "rejects empty blobs", %{blob_dir: blob_dir} do
      assert {:error, :empty_blob} =
               Store.put("", mime_type: @test_mime_type, blob_dir: blob_dir)
    end

    test "stores binary data correctly", %{blob_dir: blob_dir} do
      binary_data = <<0, 1, 2, 3, 255, 254, 253>>

      assert {:ok, cid, _ref} =
               Store.put(binary_data,
                 mime_type: "application/octet-stream",
                 blob_dir: blob_dir
               )

      {:ok, retrieved, _meta} = Store.get(cid, blob_dir: blob_dir)
      assert retrieved == binary_data
    end
  end

  describe "get/2" do
    test "retrieves stored blob", %{blob_dir: blob_dir} do
      {:ok, cid, _ref} = Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)

      assert {:ok, data, meta} = Store.get(cid, blob_dir: blob_dir)
      assert data == @test_data
      assert meta["mimeType"] == @test_mime_type
      assert meta["size"] == byte_size(@test_data)
    end

    test "accepts CID string", %{blob_dir: blob_dir} do
      {:ok, cid, _ref} = Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)
      cid_string = Cid.to_string(cid)

      assert {:ok, data, _meta} = Store.get(cid_string, blob_dir: blob_dir)
      assert data == @test_data
    end

    test "returns error for non-existent blob", %{blob_dir: blob_dir} do
      assert {:error, :not_found} =
               Store.get("bafkreihdwdcefgh4dqkjv67uzcmw7ojqocbwzgoes", blob_dir: blob_dir)
    end
  end

  describe "exists?/2" do
    test "returns true for existing blob", %{blob_dir: blob_dir} do
      {:ok, cid, _ref} = Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)

      assert Store.exists?(cid, blob_dir: blob_dir)
    end

    test "returns false for non-existent blob", %{blob_dir: blob_dir} do
      refute Store.exists?("bafkreihdwdcefgh4dqkjv67uzcmw7ojqocbwzgoes", blob_dir: blob_dir)
    end

    test "accepts CID string", %{blob_dir: blob_dir} do
      {:ok, cid, _ref} = Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)
      cid_string = Cid.to_string(cid)

      assert Store.exists?(cid_string, blob_dir: blob_dir)
    end
  end

  describe "delete/2" do
    test "deletes existing blob", %{blob_dir: blob_dir} do
      {:ok, cid, _ref} = Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)

      assert Store.exists?(cid, blob_dir: blob_dir)
      assert :ok = Store.delete(cid, blob_dir: blob_dir)
      refute Store.exists?(cid, blob_dir: blob_dir)
    end

    test "succeeds for non-existent blob", %{blob_dir: blob_dir} do
      assert :ok = Store.delete("bafkreihdwdcefgh4dqkjv67uzcmw7ojqocbwzgoes", blob_dir: blob_dir)
    end
  end

  describe "get_meta/2" do
    test "retrieves metadata without data", %{blob_dir: blob_dir} do
      {:ok, cid, _ref} = Store.put(@test_data, mime_type: @test_mime_type, blob_dir: blob_dir)

      assert {:ok, meta} = Store.get_meta(cid, blob_dir: blob_dir)
      assert meta["mimeType"] == @test_mime_type
      assert meta["size"] == byte_size(@test_data)
    end

    test "returns error for non-existent blob", %{blob_dir: blob_dir} do
      assert {:error, :not_found} =
               Store.get_meta("bafkreihdwdcefgh4dqkjv67uzcmw7ojqocbwzgoes", blob_dir: blob_dir)
    end
  end

  describe "blob_ref/3" do
    test "creates valid blob reference" do
      ref = Store.blob_ref("bafkreitest", "image/png", 12345)

      assert ref["$type"] == "blob"
      assert ref["ref"]["$link"] == "bafkreitest"
      assert ref["mimeType"] == "image/png"
      assert ref["size"] == 12345
    end

    test "accepts CID struct" do
      {:ok, cid} = Cid.from_string("bafyreib2rxk3rybloqtderdvlgdaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
      ref = Store.blob_ref(cid, "image/jpeg", 5000)

      assert ref["ref"]["$link"] == Cid.to_string(cid)
    end
  end

  describe "list/1" do
    test "returns empty list for empty store", %{blob_dir: blob_dir} do
      assert {:ok, []} = Store.list(blob_dir: blob_dir)
    end

    test "returns all stored blob CIDs", %{blob_dir: blob_dir} do
      {:ok, cid1, _} = Store.put("blob one", mime_type: @test_mime_type, blob_dir: blob_dir)
      {:ok, cid2, _} = Store.put("blob two", mime_type: @test_mime_type, blob_dir: blob_dir)
      {:ok, cid3, _} = Store.put("blob three", mime_type: @test_mime_type, blob_dir: blob_dir)

      {:ok, cids} = Store.list(blob_dir: blob_dir)

      assert length(cids) == 3
      assert Cid.to_string(cid1) in cids
      assert Cid.to_string(cid2) in cids
      assert Cid.to_string(cid3) in cids
    end
  end

  describe "total_size/1" do
    test "returns 0 for empty store", %{blob_dir: blob_dir} do
      assert {:ok, 0} = Store.total_size(blob_dir: blob_dir)
    end

    test "returns sum of all blob sizes", %{blob_dir: blob_dir} do
      data1 = "small"
      data2 = "medium sized blob"
      data3 = "a larger blob with more content"

      Store.put(data1, mime_type: @test_mime_type, blob_dir: blob_dir)
      Store.put(data2, mime_type: @test_mime_type, blob_dir: blob_dir)
      Store.put(data3, mime_type: @test_mime_type, blob_dir: blob_dir)

      {:ok, total} = Store.total_size(blob_dir: blob_dir)
      expected = byte_size(data1) + byte_size(data2) + byte_size(data3)

      assert total == expected
    end
  end

  describe "mime types" do
    test "stores various mime types correctly", %{blob_dir: blob_dir} do
      types = [
        {"image/png", <<137, 80, 78, 71, 13, 10, 26, 10>>},
        {"image/jpeg", <<255, 216, 255>>},
        {"application/json", ~s({"key": "value"})},
        {"text/plain", "plain text content"},
        {"application/octet-stream", <<0, 1, 2, 3, 4, 5>>}
      ]

      for {mime_type, data} <- types do
        {:ok, cid, ref} = Store.put(data, mime_type: mime_type, blob_dir: blob_dir)
        assert ref["mimeType"] == mime_type

        {:ok, _retrieved, meta} = Store.get(cid, blob_dir: blob_dir)
        assert meta["mimeType"] == mime_type
      end
    end
  end
end
