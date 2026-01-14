defmodule Pds.Data.Tid do
  @moduledoc """
  Timestamp Identifier (TID) generation for AT Protocol.

  TIDs are 64-bit identifiers encoded as 13-character base32-sortable strings.
  They contain:
  - 53 bits: microseconds since Unix epoch
  - 10 bits: clock identifier (for collision avoidance)
  - 1 bit: reserved (always 0)

  TIDs are lexicographically sortable and roughly correspond to creation time.
  """

  # Base32-sortable alphabet (different from standard base32 for sort order)
  @alphabet ~c"234567abcdefghijklmnopqrstuvwxyz"
  @decode_map @alphabet |> Enum.with_index() |> Map.new()

  @tid_length 13

  @doc """
  Generate a new TID using current timestamp.

  ## Examples

      iex> tid = Pds.Data.Tid.new()
      iex> String.length(tid)
      13

  """
  @spec new() :: String.t()
  def new do
    from_timestamp(System.system_time(:microsecond))
  end

  @doc """
  Generate a TID from a specific microsecond timestamp.

  ## Examples

      iex> tid = Pds.Data.Tid.from_timestamp(1_700_000_000_000_000)
      iex> String.length(tid)
      13

  """
  @spec from_timestamp(non_neg_integer()) :: String.t()
  def from_timestamp(microseconds) when is_integer(microseconds) and microseconds >= 0 do
    # Clock ID: random 10 bits
    clock_id = :rand.uniform(1024) - 1

    from_timestamp(microseconds, clock_id)
  end

  @doc """
  Generate a TID from a specific microsecond timestamp and clock ID.
  """
  @spec from_timestamp(non_neg_integer(), non_neg_integer()) :: String.t()
  def from_timestamp(microseconds, clock_id)
      when is_integer(microseconds) and microseconds >= 0 and
             is_integer(clock_id) and clock_id >= 0 and clock_id < 1024 do
    # Pack into 64 bits: timestamp(53) | clock_id(10) | reserved(1)
    value = Bitwise.bsl(microseconds, 11) |> Bitwise.bor(Bitwise.bsl(clock_id, 1))

    encode(value)
  end

  @doc """
  Parse a TID string to extract the timestamp in microseconds.

  ## Examples

      iex> tid = Pds.Data.Tid.from_timestamp(1_700_000_000_000_000, 0)
      iex> {:ok, ts, _clock_id} = Pds.Data.Tid.parse(tid)
      iex> ts
      1_700_000_000_000_000

  """
  @spec parse(String.t()) :: {:ok, non_neg_integer(), non_neg_integer()} | {:error, term()}
  def parse(tid) when is_binary(tid) and byte_size(tid) == @tid_length do
    case decode(tid) do
      {:ok, value} ->
        # Unpack: timestamp(53) | clock_id(10) | reserved(1)
        timestamp = Bitwise.bsr(value, 11)
        clock_id = Bitwise.band(Bitwise.bsr(value, 1), 0x3FF)
        {:ok, timestamp, clock_id}

      :error ->
        {:error, :invalid_tid}
    end
  end

  def parse(_), do: {:error, :invalid_tid_length}

  @doc """
  Extract timestamp from a TID as a DateTime.

  ## Examples

      iex> tid = Pds.Data.Tid.from_timestamp(1_700_000_000_000_000, 0)
      iex> {:ok, dt} = Pds.Data.Tid.to_datetime(tid)
      iex> dt.year
      2023

  """
  @spec to_datetime(String.t()) :: {:ok, DateTime.t()} | {:error, term()}
  def to_datetime(tid) do
    case parse(tid) do
      {:ok, microseconds, _clock_id} ->
        DateTime.from_unix(microseconds, :microsecond)

      {:error, _} = error ->
        error
    end
  end

  @doc """
  Validate a TID string format.

  ## Examples

      iex> Pds.Data.Tid.valid?("3jzfcijpj2z2a")
      true

      iex> Pds.Data.Tid.valid?("invalid")
      false

  """
  @spec valid?(String.t()) :: boolean()
  def valid?(tid) when is_binary(tid) do
    byte_size(tid) == @tid_length and
      tid |> String.to_charlist() |> Enum.all?(&Map.has_key?(@decode_map, &1))
  end

  def valid?(_), do: false

  # Encode 64-bit value to 13-char base32-sortable
  defp encode(value) do
    do_encode(value, @tid_length, [])
    |> IO.iodata_to_binary()
  end

  defp do_encode(_value, 0, acc), do: acc

  defp do_encode(value, remaining, acc) do
    index = Bitwise.band(value, 0x1F)
    char = Enum.at(@alphabet, index)
    do_encode(Bitwise.bsr(value, 5), remaining - 1, [char | acc])
  end

  # Decode 13-char base32-sortable to 64-bit value
  defp decode(tid) do
    tid
    |> String.to_charlist()
    |> Enum.reduce_while({:ok, 0}, fn char, {:ok, acc} ->
      case Map.get(@decode_map, char) do
        nil -> {:halt, :error}
        index -> {:cont, {:ok, Bitwise.bsl(acc, 5) |> Bitwise.bor(index)}}
      end
    end)
  end
end
