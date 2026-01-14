defmodule Pds.Data.CborTest do
  use ExUnit.Case, async: true
  doctest Pds.Data.Cbor

  alias Pds.Data.{Cbor, Cid}

  describe "encode/1" do
    test "encodes maps with sorted keys" do
      # Keys should be sorted by raw bytes
      {:ok, bytes} = Cbor.encode(%{"b" => 2, "a" => 1})
      {:ok, decoded} = Cbor.decode(bytes)
      assert decoded == %{"a" => 1, "b" => 2}

      # Verify order in binary: "a" comes before "b"
      assert bytes == <<162, 97, 97, 1, 97, 98, 2>>
    end

    test "encodes lists" do
      {:ok, bytes} = Cbor.encode([1, 2, 3])
      {:ok, decoded} = Cbor.decode(bytes)
      assert decoded == [1, 2, 3]
    end

    test "encodes strings" do
      {:ok, bytes} = Cbor.encode("hello")
      {:ok, decoded} = Cbor.decode(bytes)
      assert decoded == "hello"
    end

    test "encodes integers" do
      {:ok, bytes} = Cbor.encode(42)
      {:ok, decoded} = Cbor.decode(bytes)
      assert decoded == 42

      # Negative integers
      {:ok, bytes} = Cbor.encode(-42)
      {:ok, decoded} = Cbor.decode(bytes)
      assert decoded == -42
    end

    test "encodes booleans" do
      {:ok, true_bytes} = Cbor.encode(true)
      {:ok, false_bytes} = Cbor.encode(false)
      {:ok, decoded_true} = Cbor.decode(true_bytes)
      {:ok, decoded_false} = Cbor.decode(false_bytes)
      assert decoded_true == true
      assert decoded_false == false
    end

    test "encodes nil" do
      {:ok, bytes} = Cbor.encode(nil)
      {:ok, decoded} = Cbor.decode(bytes)
      assert decoded == nil
    end

    test "encodes nested structures" do
      data = %{
        "user" => %{
          "name" => "alice",
          "tags" => ["a", "b"]
        },
        "count" => 42
      }

      {:ok, bytes} = Cbor.encode(data)
      {:ok, decoded} = Cbor.decode(bytes)
      assert decoded == data
    end

    test "rejects floats" do
      assert {:error, :float_not_allowed} = Cbor.encode(1.5)
      assert {:error, :float_not_allowed} = Cbor.encode(%{"value" => 3.14})
    end

    test "rejects non-string map keys" do
      assert {:error, {:invalid_map_key, 123}} = Cbor.encode(%{123 => "value"})
    end

    test "encodes CID links with tag 42" do
      cid = Cid.from_dag_cbor("test data")
      {:ok, bytes} = Cbor.encode(%{"link" => cid})
      {:ok, decoded} = Cbor.decode(bytes)

      assert %{"link" => decoded_cid} = decoded
      assert %Cid{} = decoded_cid
      assert decoded_cid.hash == cid.hash
    end
  end

  describe "encode!/1" do
    test "returns bytes on success" do
      bytes = Cbor.encode!(%{"a" => 1})
      assert is_binary(bytes)
    end

    test "raises on error" do
      assert_raise ArgumentError, fn ->
        Cbor.encode!(1.5)
      end
    end
  end

  describe "decode/1" do
    test "decodes valid CBOR" do
      {:ok, bytes} = Cbor.encode(%{"key" => "value"})
      assert {:ok, %{"key" => "value"}} = Cbor.decode(bytes)
    end

    test "returns error for invalid CBOR" do
      assert {:error, _} = Cbor.decode(<<255, 255, 255>>)
    end
  end

  describe "decode!/1" do
    test "returns term on success" do
      {:ok, bytes} = Cbor.encode("test")
      assert Cbor.decode!(bytes) == "test"
    end

    test "raises on error" do
      assert_raise ArgumentError, fn ->
        Cbor.decode!(<<255, 255, 255>>)
      end
    end
  end

  describe "determinism" do
    test "same data produces same bytes" do
      data = %{"z" => 1, "a" => 2, "m" => 3}
      {:ok, bytes1} = Cbor.encode(data)
      {:ok, bytes2} = Cbor.encode(data)
      assert bytes1 == bytes2
    end

    test "key order is deterministic regardless of input order" do
      data1 = %{"a" => 1, "b" => 2}
      data2 = %{"b" => 2, "a" => 1}
      {:ok, bytes1} = Cbor.encode(data1)
      {:ok, bytes2} = Cbor.encode(data2)
      assert bytes1 == bytes2
    end
  end

  describe "CID roundtrip" do
    test "CID survives encode/decode cycle" do
      original_cid = Cid.from_dag_cbor("some content")

      data = %{
        "$type" => "com.example.record",
        "ref" => original_cid
      }

      {:ok, bytes} = Cbor.encode(data)
      {:ok, decoded} = Cbor.decode(bytes)

      assert decoded["ref"].hash == original_cid.hash
      assert decoded["ref"].codec == original_cid.codec
    end
  end
end
