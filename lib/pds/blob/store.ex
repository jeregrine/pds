defmodule Pds.Blob.Store do
  @moduledoc """
  Filesystem-based blob storage for AT Protocol.

  Blobs are stored content-addressed by their CID in a hierarchical
  directory structure for efficient access.

  ## Storage Structure

      <blob_dir>/
        <first-2-chars>/
          <next-2-chars>/
            <cid>

  For example, a blob with CID `bafkreihdwdcefgh4dqkjv67uzcmw7oj...`
  would be stored at: `blobs/ba/fk/bafkreihdwdcefgh4dqkjv67uzcmw7oj...`

  ## Metadata

  Blob metadata (MIME type, size) is stored alongside the blob
  in a `.meta` file as JSON.

  Reference: https://atproto.com/specs/repository#blob-references
  """

  alias Pds.Data.Cid
  alias Pds.Config

  @type blob_ref :: %{
          ref: %{
            :"$link" => String.t()
          },
          mimeType: String.t(),
          size: non_neg_integer()
        }

  @type store_result :: {:ok, Cid.t(), blob_ref()} | {:error, term()}

  # Default max blob size: 1MB
  @default_max_size 1_000_000

  @doc """
  Store a blob and return its CID and blob reference.

  ## Options

    * `:mime_type` - MIME type of the blob (required)
    * `:max_size` - Maximum allowed size in bytes (default: 1MB)
    * `:blob_dir` - Override blob storage directory

  ## Returns

  Returns `{:ok, cid, blob_ref}` where `blob_ref` is the AT Protocol
  blob reference structure suitable for embedding in records.
  """
  @spec put(binary(), keyword()) :: store_result()
  def put(data, opts) when is_binary(data) do
    mime_type = Keyword.fetch!(opts, :mime_type)
    max_size = Keyword.get(opts, :max_size, @default_max_size)
    blob_dir = Keyword.get(opts, :blob_dir, Config.blob_dir())

    size = byte_size(data)

    cond do
      size > max_size ->
        {:error, {:too_large, size, max_size}}

      size == 0 ->
        {:error, :empty_blob}

      true ->
        do_put(data, mime_type, blob_dir)
    end
  end

  @doc """
  Get a blob by its CID.

  Returns `{:ok, data, metadata}` or `{:error, :not_found}`.
  """
  @spec get(Cid.t() | String.t(), keyword()) :: {:ok, binary(), map()} | {:error, term()}
  def get(cid, opts \\ [])

  def get(%Cid{} = cid, opts) do
    get(Cid.to_string(cid), opts)
  end

  def get(cid_string, opts) when is_binary(cid_string) do
    blob_dir = Keyword.get(opts, :blob_dir, Config.blob_dir())
    blob_path = blob_path(blob_dir, cid_string)
    meta_path = meta_path(blob_path)

    with {:ok, data} <- File.read(blob_path),
         {:ok, meta_json} <- File.read(meta_path),
         {:ok, meta} <- JSON.decode(meta_json) do
      {:ok, data, meta}
    else
      {:error, :enoent} -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Check if a blob exists.
  """
  @spec exists?(Cid.t() | String.t(), keyword()) :: boolean()
  def exists?(cid, opts \\ [])

  def exists?(%Cid{} = cid, opts) do
    exists?(Cid.to_string(cid), opts)
  end

  def exists?(cid_string, opts) when is_binary(cid_string) do
    blob_dir = Keyword.get(opts, :blob_dir, Config.blob_dir())
    blob_path = blob_path(blob_dir, cid_string)
    File.exists?(blob_path)
  end

  @doc """
  Delete a blob by its CID.

  Returns `:ok` even if the blob doesn't exist.
  """
  @spec delete(Cid.t() | String.t(), keyword()) :: :ok | {:error, term()}
  def delete(cid, opts \\ [])

  def delete(%Cid{} = cid, opts) do
    delete(Cid.to_string(cid), opts)
  end

  def delete(cid_string, opts) when is_binary(cid_string) do
    blob_dir = Keyword.get(opts, :blob_dir, Config.blob_dir())
    blob_path = blob_path(blob_dir, cid_string)
    meta_path = meta_path(blob_path)

    File.rm(blob_path)
    File.rm(meta_path)
    :ok
  end

  @doc """
  Get metadata for a blob without reading the data.
  """
  @spec get_meta(Cid.t() | String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def get_meta(cid, opts \\ [])

  def get_meta(%Cid{} = cid, opts) do
    get_meta(Cid.to_string(cid), opts)
  end

  def get_meta(cid_string, opts) when is_binary(cid_string) do
    blob_dir = Keyword.get(opts, :blob_dir, Config.blob_dir())
    blob_path = blob_path(blob_dir, cid_string)
    meta_path = meta_path(blob_path)

    case File.read(meta_path) do
      {:ok, json} -> JSON.decode(json)
      {:error, :enoent} -> {:error, :not_found}
      error -> error
    end
  end

  @doc """
  Create a blob reference structure for embedding in records.
  """
  @spec blob_ref(Cid.t() | String.t(), String.t(), non_neg_integer()) :: map()
  def blob_ref(cid, mime_type, size)

  def blob_ref(%Cid{} = cid, mime_type, size) do
    blob_ref(Cid.to_string(cid), mime_type, size)
  end

  def blob_ref(cid_string, mime_type, size) when is_binary(cid_string) do
    %{
      "$type" => "blob",
      "ref" => %{
        "$link" => cid_string
      },
      "mimeType" => mime_type,
      "size" => size
    }
  end

  @doc """
  List all blobs in the store.

  Returns a list of CID strings.
  """
  @spec list(keyword()) :: {:ok, [String.t()]} | {:error, term()}
  def list(opts \\ []) do
    blob_dir = Keyword.get(opts, :blob_dir, Config.blob_dir())

    if File.exists?(blob_dir) do
      blobs =
        blob_dir
        |> File.ls!()
        |> Enum.flat_map(fn prefix1 ->
          dir1 = Path.join(blob_dir, prefix1)

          if File.dir?(dir1) do
            dir1
            |> File.ls!()
            |> Enum.flat_map(fn prefix2 ->
              dir2 = Path.join(dir1, prefix2)

              if File.dir?(dir2) do
                dir2
                |> File.ls!()
                |> Enum.filter(&(not String.ends_with?(&1, ".meta")))
              else
                []
              end
            end)
          else
            []
          end
        end)

      {:ok, blobs}
    else
      {:ok, []}
    end
  end

  @doc """
  Get the total size of all blobs.
  """
  @spec total_size(keyword()) :: {:ok, non_neg_integer()} | {:error, term()}
  def total_size(opts \\ []) do
    case list(opts) do
      {:ok, cids} ->
        blob_dir = Keyword.get(opts, :blob_dir, Config.blob_dir())

        total =
          Enum.reduce(cids, 0, fn cid, acc ->
            blob_path = blob_path(blob_dir, cid)

            case File.stat(blob_path) do
              {:ok, %{size: size}} -> acc + size
              _ -> acc
            end
          end)

        {:ok, total}

      error ->
        error
    end
  end

  # Private helpers

  defp do_put(data, mime_type, blob_dir) do
    # Create CID from raw blob data
    cid = Cid.from_raw(data)
    cid_string = Cid.to_string(cid)

    blob_path = blob_path(blob_dir, cid_string)
    meta_path = meta_path(blob_path)

    # Ensure directory exists
    blob_path |> Path.dirname() |> File.mkdir_p!()

    size = byte_size(data)

    # Write blob and metadata
    meta = %{"mimeType" => mime_type, "size" => size, "cid" => cid_string}
    meta_json = JSON.encode!(meta)

    with :ok <- File.write(blob_path, data),
         :ok <- File.write(meta_path, meta_json) do
      ref = blob_ref(cid_string, mime_type, size)
      {:ok, cid, ref}
    else
      {:error, reason} ->
        # Clean up on failure
        File.rm(blob_path)
        File.rm(meta_path)
        {:error, reason}
    end
  end

  defp blob_path(blob_dir, cid_string) do
    # Use first 4 characters for 2-level directory structure
    prefix1 = String.slice(cid_string, 0, 2)
    prefix2 = String.slice(cid_string, 2, 2)
    Path.join([blob_dir, prefix1, prefix2, cid_string])
  end

  defp meta_path(blob_path) do
    blob_path <> ".meta"
  end
end
