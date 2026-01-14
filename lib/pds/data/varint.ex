defmodule Pds.Data.Varint do
  @moduledoc """
  Unsigned variable-length integer encoding (LEB128).

  Used in CID multicodec and multihash prefixes.
  """

  @doc """
  Encode an unsigned integer as a varint.

  ## Examples

      iex> Pds.Data.Varint.encode(1)
      <<1>>

      iex> Pds.Data.Varint.encode(127)
      <<127>>

      iex> Pds.Data.Varint.encode(128)
      <<128, 1>>

      iex> Pds.Data.Varint.encode(300)
      <<172, 2>>

      iex> Pds.Data.Varint.encode(0x71)
      <<113>>

  """
  @spec encode(non_neg_integer()) :: binary()
  def encode(n) when is_integer(n) and n >= 0 do
    do_encode(n, <<>>)
  end

  defp do_encode(n, acc) when n < 128 do
    acc <> <<n>>
  end

  defp do_encode(n, acc) do
    byte = Bitwise.bor(Bitwise.band(n, 0x7F), 0x80)
    do_encode(Bitwise.bsr(n, 7), acc <> <<byte>>)
  end

  @doc """
  Decode a varint from the beginning of a binary.

  Returns `{:ok, value, rest}` where `rest` is the remaining bytes,
  or `:error` if the binary is empty or truncated.

  ## Examples

      iex> Pds.Data.Varint.decode(<<1, 2, 3>>)
      {:ok, 1, <<2, 3>>}

      iex> Pds.Data.Varint.decode(<<128, 1, 99>>)
      {:ok, 128, <<99>>}

      iex> Pds.Data.Varint.decode(<<172, 2>>)
      {:ok, 300, <<>>}

      iex> Pds.Data.Varint.decode(<<>>)
      :error

  """
  @spec decode(binary()) :: {:ok, non_neg_integer(), binary()} | :error
  def decode(<<>>), do: :error

  def decode(bin) when is_binary(bin) do
    do_decode(bin, 0, 0)
  end

  defp do_decode(<<byte, rest::binary>>, acc, shift) when byte < 128 do
    value = Bitwise.bor(acc, Bitwise.bsl(byte, shift))
    {:ok, value, rest}
  end

  defp do_decode(<<byte, rest::binary>>, acc, shift) do
    acc = Bitwise.bor(acc, Bitwise.bsl(Bitwise.band(byte, 0x7F), shift))
    do_decode(rest, acc, shift + 7)
  end

  # Truncated varint (continuation bit set but no more bytes)
  defp do_decode(<<>>, _acc, _shift), do: :error
end
