defmodule Pds.Data.Cid do
  @moduledoc """
  Content Identifier (CID) v1 implementation for AT Protocol.

  Supports only the "blessed" formats:
  - Codec: dag-cbor (0x71) or raw (0x55)
  - Hash: sha-256 (0x12, 32 bytes)

  String representation uses base32lower with 'b' prefix.
  """

  alias Pds.Data.{Base32, Varint}

  @cid_version 1
  @codec_dag_cbor 0x71
  @codec_raw 0x55
  @hash_sha256 0x12
  @hash_length 32

  defstruct [:version, :codec, :hash]

  @type t :: %__MODULE__{
          version: 1,
          codec: :dag_cbor | :raw,
          hash: <<_::256>>
        }

  @doc """
  Create a CID from dag-cbor encoded data.

  ## Examples

      iex> cid = Pds.Data.Cid.from_dag_cbor(<<161, 97, 97, 1>>)
      iex> cid.codec
      :dag_cbor
      iex> byte_size(cid.hash)
      32

  """
  @spec from_dag_cbor(binary()) :: t()
  def from_dag_cbor(data) when is_binary(data) do
    hash = :crypto.hash(:sha256, data)

    %__MODULE__{
      version: @cid_version,
      codec: :dag_cbor,
      hash: hash
    }
  end

  @doc """
  Create a CID from raw blob data.
  """
  @spec from_raw(binary()) :: t()
  def from_raw(data) when is_binary(data) do
    hash = :crypto.hash(:sha256, data)

    %__MODULE__{
      version: @cid_version,
      codec: :raw,
      hash: hash
    }
  end

  @doc """
  Encode CID to binary format (for embedding in DAG-CBOR).

  ## Examples

      iex> cid = Pds.Data.Cid.from_dag_cbor("test")
      iex> bytes = Pds.Data.Cid.to_bytes(cid)
      iex> <<1, 0x71, 0x12, 0x20, _hash::binary-32>> = bytes
      iex> byte_size(bytes)
      36

  """
  @spec to_bytes(t()) :: binary()
  def to_bytes(%__MODULE__{version: 1, codec: codec, hash: hash}) do
    codec_byte = codec_to_byte(codec)

    Varint.encode(@cid_version) <>
      Varint.encode(codec_byte) <>
      Varint.encode(@hash_sha256) <>
      Varint.encode(@hash_length) <>
      hash
  end

  @doc """
  Encode CID to string format (base32lower with 'b' prefix).

  ## Examples

      iex> cid = Pds.Data.Cid.from_dag_cbor("test")
      iex> str = Pds.Data.Cid.to_string(cid)
      iex> String.starts_with?(str, "b")
      true

  """
  @spec to_string(t()) :: String.t()
  def to_string(%__MODULE__{} = cid) do
    "b" <> Base32.encode(to_bytes(cid))
  end

  @doc """
  Parse a CID from binary format.

  ## Examples

      iex> cid = Pds.Data.Cid.from_dag_cbor("test")
      iex> bytes = Pds.Data.Cid.to_bytes(cid)
      iex> {:ok, parsed} = Pds.Data.Cid.from_bytes(bytes)
      iex> parsed.hash == cid.hash
      true

  """
  @spec from_bytes(binary()) :: {:ok, t()} | {:error, term()}
  def from_bytes(bytes) when is_binary(bytes) do
    with {:ok, 1, rest} <- Varint.decode(bytes),
         {:ok, codec_byte, rest} <- Varint.decode(rest),
         {:ok, codec} <- byte_to_codec(codec_byte),
         {:ok, @hash_sha256, rest} <- Varint.decode(rest),
         {:ok, @hash_length, rest} <- Varint.decode(rest),
         <<hash::binary-32, _rest::binary>> <- rest do
      {:ok, %__MODULE__{version: 1, codec: codec, hash: hash}}
    else
      _ -> {:error, :invalid_cid}
    end
  end

  @doc """
  Parse a CID from string format (base32lower with 'b' prefix).

  ## Examples

      iex> cid = Pds.Data.Cid.from_dag_cbor("test")
      iex> str = Pds.Data.Cid.to_string(cid)
      iex> {:ok, parsed} = Pds.Data.Cid.from_string(str)
      iex> parsed.hash == cid.hash
      true

  """
  @spec from_string(String.t()) :: {:ok, t()} | {:error, term()}
  def from_string("b" <> encoded) do
    case Base32.decode(encoded) do
      {:ok, bytes} -> from_bytes(bytes)
      :error -> {:error, :invalid_base32}
    end
  end

  def from_string(_), do: {:error, :invalid_multibase_prefix}

  @doc """
  Check if a CID uses dag-cbor codec.
  """
  @spec dag_cbor?(t()) :: boolean()
  def dag_cbor?(%__MODULE__{codec: :dag_cbor}), do: true
  def dag_cbor?(_), do: false

  @doc """
  Check if a CID uses raw codec.
  """
  @spec raw?(t()) :: boolean()
  def raw?(%__MODULE__{codec: :raw}), do: true
  def raw?(_), do: false

  defp codec_to_byte(:dag_cbor), do: @codec_dag_cbor
  defp codec_to_byte(:raw), do: @codec_raw

  defp byte_to_codec(@codec_dag_cbor), do: {:ok, :dag_cbor}
  defp byte_to_codec(@codec_raw), do: {:ok, :raw}
  defp byte_to_codec(_), do: {:error, :unsupported_codec}
end

defimpl String.Chars, for: Pds.Data.Cid do
  def to_string(cid), do: Pds.Data.Cid.to_string(cid)
end

defimpl Inspect, for: Pds.Data.Cid do
  def inspect(cid, _opts) do
    "#Cid<#{Pds.Data.Cid.to_string(cid)}>"
  end
end
