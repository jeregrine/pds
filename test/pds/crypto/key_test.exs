defmodule Pds.Crypto.KeyTest do
  use ExUnit.Case, async: true
  doctest Pds.Crypto.Key

  alias Pds.Crypto.Key

  describe "generate/1 with :secp256k1" do
    test "generates valid key pair" do
      key = Key.generate(:secp256k1)

      assert key.curve == :secp256k1
      assert byte_size(key.public_key) == 33
      assert byte_size(key.private_key) == 32
    end

    test "public key is compressed format" do
      key = Key.generate(:secp256k1)
      <<prefix, _::binary-32>> = key.public_key
      assert prefix in [0x02, 0x03]
    end

    test "generates unique keys" do
      keys = for _ <- 1..10, do: Key.generate(:secp256k1)
      public_keys = Enum.map(keys, & &1.public_key)
      assert length(Enum.uniq(public_keys)) == 10
    end
  end

  describe "generate/1 with :p256" do
    test "generates valid key pair" do
      key = Key.generate(:p256)

      assert key.curve == :p256
      assert byte_size(key.public_key) == 33
      assert is_binary(key.private_key)
    end

    test "public key is compressed format" do
      key = Key.generate(:p256)
      <<prefix, _::binary-32>> = key.public_key
      assert prefix in [0x02, 0x03]
    end
  end

  describe "to_did_key/1" do
    test "encodes secp256k1 key as did:key" do
      key = Key.generate(:secp256k1)
      did_key = Key.to_did_key(key)

      assert String.starts_with?(did_key, "did:key:z")
      # secp256k1 keys start with 'z6Mk...' typically
      assert String.length(did_key) > 50
    end

    test "encodes p256 key as did:key" do
      key = Key.generate(:p256)
      did_key = Key.to_did_key(key)

      assert String.starts_with?(did_key, "did:key:z")
    end

    test "same key produces same did:key" do
      key = Key.generate(:secp256k1)
      did1 = Key.to_did_key(key)
      did2 = Key.to_did_key(key)
      assert did1 == did2
    end
  end

  describe "from_did_key/1" do
    test "parses secp256k1 did:key" do
      original = Key.generate(:secp256k1)
      did_key = Key.to_did_key(original)

      {:ok, parsed} = Key.from_did_key(did_key)

      assert parsed.curve == :secp256k1
      assert parsed.public_key == original.public_key
      assert parsed.private_key == nil
    end

    test "parses p256 did:key" do
      original = Key.generate(:p256)
      did_key = Key.to_did_key(original)

      {:ok, parsed} = Key.from_did_key(did_key)

      assert parsed.curve == :p256
      assert parsed.public_key == original.public_key
    end

    test "returns error for invalid format" do
      assert {:error, :invalid_did_key_format} = Key.from_did_key("not-a-did-key")
      assert {:error, :invalid_did_key_format} = Key.from_did_key("did:web:example.com")
    end

    test "returns error for invalid base58" do
      assert {:error, :invalid_base58} = Key.from_did_key("did:key:z0OIl")
    end
  end

  describe "from_public_key/2" do
    test "creates key struct without private key" do
      original = Key.generate(:secp256k1)
      key = Key.from_public_key(:secp256k1, original.public_key)

      assert key.curve == :secp256k1
      assert key.public_key == original.public_key
      assert key.private_key == nil
    end
  end

  describe "uncompressed_public_key/1" do
    test "decompresses secp256k1 key" do
      key = Key.generate(:secp256k1)
      uncompressed = Key.uncompressed_public_key(key)

      assert byte_size(uncompressed) == 65
      assert <<0x04, _::binary-64>> = uncompressed
    end

    test "decompresses p256 key" do
      key = Key.generate(:p256)
      uncompressed = Key.uncompressed_public_key(key)

      assert byte_size(uncompressed) == 65
      assert <<0x04, _::binary-64>> = uncompressed
    end
  end

  describe "roundtrip" do
    test "secp256k1 did:key roundtrip preserves public key" do
      for _ <- 1..5 do
        original = Key.generate(:secp256k1)
        did_key = Key.to_did_key(original)
        {:ok, parsed} = Key.from_did_key(did_key)

        assert parsed.public_key == original.public_key
        assert parsed.curve == original.curve
      end
    end

    test "p256 did:key roundtrip preserves public key" do
      for _ <- 1..5 do
        original = Key.generate(:p256)
        did_key = Key.to_did_key(original)
        {:ok, parsed} = Key.from_did_key(did_key)

        assert parsed.public_key == original.public_key
        assert parsed.curve == original.curve
      end
    end
  end
end
