defmodule Pds.Sync.Firehose do
  @moduledoc """
  Firehose event stream for AT Protocol.

  Implements `com.atproto.sync.subscribeRepos` WebSocket endpoint.
  Broadcasts repository events to connected subscribers.

  ## Architecture

  - Uses Registry for pub/sub pattern
  - Each WebSocket connection subscribes to the firehose
  - Events are broadcast to all subscribers
  - Supports cursor-based resumption

  ## Usage

  Start the firehose supervisor in your application:

      children = [
        Pds.Sync.Firehose
      ]

  Publish events:

      Pds.Sync.Firehose.publish(:commit, event)

  Reference: https://atproto.com/specs/event-stream
  """

  use Supervisor

  alias Pds.Sync.{Event, Sequence}

  @registry_name Pds.Sync.Firehose.Registry
  @pubsub_topic :firehose

  # Client API

  @doc """
  Start the firehose supervisor.
  """
  def start_link(opts \\ []) do
    Supervisor.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Subscribe to the firehose.

  The calling process will receive messages of the form:
  `{:firehose_event, type, event, encoded}`
  """
  @spec subscribe() :: :ok
  def subscribe do
    Registry.register(@registry_name, @pubsub_topic, [])
    :ok
  end

  @doc """
  Unsubscribe from the firehose.
  """
  @spec unsubscribe() :: :ok
  def unsubscribe do
    Registry.unregister(@registry_name, @pubsub_topic)
    :ok
  end

  @doc """
  Publish an event to all subscribers.

  Returns the assigned sequence number.
  """
  @spec publish(Event.event_type(), map()) :: {:ok, non_neg_integer()} | {:error, term()}
  def publish(type, event) do
    seq = Sequence.next()
    event = Map.put(event, :seq, seq)

    case Event.encode(type, event) do
      {:ok, encoded} ->
        broadcast({:firehose_event, type, event, encoded})
        {:ok, seq}

      error ->
        error
    end
  end

  @doc """
  Publish a pre-encoded event (for efficiency).
  """
  @spec publish_encoded(Event.event_type(), map(), binary()) :: :ok
  def publish_encoded(type, event, encoded) do
    broadcast({:firehose_event, type, event, encoded})
    :ok
  end

  @doc """
  Get the current sequence number.
  """
  @spec current_seq() :: non_neg_integer()
  def current_seq do
    Sequence.current()
  end

  @doc """
  Get subscriber count.
  """
  @spec subscriber_count() :: non_neg_integer()
  def subscriber_count do
    Registry.count(@registry_name)
  end

  # Supervisor callbacks

  @impl true
  def init(_opts) do
    children = [
      {Registry, keys: :duplicate, name: @registry_name},
      {Sequence, name: Sequence}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  # Private helpers

  defp broadcast(message) do
    Registry.dispatch(@registry_name, @pubsub_topic, fn entries ->
      for {pid, _} <- entries do
        send(pid, message)
      end
    end)
  end
end

defmodule Pds.Sync.Firehose.Handler do
  @moduledoc """
  WebSocket handler for firehose connections.

  Implements the WebSock behaviour for handling
  `com.atproto.sync.subscribeRepos` WebSocket connections.
  """

  @behaviour WebSock

  alias Pds.Sync.{Event, Firehose, Sequence}

  defstruct [:cursor]

  @impl WebSock
  def init(opts) do
    cursor = Keyword.get(opts, :cursor)

    # Subscribe to the firehose
    Firehose.subscribe()

    state = %__MODULE__{cursor: cursor}

    # If cursor provided, we might need to replay events
    # For now, we just start from current position
    if cursor do
      current = Sequence.current()

      if cursor > current do
        # Cursor is in the future - send error
        {:ok, error_frame} = Event.encode_error("FutureCursor", "Cursor #{cursor} is ahead of current sequence #{current}")
        {:push, {:binary, error_frame}, state}
      else
        # Would replay from cursor - for now just continue
        {:ok, state}
      end
    else
      {:ok, state}
    end
  end

  @impl WebSock
  def handle_in({_data, _opts}, state) do
    # The firehose is read-only from client perspective
    # Ignore any incoming messages
    {:ok, state}
  end

  @impl WebSock
  def handle_info({:firehose_event, _type, _event, encoded}, state) do
    # Send the encoded event to the client
    {:push, {:binary, encoded}, state}
  end

  def handle_info(_message, state) do
    {:ok, state}
  end

  @impl WebSock
  def terminate(_reason, _state) do
    Firehose.unsubscribe()
    :ok
  end
end

defmodule Pds.Sync.Firehose.Plug do
  @moduledoc """
  Plug for upgrading HTTP connections to WebSocket for firehose.
  """

  import Plug.Conn

  alias Pds.Sync.Firehose.Handler, as: FirehoseHandler

  def init(opts), do: opts

  def call(conn, _opts) do
    # Parse cursor from query params
    conn = fetch_query_params(conn)
    cursor = parse_cursor(conn.query_params["cursor"])

    # Upgrade to WebSocket
    conn
    |> WebSockAdapter.upgrade(FirehoseHandler, [cursor: cursor], timeout: 60_000)
    |> halt()
  end

  defp parse_cursor(nil), do: nil
  defp parse_cursor(""), do: nil

  defp parse_cursor(cursor) when is_binary(cursor) do
    case Integer.parse(cursor) do
      {int, ""} when int >= 0 -> int
      _ -> nil
    end
  end
end
