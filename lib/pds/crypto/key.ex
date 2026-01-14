defmodule Pds.Crypto.Key do
  @moduledoc """
  Cryptographic key generation and encoding for AT Protocol.

  Supports two elliptic curves:
  - secp256k1 (k256): Used by default in atproto, Bitcoin-style crypto
  - P-256 (p256): NIST curve, WebCrypto compatible

  Keys are encoded as did:key identifiers using multibase (base58btc).
  """

  # Multicodec prefixes (varint encoded)
  @secp256k1_prefix <<0xE7, 0x01>>
  @p256_prefix <<0x80, 0x24>>

  defstruct [:curve, :public_key, :private_key]

  @type curve :: :secp256k1 | :p256
  @type t :: %__MODULE__{
          curve: curve(),
          public_key: binary(),
          private_key: binary() | nil
        }

  @doc """
  Generate a new key pair.

  ## Examples

      iex> key = Pds.Crypto.Key.generate(:secp256k1)
      iex> key.curve
      :secp256k1
      iex> byte_size(key.public_key)
      33

      iex> key = Pds.Crypto.Key.generate(:p256)
      iex> key.curve
      :p256
      iex> byte_size(key.public_key)
      33

  """
  @spec generate(curve()) :: t()
  def generate(:secp256k1) do
    # Generate 32 random bytes for private key
    private_key = :crypto.strong_rand_bytes(32)
    {:ok, public_key} = ExSecp256k1.create_public_key(private_key)

    # Compress public key (33 bytes)
    compressed = compress_secp256k1(public_key)

    %__MODULE__{
      curve: :secp256k1,
      public_key: compressed,
      private_key: private_key
    }
  end

  @doc false
  @spec generate(:p256) :: t()
  def generate(:p256) do
    {public_key, private_key} = :crypto.generate_key(:ecdh, :prime256v1)

    # Compress public key
    compressed = compress_p256(public_key)

    %__MODULE__{
      curve: :p256,
      public_key: compressed,
      private_key: private_key
    }
  end

  @doc """
  Create a Key struct from a public key only (no private key).
  """
  @spec from_public_key(curve(), binary()) :: t()
  def from_public_key(curve, public_key) when curve in [:secp256k1, :p256] do
    %__MODULE__{
      curve: curve,
      public_key: public_key,
      private_key: nil
    }
  end

  @doc """
  Encode a key as a did:key identifier.

  ## Examples

      iex> key = Pds.Crypto.Key.generate(:secp256k1)
      iex> did_key = Pds.Crypto.Key.to_did_key(key)
      iex> String.starts_with?(did_key, "did:key:z")
      true

  """
  @spec to_did_key(t()) :: String.t()
  def to_did_key(%__MODULE__{curve: curve, public_key: public_key}) do
    prefix = multicodec_prefix(curve)
    bytes = prefix <> public_key
    encoded = Base58.encode(bytes)
    "did:key:z" <> encoded
  end

  @doc """
  Parse a did:key identifier to extract the key.

  ## Examples

      iex> key = Pds.Crypto.Key.generate(:secp256k1)
      iex> did_key = Pds.Crypto.Key.to_did_key(key)
      iex> {:ok, parsed} = Pds.Crypto.Key.from_did_key(did_key)
      iex> parsed.public_key == key.public_key
      true

  """
  @spec from_did_key(String.t()) :: {:ok, t()} | {:error, term()}
  def from_did_key("did:key:z" <> encoded) do
    bytes = Base58.decode(encoded)
    parse_multicodec_key(bytes)
  rescue
    _ -> {:error, :invalid_base58}
  end

  def from_did_key(_), do: {:error, :invalid_did_key_format}

  @doc """
  Get the uncompressed public key bytes.
  """
  @spec uncompressed_public_key(t()) :: binary()
  def uncompressed_public_key(%__MODULE__{curve: :secp256k1, public_key: compressed}) do
    decompress_secp256k1(compressed)
  end

  def uncompressed_public_key(%__MODULE__{curve: :p256, public_key: compressed}) do
    decompress_p256(compressed)
  end

  # Compress secp256k1 public key (65 bytes uncompressed -> 33 bytes compressed)
  defp compress_secp256k1(<<0x04, x::binary-32, y::binary-32>>) do
    # Compressed format: 0x02 if y is even, 0x03 if y is odd
    <<y_last_byte>> = binary_part(y, 31, 1)
    prefix = if rem(y_last_byte, 2) == 0, do: 0x02, else: 0x03
    <<prefix, x::binary>>
  end

  defp compress_secp256k1(<<prefix, _::binary-32>> = compressed)
       when prefix in [0x02, 0x03] do
    compressed
  end

  # Compress P-256 public key
  defp compress_p256(<<0x04, x::binary-32, y::binary-32>>) do
    <<y_last_byte>> = binary_part(y, 31, 1)
    prefix = if rem(y_last_byte, 2) == 0, do: 0x02, else: 0x03
    <<prefix, x::binary>>
  end

  defp compress_p256(<<prefix, _::binary-32>> = compressed)
       when prefix in [0x02, 0x03] do
    compressed
  end

  # Decompress secp256k1 public key
  defp decompress_secp256k1(<<prefix, x::binary-32>>) when prefix in [0x02, 0x03] do
    # Use ExSecp256k1 to decompress
    case ExSecp256k1.public_key_decompress(<<prefix, x::binary>>) do
      {:ok, uncompressed} -> uncompressed
      {:error, _} -> raise "Failed to decompress secp256k1 key"
    end
  end

  # Decompress P-256 public key
  defp decompress_p256(<<prefix, x::binary-32>>) when prefix in [0x02, 0x03] do
    # P-256 curve parameters
    p = 0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF
    a = 0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFC
    b = 0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B

    x_int = :binary.decode_unsigned(x)

    # y^2 = x^3 + ax + b (mod p)
    y_squared = mod_pow(x_int, 3, p)
    y_squared = rem(y_squared + rem(a * x_int, p) + b, p)

    # Calculate y using modular square root (Tonelli-Shanks simplified for p ≡ 3 mod 4)
    y = mod_pow(y_squared, div(p + 1, 4), p)

    # Choose correct y based on prefix
    y =
      if (prefix == 0x02 and rem(y, 2) != 0) or (prefix == 0x03 and rem(y, 2) == 0) do
        p - y
      else
        y
      end

    y_bytes = :binary.encode_unsigned(y) |> pad_to_32()

    <<0x04, x::binary, y_bytes::binary>>
  end

  defp mod_pow(base, exp, mod) do
    :crypto.mod_pow(base, exp, mod) |> :binary.decode_unsigned()
  end

  defp pad_to_32(bin) when byte_size(bin) < 32 do
    padding = 32 - byte_size(bin)
    :binary.copy(<<0>>, padding) <> bin
  end

  defp pad_to_32(bin), do: bin

  defp multicodec_prefix(:secp256k1), do: @secp256k1_prefix
  defp multicodec_prefix(:p256), do: @p256_prefix

  defp parse_multicodec_key(<<0xE7, 0x01, public_key::binary-33>>) do
    {:ok, from_public_key(:secp256k1, public_key)}
  end

  defp parse_multicodec_key(<<0x80, 0x24, public_key::binary-33>>) do
    {:ok, from_public_key(:p256, public_key)}
  end

  defp parse_multicodec_key(_), do: {:error, :unknown_key_type}
end
