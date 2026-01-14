defmodule Pds.Repo.Storage do
  @moduledoc """
  Block storage for AT Protocol repositories using ETS and DETS.

  Provides fast in-memory access via ETS with optional DETS persistence.
  Blocks are stored by their CID and can be retrieved for MST operations.

  ## Usage

      # Start a storage instance
      {:ok, storage} = Storage.start_link(name: :my_repo)

      # Store a block
      :ok = Storage.put_block(storage, cid, bytes)

      # Retrieve a block
      {:ok, bytes} = Storage.get_block(storage, cid)

  """

  use GenServer

  alias Pds.Data.Cid

  @type storage :: GenServer.server()
  @type block :: binary()

  defstruct [:ets_table, :dets_table, :persist]

  # Client API

  @doc """
  Start a storage instance.

  ## Options

    * `:name` - Optional name for the GenServer (atom)
    * `:persist` - Enable DETS persistence (default: false)
    * `:dets_path` - Path for DETS file when persist is true

  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name)

    if name do
      GenServer.start_link(__MODULE__, opts, name: name)
    else
      GenServer.start_link(__MODULE__, opts)
    end
  end

  @doc """
  Stop a storage instance.
  """
  @spec stop(storage()) :: :ok
  def stop(storage) do
    GenServer.stop(storage)
  end

  @doc """
  Store a block by its CID.

  The CID must match the content hash of the block.
  Returns `:ok` on success, `{:error, reason}` on failure.
  """
  @spec put_block(storage(), Cid.t(), block()) :: :ok | {:error, term()}
  def put_block(storage, %Cid{} = cid, block) when is_binary(block) do
    GenServer.call(storage, {:put_block, cid, block})
  end

  @doc """
  Retrieve a block by its CID.

  Returns `{:ok, bytes}` if found, `{:error, :not_found}` otherwise.
  """
  @spec get_block(storage(), Cid.t()) :: {:ok, block()} | {:error, :not_found}
  def get_block(storage, %Cid{} = cid) do
    GenServer.call(storage, {:get_block, cid})
  end

  @doc """
  Check if a block exists.
  """
  @spec has_block?(storage(), Cid.t()) :: boolean()
  def has_block?(storage, %Cid{} = cid) do
    GenServer.call(storage, {:has_block, cid})
  end

  @doc """
  Delete a block by its CID.
  """
  @spec delete_block(storage(), Cid.t()) :: :ok
  def delete_block(storage, %Cid{} = cid) do
    GenServer.call(storage, {:delete_block, cid})
  end

  @doc """
  Get all blocks as a map of CID -> bytes.

  Useful for MST operations that need the full block store.
  """
  @spec get_all_blocks(storage()) :: %{Cid.t() => block()}
  def get_all_blocks(storage) do
    GenServer.call(storage, :get_all_blocks)
  end

  @doc """
  Import blocks from a map of CID -> bytes.

  Useful for loading blocks from CAR files or other sources.
  """
  @spec import_blocks(storage(), %{Cid.t() => block()}) :: :ok
  def import_blocks(storage, blocks) when is_map(blocks) do
    GenServer.call(storage, {:import_blocks, blocks})
  end

  @doc """
  Get the count of stored blocks.
  """
  @spec block_count(storage()) :: non_neg_integer()
  def block_count(storage) do
    GenServer.call(storage, :block_count)
  end

  @doc """
  Sync DETS to disk (if persistence is enabled).
  """
  @spec sync(storage()) :: :ok
  def sync(storage) do
    GenServer.call(storage, :sync)
  end

  @doc """
  Clear all blocks from storage.
  """
  @spec clear(storage()) :: :ok
  def clear(storage) do
    GenServer.call(storage, :clear)
  end

  # Server callbacks

  @impl true
  def init(opts) do
    persist = Keyword.get(opts, :persist, false)
    name = Keyword.get(opts, :name, :pds_blocks)

    # Create ETS table
    ets_table = :ets.new(:"#{name}_ets", [:set, :private])

    state = %__MODULE__{
      ets_table: ets_table,
      dets_table: nil,
      persist: persist
    }

    state =
      if persist do
        dets_path =
          Keyword.get(opts, :dets_path, ~c"priv/storage/#{name}.dets")
          |> to_charlist_if_needed()

        # Ensure directory exists
        dets_path
        |> Path.dirname()
        |> File.mkdir_p!()

        {:ok, dets_table} = :dets.open_file(:"#{name}_dets", file: dets_path, type: :set)

        # Load existing data from DETS into ETS
        :dets.traverse(dets_table, fn {key, value} ->
          :ets.insert(ets_table, {key, value})
          :continue
        end)

        %{state | dets_table: dets_table}
      else
        state
      end

    {:ok, state}
  end

  @impl true
  def handle_call({:put_block, cid, block}, _from, state) do
    key = cid_to_key(cid)

    # Store in ETS
    :ets.insert(state.ets_table, {key, block})

    # Persist to DETS if enabled
    if state.persist and state.dets_table do
      :dets.insert(state.dets_table, {key, block})
    end

    {:reply, :ok, state}
  end

  @impl true
  def handle_call({:get_block, cid}, _from, state) do
    key = cid_to_key(cid)

    result =
      case :ets.lookup(state.ets_table, key) do
        [{^key, block}] -> {:ok, block}
        [] -> {:error, :not_found}
      end

    {:reply, result, state}
  end

  @impl true
  def handle_call({:has_block, cid}, _from, state) do
    key = cid_to_key(cid)
    result = :ets.member(state.ets_table, key)
    {:reply, result, state}
  end

  @impl true
  def handle_call({:delete_block, cid}, _from, state) do
    key = cid_to_key(cid)

    :ets.delete(state.ets_table, key)

    if state.persist and state.dets_table do
      :dets.delete(state.dets_table, key)
    end

    {:reply, :ok, state}
  end

  @impl true
  def handle_call(:get_all_blocks, _from, state) do
    blocks =
      :ets.tab2list(state.ets_table)
      |> Enum.map(fn {key, block} ->
        {key_to_cid(key), block}
      end)
      |> Map.new()

    {:reply, blocks, state}
  end

  @impl true
  def handle_call({:import_blocks, blocks}, _from, state) do
    for {cid, block} <- blocks do
      key = cid_to_key(cid)
      :ets.insert(state.ets_table, {key, block})

      if state.persist and state.dets_table do
        :dets.insert(state.dets_table, {key, block})
      end
    end

    {:reply, :ok, state}
  end

  @impl true
  def handle_call(:block_count, _from, state) do
    count = :ets.info(state.ets_table, :size)
    {:reply, count, state}
  end

  @impl true
  def handle_call(:sync, _from, state) do
    if state.dets_table do
      :dets.sync(state.dets_table)
    end

    {:reply, :ok, state}
  end

  @impl true
  def handle_call(:clear, _from, state) do
    :ets.delete_all_objects(state.ets_table)

    if state.dets_table do
      :dets.delete_all_objects(state.dets_table)
    end

    {:reply, :ok, state}
  end

  @impl true
  def terminate(_reason, state) do
    if state.dets_table do
      :dets.close(state.dets_table)
    end

    :ok
  end

  # Helper functions

  defp cid_to_key(%Cid{} = cid) do
    # Use the raw CID bytes as the key for efficiency
    Cid.to_bytes(cid)
  end

  defp key_to_cid(key) when is_binary(key) do
    {:ok, cid} = Cid.from_bytes(key)
    cid
  end

  defp to_charlist_if_needed(path) when is_binary(path), do: String.to_charlist(path)
  defp to_charlist_if_needed(path) when is_list(path), do: path
end
