defmodule Pds.Sync.Sequence do
  @moduledoc """
  Sequence number management for firehose events.

  Maintains a monotonically increasing sequence number for each event
  emitted on the firehose. Subscribers can use sequence numbers to:
  - Resume from a specific point after disconnection
  - Detect gaps in the event stream
  - Track sync progress

  Sequence numbers are persisted to survive restarts.

  Reference: https://atproto.com/specs/event-stream
  """

  use GenServer

  @type t :: pid() | atom()
  @type seq :: non_neg_integer()

  # Client API

  @doc """
  Start the sequence manager.

  ## Options

    * `:name` - Register with this name (default: `__MODULE__`)
    * `:persist` - Enable DETS persistence (default: false)
    * `:dets_path` - Path for DETS file (default: "priv/sequence.dets")
    * `:initial` - Initial sequence number (default: 0)

  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc """
  Get the current sequence number without incrementing.
  """
  @spec current(t()) :: seq()
  def current(server \\ __MODULE__) do
    GenServer.call(server, :current)
  end

  @doc """
  Get the next sequence number and increment.

  Returns the new sequence number.
  """
  @spec next(t()) :: seq()
  def next(server \\ __MODULE__) do
    GenServer.call(server, :next)
  end

  @doc """
  Reserve a batch of sequence numbers.

  Returns `{start_seq, end_seq}` inclusive range.
  Useful for bulk operations.
  """
  @spec reserve(t(), pos_integer()) :: {seq(), seq()}
  def reserve(server \\ __MODULE__, count) when count > 0 do
    GenServer.call(server, {:reserve, count})
  end

  @doc """
  Reset the sequence to a specific value.

  Use with caution - this can cause gaps or duplicates
  if subscribers have already seen higher numbers.
  """
  @spec reset(t(), seq()) :: :ok
  def reset(server \\ __MODULE__, value) when value >= 0 do
    GenServer.call(server, {:reset, value})
  end

  @doc """
  Stop the sequence manager.
  """
  @spec stop(t()) :: :ok
  def stop(server \\ __MODULE__) do
    GenServer.stop(server)
  end

  # Server Callbacks

  @impl true
  def init(opts) do
    persist = Keyword.get(opts, :persist, false)
    dets_path = Keyword.get(opts, :dets_path, ~c"priv/sequence.dets")
    initial = Keyword.get(opts, :initial, 0)

    state = %{
      seq: initial,
      persist: persist,
      dets_table: nil
    }

    state =
      if persist do
        case :dets.open_file(:sequence_dets, file: dets_path, type: :set) do
          {:ok, dets_table} ->
            # Load persisted sequence
            seq =
              case :dets.lookup(dets_table, :current_seq) do
                [{:current_seq, saved_seq}] -> max(saved_seq, initial)
                [] -> initial
              end

            state = %{state | seq: seq, dets_table: dets_table}
            # Persist in case initial was higher than saved
            persist_seq(state)
            state

          {:error, _reason} ->
            state
        end
      else
        state
      end

    {:ok, state}
  end

  @impl true
  def handle_call(:current, _from, state) do
    {:reply, state.seq, state}
  end

  @impl true
  def handle_call(:next, _from, state) do
    new_seq = state.seq + 1
    state = %{state | seq: new_seq}
    persist_seq(state)
    {:reply, new_seq, state}
  end

  @impl true
  def handle_call({:reserve, count}, _from, state) do
    start_seq = state.seq + 1
    end_seq = state.seq + count
    state = %{state | seq: end_seq}
    persist_seq(state)
    {:reply, {start_seq, end_seq}, state}
  end

  @impl true
  def handle_call({:reset, value}, _from, state) do
    state = %{state | seq: value}
    persist_seq(state)
    {:reply, :ok, state}
  end

  @impl true
  def terminate(_reason, state) do
    if state.persist && state.dets_table do
      :dets.close(state.dets_table)
    end

    :ok
  end

  # Private helpers

  defp persist_seq(%{persist: true, dets_table: table, seq: seq}) when table != nil do
    :dets.insert(table, {:current_seq, seq})
  end

  defp persist_seq(_state), do: :ok
end
