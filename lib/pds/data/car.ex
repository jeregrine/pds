defmodule Pds.Data.Car do
  @moduledoc """
  CAR (Content Addressable aRchive) v1 file format for AT Protocol.

  CAR files are used to export and import repository data as a stream of
  content-addressed blocks. Each block is prefixed with its CID.

  ## Format

  A CAR file consists of:
  1. Header: Varint-length-prefixed DAG-CBOR map with:
     - `version`: 1
     - `roots`: Array of root CIDs
  2. Blocks: Sequence of blocks, each:
     - Varint length prefix (CID bytes + data bytes)
     - CID bytes
     - Block data

  Reference: https://ipld.io/specs/transport/car/carv1/
  """

  alias Pds.Data.{Cbor, Cid, Varint}

  @car_version 1

  @type block :: {Cid.t(), binary()}
  @type blocks :: %{Cid.t() => binary()}

  @doc """
  Encode blocks to a CAR file binary.

  Takes a list of root CIDs and a map of CID -> block data.

  ## Examples

      iex> root = Pds.Data.Cid.from_dag_cbor("data")
      iex> blocks = %{root => "data"}
      iex> {:ok, car} = Pds.Data.Car.encode([root], blocks)
      iex> is_binary(car)
      true

  """
  @spec encode([Cid.t()], blocks()) :: {:ok, binary()} | {:error, term()}
  def encode(roots, blocks) when is_list(roots) and is_map(blocks) do
    with {:ok, header_bytes} <- encode_header(roots),
         {:ok, blocks_bytes} <- encode_blocks(blocks) do
      {:ok, header_bytes <> blocks_bytes}
    end
  end

  @doc """
  Decode a CAR file binary to roots and blocks.

  Returns `{:ok, roots, blocks}` where roots is a list of CIDs and
  blocks is a map of CID -> block data.
  """
  @spec decode(binary()) :: {:ok, [Cid.t()], blocks()} | {:error, term()}
  def decode(car_bytes) when is_binary(car_bytes) do
    with {:ok, roots, rest} <- decode_header(car_bytes),
         {:ok, blocks} <- decode_blocks(rest) do
      {:ok, roots, blocks}
    end
  end

  @doc """
  Stream-encode blocks to a CAR file.

  Returns an Enumerable that yields binary chunks suitable for streaming.
  """
  @spec stream_encode([Cid.t()], Enumerable.t()) :: Enumerable.t()
  def stream_encode(roots, blocks_enum) do
    Stream.concat(
      # Header first
      Stream.map([nil], fn _ ->
        {:ok, header} = encode_header(roots)
        header
      end),
      # Then blocks
      Stream.map(blocks_enum, fn {cid, data} ->
        encode_block(cid, data)
      end)
    )
  end

  @doc """
  Stream-decode a CAR file from binary chunks.

  Returns `{:ok, roots, blocks_stream}` where blocks_stream is an
  Enumerable of `{cid, data}` tuples.
  """
  @spec stream_decode(binary()) :: {:ok, [Cid.t()], Enumerable.t()} | {:error, term()}
  def stream_decode(car_bytes) do
    case decode_header(car_bytes) do
      {:ok, roots, rest} ->
        blocks_stream =
          Stream.unfold(rest, fn
            <<>> ->
              nil

            data ->
              case decode_one_block(data) do
                {:ok, cid, block_data, remaining} ->
                  {{cid, block_data}, remaining}

                {:error, _} ->
                  nil
              end
          end)

        {:ok, roots, blocks_stream}

      error ->
        error
    end
  end

  @doc """
  Write a CAR file to disk.
  """
  @spec write_file(Path.t(), [Cid.t()], blocks()) :: :ok | {:error, term()}
  def write_file(path, roots, blocks) do
    case encode(roots, blocks) do
      {:ok, car_bytes} ->
        File.write(path, car_bytes)

      error ->
        error
    end
  end

  @doc """
  Read a CAR file from disk.
  """
  @spec read_file(Path.t()) :: {:ok, [Cid.t()], blocks()} | {:error, term()}
  def read_file(path) do
    case File.read(path) do
      {:ok, car_bytes} ->
        decode(car_bytes)

      error ->
        error
    end
  end

  # Private functions

  defp encode_header(roots) do
    header_map = %{
      "version" => @car_version,
      "roots" => roots
    }

    case Cbor.encode(header_map) do
      {:ok, header_cbor} ->
        length_prefix = Varint.encode(byte_size(header_cbor))
        {:ok, length_prefix <> header_cbor}

      error ->
        error
    end
  end

  defp encode_blocks(blocks) do
    blocks_bytes =
      blocks
      |> Enum.map(fn {cid, data} -> encode_block(cid, data) end)
      |> IO.iodata_to_binary()

    {:ok, blocks_bytes}
  end

  defp encode_block(%Cid{} = cid, data) when is_binary(data) do
    cid_bytes = Cid.to_bytes(cid)
    block_bytes = cid_bytes <> data
    length_prefix = Varint.encode(byte_size(block_bytes))
    length_prefix <> block_bytes
  end

  defp decode_header(car_bytes) do
    case Varint.decode(car_bytes) do
      {:ok, header_length, rest} ->
        if byte_size(rest) < header_length do
          {:error, :incomplete_header}
        else
          <<header_cbor::binary-size(header_length), remaining::binary>> = rest

          case Cbor.decode(header_cbor) do
            {:ok, %{"version" => version, "roots" => roots}} when version == @car_version ->
              {:ok, roots, remaining}

            {:ok, %{"version" => version}} ->
              {:error, {:unsupported_version, version}}

            {:ok, _} ->
              {:error, :invalid_header_structure}

            error ->
              error
          end
        end

      :error ->
        {:error, :invalid_header_length}
    end
  end

  defp decode_blocks(data) do
    do_decode_blocks(data, %{})
  end

  defp do_decode_blocks(<<>>, acc) do
    {:ok, acc}
  end

  defp do_decode_blocks(data, acc) do
    case decode_one_block(data) do
      {:ok, cid, block_data, remaining} ->
        do_decode_blocks(remaining, Map.put(acc, cid, block_data))

      error ->
        error
    end
  end

  defp decode_one_block(data) do
    case Varint.decode(data) do
      {:ok, block_length, rest} ->
        if byte_size(rest) < block_length do
          {:error, :incomplete_block}
        else
          <<block_bytes::binary-size(block_length), remaining::binary>> = rest

          # Parse CID from start of block
          case parse_cid_from_block(block_bytes) do
            {:ok, cid, block_data} ->
              {:ok, cid, block_data, remaining}

            error ->
              error
          end
        end

      :error ->
        {:error, :invalid_block_length}
    end
  end

  defp parse_cid_from_block(block_bytes) do
    # CID v1 format: version(varint) + codec(varint) + multihash
    # We need to parse just enough to know the CID length
    with {:ok, _version, rest1} <- Varint.decode(block_bytes),
         {:ok, _codec, rest2} <- Varint.decode(rest1),
         {:ok, _hash_code, rest3} <- Varint.decode(rest2),
         {:ok, hash_length, rest4} <- Varint.decode(rest3) do
      if byte_size(rest4) < hash_length do
        {:error, :incomplete_cid}
      else
        <<_hash::binary-size(hash_length), block_data::binary>> = rest4

        # Calculate CID bytes length
        cid_length =
          byte_size(block_bytes) - byte_size(block_data)

        <<cid_bytes::binary-size(cid_length), _::binary>> = block_bytes

        case Cid.from_bytes(cid_bytes) do
          {:ok, cid} ->
            {:ok, cid, block_data}

          error ->
            error
        end
      end
    else
      :error -> {:error, :invalid_cid_format}
      error -> error
    end
  end
end
