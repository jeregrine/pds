defmodule Pds.Crypto.Signer do
  @moduledoc """
  ECDSA signing and verification for AT Protocol.

  Implements low-S signature normalization as required by atproto.
  Supports both secp256k1 and P-256 curves.
  """

  alias Pds.Crypto.Key

  # secp256k1 curve order
  @secp256k1_n 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141

  # P-256 curve order
  @p256_n 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551

  @doc """
  Sign a message hash with the given key.

  The message should already be hashed (32 bytes for SHA-256).
  Returns a low-S normalized signature.

  ## Examples

      iex> key = Pds.Crypto.Key.generate(:secp256k1)
      iex> hash = :crypto.hash(:sha256, "test message")
      iex> {:ok, sig} = Pds.Crypto.Signer.sign(key, hash)
      iex> byte_size(sig) in [64, 70, 71, 72]
      true

  """
  @spec sign(Key.t(), binary()) :: {:ok, binary()} | {:error, term()}
  def sign(%Key{curve: :secp256k1, private_key: private_key}, hash)
      when is_binary(hash) and byte_size(hash) == 32 and is_binary(private_key) do
    case ExSecp256k1.sign(hash, private_key) do
      {:ok, {r, s, _recovery_id}} ->
        # Combine r and s into 64-byte signature, ensure low-S
        signature = r <> s
        {:ok, normalize_low_s(signature, :secp256k1)}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def sign(%Key{curve: :p256, private_key: private_key}, hash)
      when is_binary(hash) and byte_size(hash) == 32 and is_binary(private_key) do
    # :crypto.sign returns DER-encoded signature
    der_sig = :crypto.sign(:ecdsa, :sha256, {:digest, hash}, [private_key, :prime256v1])

    # Decode DER, normalize to low-S, re-encode
    {r, s} = decode_der_signature(der_sig)
    {r, s} = normalize_s(r, s, :p256)

    {:ok, encode_der_signature(r, s)}
  rescue
    e -> {:error, {:sign_failed, e}}
  end

  def sign(%Key{private_key: nil}, _hash) do
    {:error, :no_private_key}
  end

  @doc """
  Sign data by first hashing it with SHA-256.

  ## Examples

      iex> key = Pds.Crypto.Key.generate(:secp256k1)
      iex> {:ok, sig} = Pds.Crypto.Signer.sign_data(key, "test message")
      iex> is_binary(sig)
      true

  """
  @spec sign_data(Key.t(), binary()) :: {:ok, binary()} | {:error, term()}
  def sign_data(%Key{} = key, data) when is_binary(data) do
    hash = :crypto.hash(:sha256, data)
    sign(key, hash)
  end

  @doc """
  Verify a signature against a message hash.

  ## Examples

      iex> key = Pds.Crypto.Key.generate(:secp256k1)
      iex> hash = :crypto.hash(:sha256, "test message")
      iex> {:ok, sig} = Pds.Crypto.Signer.sign(key, hash)
      iex> Pds.Crypto.Signer.verify(key, hash, sig)
      true

  """
  @spec verify(Key.t(), binary(), binary()) :: boolean()
  def verify(%Key{curve: :secp256k1, public_key: public_key}, hash, signature)
      when is_binary(hash) and byte_size(hash) == 32 do
    # Decompress public key if needed
    uncompressed = Key.uncompressed_public_key(%Key{curve: :secp256k1, public_key: public_key})

    case ExSecp256k1.verify(hash, signature, uncompressed) do
      :ok -> true
      _ -> false
    end
  end

  def verify(%Key{curve: :p256, public_key: public_key}, hash, signature)
      when is_binary(hash) and byte_size(hash) == 32 do
    # Decompress public key
    uncompressed = Key.uncompressed_public_key(%Key{curve: :p256, public_key: public_key})

    :crypto.verify(:ecdsa, :sha256, {:digest, hash}, signature, [uncompressed, :prime256v1])
  rescue
    _ -> false
  end

  @doc """
  Verify a signature against data (hashes the data first).
  """
  @spec verify_data(Key.t(), binary(), binary()) :: boolean()
  def verify_data(%Key{} = key, data, signature) when is_binary(data) do
    hash = :crypto.hash(:sha256, data)
    verify(key, hash, signature)
  end

  # Normalize 64-byte compact signature to low-S for secp256k1
  defp normalize_low_s(<<r::binary-32, s::binary-32>>, :secp256k1) do
    s_int = :binary.decode_unsigned(s)
    half_n = div(@secp256k1_n, 2)

    if s_int > half_n do
      new_s = @secp256k1_n - s_int
      new_s_bytes = :binary.encode_unsigned(new_s) |> pad_to_32()
      r <> new_s_bytes
    else
      <<r::binary, s::binary>>
    end
  end

  # Normalize (r, s) tuple to low-S
  defp normalize_s(r, s, curve) do
    n = curve_order(curve)
    half_n = div(n, 2)

    if s > half_n do
      {r, n - s}
    else
      {r, s}
    end
  end

  defp curve_order(:secp256k1), do: @secp256k1_n
  defp curve_order(:p256), do: @p256_n

  # Decode DER signature to (r, s) integers
  defp decode_der_signature(<<0x30, _len, 0x02, r_len, r::binary-size(r_len), 0x02, s_len, s::binary-size(s_len), _rest::binary>>) do
    r_int = :binary.decode_unsigned(r)
    s_int = :binary.decode_unsigned(s)
    {r_int, s_int}
  end

  # Encode (r, s) integers to DER signature
  defp encode_der_signature(r, s) do
    r_bytes = encode_der_integer(r)
    s_bytes = encode_der_integer(s)
    content = <<0x02, byte_size(r_bytes)>> <> r_bytes <> <<0x02, byte_size(s_bytes)>> <> s_bytes
    <<0x30, byte_size(content)>> <> content
  end

  defp encode_der_integer(n) do
    bytes = :binary.encode_unsigned(n)
    # Add leading zero if high bit is set (to indicate positive)
    if :binary.first(bytes) >= 0x80 do
      <<0x00>> <> bytes
    else
      bytes
    end
  end

  defp pad_to_32(bin) when byte_size(bin) < 32 do
    padding = 32 - byte_size(bin)
    :binary.copy(<<0>>, padding) <> bin
  end

  defp pad_to_32(bin), do: bin
end
