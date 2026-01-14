defmodule Pds.Data.CidTest do
  use ExUnit.Case, async: true
  doctest Pds.Data.Cid

  alias Pds.Data.Cid

  describe "from_dag_cbor/1" do
    test "creates a dag-cbor CID" do
      cid = Cid.from_dag_cbor("test data")
      assert cid.version == 1
      assert cid.codec == :dag_cbor
      assert byte_size(cid.hash) == 32
    end

    test "produces deterministic hash" do
      cid1 = Cid.from_dag_cbor("same data")
      cid2 = Cid.from_dag_cbor("same data")
      assert cid1.hash == cid2.hash
    end

    test "produces different hashes for different data" do
      cid1 = Cid.from_dag_cbor("data 1")
      cid2 = Cid.from_dag_cbor("data 2")
      assert cid1.hash != cid2.hash
    end
  end

  describe "from_raw/1" do
    test "creates a raw CID" do
      cid = Cid.from_raw("blob data")
      assert cid.version == 1
      assert cid.codec == :raw
      assert byte_size(cid.hash) == 32
    end
  end

  describe "to_bytes/1" do
    test "encodes to expected format" do
      cid = Cid.from_dag_cbor("test")
      bytes = Cid.to_bytes(cid)

      # CIDv1 + dag-cbor + sha-256 + length + hash
      # 1 + 1 + 1 + 1 + 32 = 36 bytes
      assert byte_size(bytes) == 36

      # Check prefix
      <<version, codec, hash_fn, hash_len, _rest::binary>> = bytes
      assert version == 1
      assert codec == 0x71
      assert hash_fn == 0x12
      assert hash_len == 32
    end

    test "encodes raw CID correctly" do
      cid = Cid.from_raw("blob")
      bytes = Cid.to_bytes(cid)
      <<_version, codec, _rest::binary>> = bytes
      assert codec == 0x55
    end
  end

  describe "to_string/1" do
    test "starts with 'b' multibase prefix" do
      cid = Cid.from_dag_cbor("test")
      str = Cid.to_string(cid)
      assert String.starts_with?(str, "b")
    end

    test "produces lowercase base32" do
      cid = Cid.from_dag_cbor("test")
      str = Cid.to_string(cid)
      assert str == String.downcase(str)
    end

    test "produces deterministic output" do
      cid = Cid.from_dag_cbor("test")
      str1 = Cid.to_string(cid)
      str2 = Cid.to_string(cid)
      assert str1 == str2
    end
  end

  describe "from_bytes/1" do
    test "parses valid dag-cbor CID" do
      original = Cid.from_dag_cbor("test")
      bytes = Cid.to_bytes(original)
      {:ok, parsed} = Cid.from_bytes(bytes)

      assert parsed.version == original.version
      assert parsed.codec == original.codec
      assert parsed.hash == original.hash
    end

    test "parses valid raw CID" do
      original = Cid.from_raw("blob")
      bytes = Cid.to_bytes(original)
      {:ok, parsed} = Cid.from_bytes(bytes)

      assert parsed.codec == :raw
    end

    test "returns error for invalid bytes" do
      assert {:error, :invalid_cid} = Cid.from_bytes(<<>>)
      assert {:error, :invalid_cid} = Cid.from_bytes(<<0, 0, 0>>)
    end
  end

  describe "from_string/1" do
    test "parses valid CID string" do
      original = Cid.from_dag_cbor("test")
      str = Cid.to_string(original)
      {:ok, parsed} = Cid.from_string(str)

      assert parsed.hash == original.hash
    end

    test "returns error for invalid prefix" do
      assert {:error, :invalid_multibase_prefix} = Cid.from_string("znotbase32")
      assert {:error, :invalid_multibase_prefix} = Cid.from_string("notavalidcid")
    end

    test "returns error for invalid base32" do
      assert {:error, :invalid_base32} = Cid.from_string("binvalid!chars")
    end
  end

  describe "dag_cbor?/1 and raw?/1" do
    test "identifies dag-cbor CIDs" do
      cid = Cid.from_dag_cbor("test")
      assert Cid.dag_cbor?(cid)
      refute Cid.raw?(cid)
    end

    test "identifies raw CIDs" do
      cid = Cid.from_raw("blob")
      assert Cid.raw?(cid)
      refute Cid.dag_cbor?(cid)
    end
  end

  describe "String.Chars implementation" do
    test "to_string/1 works via protocol" do
      cid = Cid.from_dag_cbor("test")
      assert "#{cid}" == Cid.to_string(cid)
    end
  end

  describe "roundtrip" do
    test "bytes roundtrip" do
      cid = Cid.from_dag_cbor(:crypto.strong_rand_bytes(100))
      bytes = Cid.to_bytes(cid)
      {:ok, parsed} = Cid.from_bytes(bytes)
      assert parsed.hash == cid.hash
      assert parsed.codec == cid.codec
    end

    test "string roundtrip" do
      cid = Cid.from_dag_cbor(:crypto.strong_rand_bytes(100))
      str = Cid.to_string(cid)
      {:ok, parsed} = Cid.from_string(str)
      assert parsed.hash == cid.hash
      assert parsed.codec == cid.codec
    end
  end
end
