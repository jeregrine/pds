defmodule Pds.Auth.Session do
  @moduledoc """
  Session management for AT Protocol authentication.

  Stores active user sessions with their refresh tokens, allowing
  token refresh and session invalidation.

  Sessions are stored in ETS for fast access with optional DETS persistence.

  ## Session Structure

  Each session tracks:
  - `did` - The user's DID
  - `jti` - The refresh token's unique ID (used as session key)
  - `created_at` - When the session was created
  - `last_used_at` - When the session was last refreshed
  - `expires_at` - When the refresh token expires

  Reference: https://atproto.com/specs/xrpc#authentication
  """

  use GenServer

  alias Pds.Auth.Jwt

  @type session :: %{
          did: String.t(),
          jti: String.t(),
          created_at: integer(),
          last_used_at: integer(),
          expires_at: integer()
        }

  @type t :: pid() | atom()

  # Client API

  @doc """
  Start the session store.

  ## Options

    * `:name` - Register the process with this name (default: `__MODULE__`)
    * `:persist` - Enable DETS persistence (default: false)
    * `:dets_path` - Path for DETS file (default: "priv/sessions.dets")

  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc """
  Create a new session for a user.

  Returns the session record that was created.
  """
  @spec create(t(), String.t(), Jwt.t()) :: {:ok, session()} | {:error, term()}
  def create(store \\ __MODULE__, did, refresh_claims) do
    GenServer.call(store, {:create, did, refresh_claims})
  end

  @doc """
  Get a session by its JTI (refresh token ID).
  """
  @spec get(t(), String.t()) :: {:ok, session()} | {:error, :not_found}
  def get(store \\ __MODULE__, jti) do
    GenServer.call(store, {:get, jti})
  end

  @doc """
  Get all sessions for a DID.
  """
  @spec get_by_did(t(), String.t()) :: [session()]
  def get_by_did(store \\ __MODULE__, did) do
    GenServer.call(store, {:get_by_did, did})
  end

  @doc """
  Update the last_used_at timestamp for a session.

  Called when a refresh token is used.
  """
  @spec touch(t(), String.t()) :: :ok | {:error, :not_found}
  def touch(store \\ __MODULE__, jti) do
    GenServer.call(store, {:touch, jti})
  end

  @doc """
  Rotate a session with a new refresh token.

  Deletes the old session and creates a new one.
  Returns the new session.
  """
  @spec rotate(t(), String.t(), String.t(), Jwt.t()) ::
          {:ok, session()} | {:error, :not_found}
  def rotate(store \\ __MODULE__, old_jti, did, new_claims) do
    GenServer.call(store, {:rotate, old_jti, did, new_claims})
  end

  @doc """
  Delete a session by its JTI.
  """
  @spec delete(t(), String.t()) :: :ok
  def delete(store \\ __MODULE__, jti) do
    GenServer.call(store, {:delete, jti})
  end

  @doc """
  Delete all sessions for a DID.
  """
  @spec delete_all(t(), String.t()) :: :ok
  def delete_all(store \\ __MODULE__, did) do
    GenServer.call(store, {:delete_all, did})
  end

  @doc """
  Check if a session exists and is not expired.
  """
  @spec valid?(t(), String.t()) :: boolean()
  def valid?(store \\ __MODULE__, jti) do
    case get(store, jti) do
      {:ok, session} -> not expired?(session)
      {:error, :not_found} -> false
    end
  end

  @doc """
  Check if a session is expired.
  """
  @spec expired?(session()) :: boolean()
  def expired?(%{expires_at: expires_at}) do
    System.system_time(:second) >= expires_at
  end

  @doc """
  Clean up expired sessions.
  """
  @spec cleanup_expired(t()) :: {:ok, non_neg_integer()}
  def cleanup_expired(store \\ __MODULE__) do
    GenServer.call(store, :cleanup_expired)
  end

  @doc """
  Stop the session store.
  """
  @spec stop(t()) :: :ok
  def stop(store \\ __MODULE__) do
    GenServer.stop(store)
  end

  # Server Callbacks

  @impl true
  def init(opts) do
    persist = Keyword.get(opts, :persist, false)
    dets_path = Keyword.get(opts, :dets_path, ~c"priv/sessions.dets")

    # Create ETS table for sessions
    # Using :set with jti as key
    ets_table = :ets.new(:sessions, [:set, :protected])

    # Secondary index: did -> [jti]
    did_index = :ets.new(:sessions_by_did, [:bag, :protected])

    state = %{
      ets_table: ets_table,
      did_index: did_index,
      persist: persist,
      dets_table: nil
    }

    state =
      if persist do
        case :dets.open_file(:sessions_dets, file: dets_path, type: :set) do
          {:ok, dets_table} ->
            # Load from DETS into ETS
            :dets.traverse(dets_table, fn {jti, session} ->
              :ets.insert(ets_table, {jti, session})
              :ets.insert(did_index, {session.did, jti})
              :continue
            end)

            %{state | dets_table: dets_table}

          {:error, _reason} ->
            state
        end
      else
        state
      end

    {:ok, state}
  end

  @impl true
  def handle_call({:create, did, refresh_claims}, _from, state) do
    now = System.system_time(:second)

    session = %{
      did: did,
      jti: refresh_claims.jti,
      created_at: now,
      last_used_at: now,
      expires_at: refresh_claims.exp
    }

    :ets.insert(state.ets_table, {session.jti, session})
    :ets.insert(state.did_index, {did, session.jti})

    if state.persist && state.dets_table do
      :dets.insert(state.dets_table, {session.jti, session})
    end

    {:reply, {:ok, session}, state}
  end

  @impl true
  def handle_call({:get, jti}, _from, state) do
    result =
      case :ets.lookup(state.ets_table, jti) do
        [{^jti, session}] -> {:ok, session}
        [] -> {:error, :not_found}
      end

    {:reply, result, state}
  end

  @impl true
  def handle_call({:get_by_did, did}, _from, state) do
    jtis =
      :ets.lookup(state.did_index, did)
      |> Enum.map(fn {_did, jti} -> jti end)

    sessions =
      Enum.flat_map(jtis, fn jti ->
        case :ets.lookup(state.ets_table, jti) do
          [{^jti, session}] -> [session]
          [] -> []
        end
      end)

    {:reply, sessions, state}
  end

  @impl true
  def handle_call({:touch, jti}, _from, state) do
    result =
      case :ets.lookup(state.ets_table, jti) do
        [{^jti, session}] ->
          now = System.system_time(:second)
          updated = %{session | last_used_at: now}
          :ets.insert(state.ets_table, {jti, updated})

          if state.persist && state.dets_table do
            :dets.insert(state.dets_table, {jti, updated})
          end

          :ok

        [] ->
          {:error, :not_found}
      end

    {:reply, result, state}
  end

  @impl true
  def handle_call({:rotate, old_jti, did, new_claims}, _from, state) do
    result =
      case :ets.lookup(state.ets_table, old_jti) do
        [{^old_jti, old_session}] ->
          # Delete old session
          :ets.delete(state.ets_table, old_jti)
          :ets.delete_object(state.did_index, {old_session.did, old_jti})

          if state.persist && state.dets_table do
            :dets.delete(state.dets_table, old_jti)
          end

          # Create new session
          now = System.system_time(:second)

          new_session = %{
            did: did,
            jti: new_claims.jti,
            created_at: old_session.created_at,
            last_used_at: now,
            expires_at: new_claims.exp
          }

          :ets.insert(state.ets_table, {new_session.jti, new_session})
          :ets.insert(state.did_index, {did, new_session.jti})

          if state.persist && state.dets_table do
            :dets.insert(state.dets_table, {new_session.jti, new_session})
          end

          {:ok, new_session}

        [] ->
          {:error, :not_found}
      end

    {:reply, result, state}
  end

  @impl true
  def handle_call({:delete, jti}, _from, state) do
    case :ets.lookup(state.ets_table, jti) do
      [{^jti, session}] ->
        :ets.delete(state.ets_table, jti)
        :ets.delete_object(state.did_index, {session.did, jti})

        if state.persist && state.dets_table do
          :dets.delete(state.dets_table, jti)
        end

      [] ->
        :ok
    end

    {:reply, :ok, state}
  end

  @impl true
  def handle_call({:delete_all, did}, _from, state) do
    jtis =
      :ets.lookup(state.did_index, did)
      |> Enum.map(fn {_did, jti} -> jti end)

    Enum.each(jtis, fn jti ->
      :ets.delete(state.ets_table, jti)

      if state.persist && state.dets_table do
        :dets.delete(state.dets_table, jti)
      end
    end)

    :ets.delete(state.did_index, did)

    {:reply, :ok, state}
  end

  @impl true
  def handle_call(:cleanup_expired, _from, state) do
    now = System.system_time(:second)

    # Find all expired sessions
    expired =
      :ets.tab2list(state.ets_table)
      |> Enum.filter(fn {_jti, session} -> session.expires_at < now end)

    # Delete them
    Enum.each(expired, fn {jti, session} ->
      :ets.delete(state.ets_table, jti)
      :ets.delete_object(state.did_index, {session.did, jti})

      if state.persist && state.dets_table do
        :dets.delete(state.dets_table, jti)
      end
    end)

    {:reply, {:ok, length(expired)}, state}
  end

  @impl true
  def terminate(_reason, state) do
    if state.persist && state.dets_table do
      :dets.close(state.dets_table)
    end

    :ok
  end
end
