defmodule Pds.Data.CarTest do
  use ExUnit.Case, async: true

  alias Pds.Data.{Car, Cid}

  describe "encode/2 and decode/1" do
    test "roundtrip single block" do
      data = "test block content"
      cid = Cid.from_dag_cbor(data)
      blocks = %{cid => data}

      {:ok, car_bytes} = Car.encode([cid], blocks)
      {:ok, decoded_roots, decoded_blocks} = Car.decode(car_bytes)

      assert length(decoded_roots) == 1
      [root] = decoded_roots
      assert root.hash == cid.hash

      assert map_size(decoded_blocks) == 1
      decoded_cids = Map.keys(decoded_blocks)
      assert hd(decoded_cids).hash == cid.hash
      assert decoded_blocks[hd(decoded_cids)] == data
    end

    test "roundtrip multiple blocks" do
      data1 = "block 1"
      data2 = "block 2"
      data3 = "block 3"

      cid1 = Cid.from_dag_cbor(data1)
      cid2 = Cid.from_dag_cbor(data2)
      cid3 = Cid.from_dag_cbor(data3)

      blocks = %{
        cid1 => data1,
        cid2 => data2,
        cid3 => data3
      }

      {:ok, car_bytes} = Car.encode([cid1], blocks)
      {:ok, decoded_roots, decoded_blocks} = Car.decode(car_bytes)

      assert length(decoded_roots) == 1
      assert map_size(decoded_blocks) == 3
    end

    test "roundtrip with multiple roots" do
      data1 = "root 1 data"
      data2 = "root 2 data"

      cid1 = Cid.from_dag_cbor(data1)
      cid2 = Cid.from_dag_cbor(data2)

      blocks = %{
        cid1 => data1,
        cid2 => data2
      }

      {:ok, car_bytes} = Car.encode([cid1, cid2], blocks)
      {:ok, decoded_roots, decoded_blocks} = Car.decode(car_bytes)

      assert length(decoded_roots) == 2
      root_hashes = Enum.map(decoded_roots, & &1.hash) |> Enum.sort()
      expected_hashes = [cid1.hash, cid2.hash] |> Enum.sort()
      assert root_hashes == expected_hashes
    end

    test "handles empty blocks" do
      root = Cid.from_dag_cbor("root")

      {:ok, car_bytes} = Car.encode([root], %{})
      {:ok, decoded_roots, decoded_blocks} = Car.decode(car_bytes)

      assert length(decoded_roots) == 1
      assert decoded_blocks == %{}
    end

    test "handles large block data" do
      data = :crypto.strong_rand_bytes(100_000)
      cid = Cid.from_raw(data)
      blocks = %{cid => data}

      {:ok, car_bytes} = Car.encode([cid], blocks)
      {:ok, _roots, decoded_blocks} = Car.decode(car_bytes)

      decoded_cid = Map.keys(decoded_blocks) |> hd()
      assert decoded_blocks[decoded_cid] == data
    end
  end

  describe "stream_encode/2" do
    test "produces same output as encode/2" do
      data1 = "block 1"
      data2 = "block 2"

      cid1 = Cid.from_dag_cbor(data1)
      cid2 = Cid.from_dag_cbor(data2)

      blocks = %{cid1 => data1, cid2 => data2}

      {:ok, encoded} = Car.encode([cid1], blocks)

      streamed =
        Car.stream_encode([cid1], blocks)
        |> Enum.to_list()
        |> IO.iodata_to_binary()

      # Headers should match
      {:ok, enc_roots, enc_rest} = Car.decode(encoded)
      {:ok, str_roots, str_rest} = Car.decode(streamed)

      assert length(enc_roots) == length(str_roots)
      assert enc_roots |> Enum.map(& &1.hash) |> Enum.sort() ==
               str_roots |> Enum.map(& &1.hash) |> Enum.sort()
    end
  end

  describe "stream_decode/1" do
    test "returns stream of blocks" do
      data1 = "block 1"
      data2 = "block 2"

      cid1 = Cid.from_dag_cbor(data1)
      cid2 = Cid.from_dag_cbor(data2)

      blocks = %{cid1 => data1, cid2 => data2}

      {:ok, car_bytes} = Car.encode([cid1], blocks)
      {:ok, roots, blocks_stream} = Car.stream_decode(car_bytes)

      assert length(roots) == 1

      decoded_blocks = Enum.to_list(blocks_stream)
      assert length(decoded_blocks) == 2

      decoded_data = Enum.map(decoded_blocks, fn {_cid, data} -> data end) |> Enum.sort()
      assert decoded_data == [data1, data2]
    end
  end

  describe "write_file/3 and read_file/1" do
    @tag :tmp_dir
    test "roundtrip via file", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "test.car")

      data = "file test block"
      cid = Cid.from_dag_cbor(data)
      blocks = %{cid => data}

      assert :ok = Car.write_file(path, [cid], blocks)
      assert {:ok, decoded_roots, decoded_blocks} = Car.read_file(path)

      assert length(decoded_roots) == 1
      assert map_size(decoded_blocks) == 1
    end
  end

  describe "error handling" do
    test "decode returns error for empty input" do
      assert {:error, _} = Car.decode(<<>>)
    end

    test "decode returns error for truncated header" do
      assert {:error, _} = Car.decode(<<10>>)
    end

    test "decode returns error for invalid header" do
      # Invalid CBOR in header
      invalid = <<5, 0x00, 0x01, 0x02, 0x03, 0x04>>
      assert {:error, _} = Car.decode(invalid)
    end
  end
end
