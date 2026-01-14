defmodule Pds.Data.VarintTest do
  use ExUnit.Case, async: true
  doctest Pds.Data.Varint

  alias Pds.Data.Varint

  describe "encode/1" do
    test "encodes single-byte values" do
      assert Varint.encode(0) == <<0>>
      assert Varint.encode(1) == <<1>>
      assert Varint.encode(127) == <<127>>
    end

    test "encodes multi-byte values" do
      assert Varint.encode(128) == <<128, 1>>
      assert Varint.encode(255) == <<255, 1>>
      assert Varint.encode(300) == <<172, 2>>
      assert Varint.encode(16384) == <<128, 128, 1>>
    end

    test "encodes AT Protocol codec values" do
      # dag-cbor codec
      assert Varint.encode(0x71) == <<0x71>>
      # raw codec
      assert Varint.encode(0x55) == <<0x55>>
      # sha-256 multihash
      assert Varint.encode(0x12) == <<0x12>>
    end
  end

  describe "decode/1" do
    test "decodes single-byte values" do
      assert Varint.decode(<<0>>) == {:ok, 0, <<>>}
      assert Varint.decode(<<1>>) == {:ok, 1, <<>>}
      assert Varint.decode(<<127>>) == {:ok, 127, <<>>}
    end

    test "decodes multi-byte values" do
      assert Varint.decode(<<128, 1>>) == {:ok, 128, <<>>}
      assert Varint.decode(<<255, 1>>) == {:ok, 255, <<>>}
      assert Varint.decode(<<172, 2>>) == {:ok, 300, <<>>}
    end

    test "returns remaining bytes" do
      assert Varint.decode(<<1, 2, 3>>) == {:ok, 1, <<2, 3>>}
      assert Varint.decode(<<128, 1, 99>>) == {:ok, 128, <<99>>}
    end

    test "returns error for empty binary" do
      assert Varint.decode(<<>>) == :error
    end

    test "returns error for truncated varint" do
      # Continuation bit set but no more bytes
      assert Varint.decode(<<128>>) == :error
      assert Varint.decode(<<255>>) == :error
    end
  end

  describe "roundtrip" do
    test "encode then decode returns original value" do
      for n <- [0, 1, 127, 128, 255, 300, 16384, 1_000_000] do
        encoded = Varint.encode(n)
        {:ok, decoded, <<>>} = Varint.decode(encoded)
        assert decoded == n, "Failed for #{n}"
      end
    end
  end
end
