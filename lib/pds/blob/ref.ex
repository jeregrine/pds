defmodule Pds.Blob.Ref do
  @moduledoc """
  Blob reference tracking for AT Protocol repositories.

  Tracks which blobs are referenced by which records, enabling:
  - Garbage collection of unreferenced blobs
  - Blob usage statistics per repository
  - Prevention of orphaned blobs

  ## Usage

  When a record is created/updated with blob references:

      Pds.Blob.Ref.add_refs(repo_did, record_uri, [blob_cid1, blob_cid2])

  When a record is deleted:

      Pds.Blob.Ref.remove_refs(repo_did, record_uri)

  Reference: https://atproto.com/specs/repository#blob-references
  """

  use GenServer

  alias Pds.Data.Cid

  @type t :: pid() | atom()
  @type did :: String.t()
  @type record_uri :: String.t()
  @type cid_string :: String.t()

  @type ref_info :: %{
          did: did(),
          record_uri: record_uri(),
          created_at: integer()
        }

  # Client API

  @doc """
  Start the blob reference tracker.

  ## Options

    * `:name` - Register with this name (default: `__MODULE__`)
    * `:persist` - Enable DETS persistence (default: false)
    * `:dets_path` - Path for DETS file

  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc """
  Add blob references for a record.

  Associates the given blob CIDs with the record URI.
  """
  @spec add_refs(t(), did(), record_uri(), [Cid.t() | cid_string()]) :: :ok
  def add_refs(server \\ __MODULE__, did, record_uri, blob_cids) do
    cid_strings = Enum.map(blob_cids, &cid_to_string/1)
    GenServer.call(server, {:add_refs, did, record_uri, cid_strings})
  end

  @doc """
  Remove all blob references for a record.

  Called when a record is deleted.
  """
  @spec remove_refs(t(), did(), record_uri()) :: :ok
  def remove_refs(server \\ __MODULE__, did, record_uri) do
    GenServer.call(server, {:remove_refs, did, record_uri})
  end

  @doc """
  Update blob references for a record.

  Replaces old references with new ones.
  """
  @spec update_refs(t(), did(), record_uri(), [Cid.t() | cid_string()]) :: :ok
  def update_refs(server \\ __MODULE__, did, record_uri, blob_cids) do
    remove_refs(server, did, record_uri)
    add_refs(server, did, record_uri, blob_cids)
  end

  @doc """
  Get all records referencing a blob.
  """
  @spec get_refs(t(), Cid.t() | cid_string()) :: [ref_info()]
  def get_refs(server \\ __MODULE__, blob_cid) do
    cid_string = cid_to_string(blob_cid)
    GenServer.call(server, {:get_refs, cid_string})
  end

  @doc """
  Check if a blob is referenced by any records.
  """
  @spec referenced?(t(), Cid.t() | cid_string()) :: boolean()
  def referenced?(server \\ __MODULE__, blob_cid) do
    get_refs(server, blob_cid) != []
  end

  @doc """
  Get all blob CIDs referenced by a repository.
  """
  @spec get_repo_blobs(t(), did()) :: [cid_string()]
  def get_repo_blobs(server \\ __MODULE__, did) do
    GenServer.call(server, {:get_repo_blobs, did})
  end

  @doc """
  Get all blob CIDs referenced by a record.
  """
  @spec get_record_blobs(t(), did(), record_uri()) :: [cid_string()]
  def get_record_blobs(server \\ __MODULE__, did, record_uri) do
    GenServer.call(server, {:get_record_blobs, did, record_uri})
  end

  @doc """
  Get all unreferenced blob CIDs.
  """
  @spec get_unreferenced(t(), [cid_string()]) :: [cid_string()]
  def get_unreferenced(server \\ __MODULE__, all_cids) do
    GenServer.call(server, {:get_unreferenced, all_cids})
  end

  @doc """
  Get reference count for a blob.
  """
  @spec ref_count(t(), Cid.t() | cid_string()) :: non_neg_integer()
  def ref_count(server \\ __MODULE__, blob_cid) do
    length(get_refs(server, blob_cid))
  end

  @doc """
  Stop the reference tracker.
  """
  @spec stop(t()) :: :ok
  def stop(server \\ __MODULE__) do
    GenServer.stop(server)
  end

  # Server Callbacks

  @impl true
  def init(opts) do
    persist = Keyword.get(opts, :persist, false)
    dets_path = Keyword.get(opts, :dets_path, ~c"priv/blob_refs.dets")

    # ETS table: {cid_string, did, record_uri, created_at}
    refs_table = :ets.new(:blob_refs, [:bag, :protected])

    # Index: {did, record_uri} -> [cid_string]
    record_index = :ets.new(:blob_refs_by_record, [:bag, :protected])

    state = %{
      refs_table: refs_table,
      record_index: record_index,
      persist: persist,
      dets_table: nil
    }

    state =
      if persist do
        case :dets.open_file(:blob_refs_dets, file: dets_path, type: :bag) do
          {:ok, dets_table} ->
            # Load from DETS into ETS
            :dets.traverse(dets_table, fn {cid, did, uri, created_at} ->
              :ets.insert(refs_table, {cid, did, uri, created_at})
              :ets.insert(record_index, {{did, uri}, cid})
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
  def handle_call({:add_refs, did, record_uri, cid_strings}, _from, state) do
    now = System.system_time(:second)

    Enum.each(cid_strings, fn cid ->
      :ets.insert(state.refs_table, {cid, did, record_uri, now})
      :ets.insert(state.record_index, {{did, record_uri}, cid})

      if state.persist && state.dets_table do
        :dets.insert(state.dets_table, {cid, did, record_uri, now})
      end
    end)

    {:reply, :ok, state}
  end

  @impl true
  def handle_call({:remove_refs, did, record_uri}, _from, state) do
    # Get all CIDs for this record
    cids =
      :ets.lookup(state.record_index, {did, record_uri})
      |> Enum.map(fn {{_did, _uri}, cid} -> cid end)

    # Remove from refs table
    Enum.each(cids, fn cid ->
      :ets.match_delete(state.refs_table, {cid, did, record_uri, :_})

      if state.persist && state.dets_table do
        :dets.match_delete(state.dets_table, {cid, did, record_uri, :_})
      end
    end)

    # Remove from index
    :ets.delete(state.record_index, {did, record_uri})

    {:reply, :ok, state}
  end

  @impl true
  def handle_call({:get_refs, cid_string}, _from, state) do
    refs =
      :ets.lookup(state.refs_table, cid_string)
      |> Enum.map(fn {_cid, did, record_uri, created_at} ->
        %{did: did, record_uri: record_uri, created_at: created_at}
      end)

    {:reply, refs, state}
  end

  @impl true
  def handle_call({:get_repo_blobs, did}, _from, state) do
    # Get all unique CIDs for this repo using select
    cids =
      :ets.select(state.refs_table, [
        {{:"$1", did, :_, :_}, [], [:"$1"]}
      ])
      |> Enum.uniq()

    {:reply, cids, state}
  end

  @impl true
  def handle_call({:get_record_blobs, did, record_uri}, _from, state) do
    cids =
      :ets.lookup(state.record_index, {did, record_uri})
      |> Enum.map(fn {{_did, _uri}, cid} -> cid end)

    {:reply, cids, state}
  end

  @impl true
  def handle_call({:get_unreferenced, all_cids}, _from, state) do
    referenced_cids =
      :ets.tab2list(state.refs_table)
      |> Enum.map(fn {cid, _, _, _} -> cid end)
      |> MapSet.new()

    unreferenced = Enum.reject(all_cids, &MapSet.member?(referenced_cids, &1))

    {:reply, unreferenced, state}
  end

  @impl true
  def terminate(_reason, state) do
    if state.persist && state.dets_table do
      :dets.close(state.dets_table)
    end

    :ok
  end

  # Private helpers

  defp cid_to_string(%Cid{} = cid), do: Cid.to_string(cid)
  defp cid_to_string(cid) when is_binary(cid), do: cid
end
