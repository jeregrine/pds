defmodule Pds.Data.Base32 do
  @moduledoc """
  Lowercase base32 encoding without padding (RFC 4648).

  Used for CID string representation in AT Protocol.
  """

  @alphabet ~c"abcdefghijklmnopqrstuvwxyz234567"
  @decode_map @alphabet |> Enum.with_index() |> Map.new()

  @doc """
  Encode binary data as lowercase base32 without padding.

  ## Examples

      iex> Pds.Data.Base32.encode(<<0, 1, 2>>)
      "aaaqe"

      iex> Pds.Data.Base32.encode("hello")
      "nbswy3dp"

  """
  @spec encode(binary()) :: String.t()
  def encode(data) when is_binary(data) do
    do_encode(data, [])
    |> Enum.reverse()
    |> IO.iodata_to_binary()
  end

  defp do_encode(<<>>, acc), do: acc

  # 5 bytes -> 8 chars (40 bits, clean)
  defp do_encode(<<a::5, b::5, c::5, d::5, e::5, f::5, g::5, h::5, rest::binary>>, acc) do
    chars = [
      char_at(a),
      char_at(b),
      char_at(c),
      char_at(d),
      char_at(e),
      char_at(f),
      char_at(g),
      char_at(h)
    ]

    do_encode(rest, [chars | acc])
  end

  # 4 bytes -> 7 chars (32 bits)
  defp do_encode(<<a::5, b::5, c::5, d::5, e::5, f::5, g::2>>, acc) do
    chars = [
      char_at(a),
      char_at(b),
      char_at(c),
      char_at(d),
      char_at(e),
      char_at(f),
      char_at(Bitwise.bsl(g, 3))
    ]

    [chars | acc]
  end

  # 3 bytes -> 5 chars (24 bits)
  defp do_encode(<<a::5, b::5, c::5, d::5, e::4>>, acc) do
    chars = [
      char_at(a),
      char_at(b),
      char_at(c),
      char_at(d),
      char_at(Bitwise.bsl(e, 1))
    ]

    [chars | acc]
  end

  # 2 bytes -> 4 chars (16 bits)
  defp do_encode(<<a::5, b::5, c::5, d::1>>, acc) do
    chars = [
      char_at(a),
      char_at(b),
      char_at(c),
      char_at(Bitwise.bsl(d, 4))
    ]

    [chars | acc]
  end

  # 1 byte -> 2 chars (8 bits)
  defp do_encode(<<a::5, b::3>>, acc) do
    chars = [char_at(a), char_at(Bitwise.bsl(b, 2))]
    [chars | acc]
  end

  defp char_at(index), do: Enum.at(@alphabet, index)

  @doc """
  Decode a lowercase base32 string (without padding) to binary.

  ## Examples

      iex> Pds.Data.Base32.decode("aaaqe")
      {:ok, <<0, 1, 2>>}

      iex> Pds.Data.Base32.decode("nbswy3dp")
      {:ok, "hello"}

      iex> Pds.Data.Base32.decode("INVALID!")
      :error

  """
  @spec decode(String.t()) :: {:ok, binary()} | :error
  def decode(string) when is_binary(string) do
    string = String.downcase(string)

    with {:ok, indices} <- chars_to_indices(string) do
      {:ok, indices_to_binary(indices)}
    end
  end

  defp chars_to_indices(string) do
    string
    |> String.to_charlist()
    |> Enum.reduce_while({:ok, []}, fn char, {:ok, acc} ->
      case Map.get(@decode_map, char) do
        nil -> {:halt, :error}
        idx -> {:cont, {:ok, [idx | acc]}}
      end
    end)
    |> case do
      {:ok, indices} -> {:ok, Enum.reverse(indices)}
      :error -> :error
    end
  end

  defp indices_to_binary([]), do: <<>>

  defp indices_to_binary(indices) do
    # Build a bitstring from all 5-bit indices
    bits = Enum.reduce(indices, <<>>, fn idx, acc ->
      <<acc::bitstring, idx::5>>
    end)

    # Extract only the complete bytes
    byte_count = div(length(indices) * 5, 8)
    <<result::binary-size(byte_count), _::bitstring>> = bits
    result
  end
end
