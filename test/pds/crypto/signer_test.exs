defmodule Pds.Crypto.SignerTest do
  use ExUnit.Case, async: true
  doctest Pds.Crypto.Signer

  alias Pds.Crypto.{Key, Signer}

  describe "sign/2 with secp256k1" do
    test "signs a hash successfully" do
      key = Key.generate(:secp256k1)
      hash = :crypto.hash(:sha256, "test message")

      assert {:ok, signature} = Signer.sign(key, hash)
      assert is_binary(signature)
      assert byte_size(signature) == 64
    end

    test "produces different signatures for different hashes" do
      key = Key.generate(:secp256k1)
      hash1 = :crypto.hash(:sha256, "message 1")
      hash2 = :crypto.hash(:sha256, "message 2")

      {:ok, sig1} = Signer.sign(key, hash1)
      {:ok, sig2} = Signer.sign(key, hash2)

      assert sig1 != sig2
    end

    test "produces low-S signature" do
      key = Key.generate(:secp256k1)
      hash = :crypto.hash(:sha256, "test")
      {:ok, <<_r::binary-32, s::binary-32>>} = Signer.sign(key, hash)

      s_int = :binary.decode_unsigned(s)
      half_n = div(0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141, 2)

      assert s_int <= half_n
    end
  end

  describe "sign/2 with p256" do
    test "signs a hash successfully" do
      key = Key.generate(:p256)
      hash = :crypto.hash(:sha256, "test message")

      assert {:ok, signature} = Signer.sign(key, hash)
      assert is_binary(signature)
      # DER encoded signature is variable length
      assert byte_size(signature) >= 68 and byte_size(signature) <= 72
    end
  end

  describe "sign/2 errors" do
    test "returns error when no private key" do
      key = Key.from_public_key(:secp256k1, :crypto.strong_rand_bytes(33))
      hash = :crypto.hash(:sha256, "test")

      assert {:error, :no_private_key} = Signer.sign(key, hash)
    end
  end

  describe "sign_data/2" do
    test "hashes and signs data" do
      key = Key.generate(:secp256k1)

      assert {:ok, signature} = Signer.sign_data(key, "test message")
      assert is_binary(signature)
    end
  end

  describe "verify/3 with secp256k1" do
    test "verifies valid signature" do
      key = Key.generate(:secp256k1)
      hash = :crypto.hash(:sha256, "test message")
      {:ok, signature} = Signer.sign(key, hash)

      assert Signer.verify(key, hash, signature) == true
    end

    test "rejects invalid signature" do
      key = Key.generate(:secp256k1)
      hash = :crypto.hash(:sha256, "test message")
      {:ok, signature} = Signer.sign(key, hash)

      # Modify signature
      <<first_byte, rest::binary>> = signature
      bad_sig = <<first_byte + 1, rest::binary>>

      assert Signer.verify(key, hash, bad_sig) == false
    end

    test "rejects signature from different key" do
      key1 = Key.generate(:secp256k1)
      key2 = Key.generate(:secp256k1)
      hash = :crypto.hash(:sha256, "test message")
      {:ok, signature} = Signer.sign(key1, hash)

      assert Signer.verify(key2, hash, signature) == false
    end

    test "rejects signature for different message" do
      key = Key.generate(:secp256k1)
      hash1 = :crypto.hash(:sha256, "message 1")
      hash2 = :crypto.hash(:sha256, "message 2")
      {:ok, signature} = Signer.sign(key, hash1)

      assert Signer.verify(key, hash2, signature) == false
    end
  end

  describe "verify/3 with p256" do
    test "verifies valid signature" do
      key = Key.generate(:p256)
      hash = :crypto.hash(:sha256, "test message")
      {:ok, signature} = Signer.sign(key, hash)

      assert Signer.verify(key, hash, signature) == true
    end

    test "rejects invalid signature" do
      key = Key.generate(:p256)
      hash = :crypto.hash(:sha256, "test message")

      assert Signer.verify(key, hash, "invalid") == false
    end
  end

  describe "verify_data/3" do
    test "hashes data and verifies signature" do
      key = Key.generate(:secp256k1)
      data = "test message"
      {:ok, signature} = Signer.sign_data(key, data)

      assert Signer.verify_data(key, data, signature) == true
      assert Signer.verify_data(key, "wrong message", signature) == false
    end
  end

  describe "roundtrip" do
    test "sign and verify roundtrip works for secp256k1" do
      for _ <- 1..10 do
        key = Key.generate(:secp256k1)
        data = :crypto.strong_rand_bytes(100)
        {:ok, signature} = Signer.sign_data(key, data)

        assert Signer.verify_data(key, data, signature)
      end
    end

    test "sign and verify roundtrip works for p256" do
      for _ <- 1..10 do
        key = Key.generate(:p256)
        data = :crypto.strong_rand_bytes(100)
        {:ok, signature} = Signer.sign_data(key, data)

        assert Signer.verify_data(key, data, signature)
      end
    end
  end
end
