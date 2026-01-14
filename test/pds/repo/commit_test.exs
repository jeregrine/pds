defmodule Pds.Repo.CommitTest do
  use ExUnit.Case, async: true

  alias Pds.Repo.Commit
  alias Pds.Data.{Cid, Tid}
  alias Pds.Crypto.Key

  describe "new/3" do
    test "creates unsigned commit" do
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)

      assert commit.did == did
      assert commit.version == 3
      assert commit.data.hash == data_cid.hash
      assert is_binary(commit.rev)
      assert commit.prev == nil
      assert commit.sig == nil
    end

    test "creates commit with prev reference" do
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")
      prev_cid = Cid.from_dag_cbor("prev commit")

      commit = Commit.new(did, data_cid, prev: prev_cid)

      assert commit.prev.hash == prev_cid.hash
    end

    test "creates commit with custom rev" do
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")
      rev = Tid.new()

      commit = Commit.new(did, data_cid, rev: rev)

      assert commit.rev == rev
    end
  end

  describe "sign/2 and verify/2" do
    test "signs commit with secp256k1 key" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      assert {:ok, signed} = Commit.sign(commit, key)

      assert is_binary(signed.sig)
      assert byte_size(signed.sig) == 64
    end

    test "signs commit with p256 key" do
      key = Key.generate(:p256)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      assert {:ok, signed} = Commit.sign(commit, key)

      assert is_binary(signed.sig)
    end

    test "verifies valid signature" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      {:ok, signed} = Commit.sign(commit, key)

      assert Commit.verify(signed, key) == true
    end

    test "rejects invalid signature" do
      key1 = Key.generate(:secp256k1)
      key2 = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      {:ok, signed} = Commit.sign(commit, key1)

      # Verify with wrong key
      assert Commit.verify(signed, key2) == false
    end

    test "rejects tampered commit" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      {:ok, signed} = Commit.sign(commit, key)

      # Tamper with the commit
      tampered = %{signed | did: "did:plc:different"}

      assert Commit.verify(tampered, key) == false
    end

    test "verify returns false for unsigned commit" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)

      assert Commit.verify(commit, key) == false
    end
  end

  describe "sign!/2" do
    test "signs commit and returns signed version" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      signed = Commit.sign!(commit, key)

      assert is_binary(signed.sig)
    end

    test "raises on error" do
      key = Key.from_public_key(:secp256k1, :crypto.strong_rand_bytes(33))
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)

      assert_raise RuntimeError, ~r/Failed to sign/, fn ->
        Commit.sign!(commit, key)
      end
    end
  end

  describe "to_cbor/1 and from_cbor/1" do
    test "roundtrip signed commit" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      {:ok, signed} = Commit.sign(commit, key)

      {:ok, bytes} = Commit.to_cbor(signed)
      {:ok, decoded} = Commit.from_cbor(bytes)

      assert decoded.did == signed.did
      assert decoded.version == signed.version
      assert decoded.data.hash == signed.data.hash
      assert decoded.rev == signed.rev
      assert decoded.sig == signed.sig
    end

    test "roundtrip commit with prev" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")
      prev_cid = Cid.from_dag_cbor("prev commit")

      commit = Commit.new(did, data_cid, prev: prev_cid)
      {:ok, signed} = Commit.sign(commit, key)

      {:ok, bytes} = Commit.to_cbor(signed)
      {:ok, decoded} = Commit.from_cbor(bytes)

      assert decoded.prev.hash == prev_cid.hash
    end

    test "to_cbor returns error for unsigned commit" do
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)

      assert {:error, :unsigned_commit} = Commit.to_cbor(commit)
    end
  end

  describe "cid/1" do
    test "returns CID of signed commit" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      {:ok, signed} = Commit.sign(commit, key)

      assert {:ok, cid} = Commit.cid(signed)
      assert %Cid{} = cid
    end

    test "returns error for unsigned commit" do
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)

      assert {:error, :unsigned_commit} = Commit.cid(commit)
    end

    test "same commit produces same CID" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")
      rev = Tid.new()

      commit = Commit.new(did, data_cid, rev: rev)
      {:ok, signed} = Commit.sign(commit, key)

      {:ok, cid1} = Commit.cid(signed)
      {:ok, cid2} = Commit.cid(signed)

      assert cid1.hash == cid2.hash
    end
  end

  describe "cid!/1" do
    test "returns CID of signed commit" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      {:ok, signed} = Commit.sign(commit, key)

      cid = Commit.cid!(signed)
      assert %Cid{} = cid
    end

    test "raises for unsigned commit" do
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)

      assert_raise RuntimeError, ~r/Failed to get commit CID/, fn ->
        Commit.cid!(commit)
      end
    end
  end

  describe "signed?/1" do
    test "returns false for unsigned commit" do
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)

      assert Commit.signed?(commit) == false
    end

    test "returns true for signed commit" do
      key = Key.generate(:secp256k1)
      did = "did:plc:test123"
      data_cid = Cid.from_dag_cbor("test data")

      commit = Commit.new(did, data_cid)
      {:ok, signed} = Commit.sign(commit, key)

      assert Commit.signed?(signed) == true
    end
  end
end
