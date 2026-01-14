defmodule Pds.Repo.Commit do
  @moduledoc """
  Commit structure for AT Protocol repositories.

  A commit is a signed snapshot of the repository state at a point in time.
  It references the MST root and includes metadata about the repository owner.

  ## Commit Structure (v3)

  - `did` - The DID of the repository owner
  - `version` - Format version (currently 3)
  - `data` - CID of the MST root node
  - `rev` - Revision identifier (TID)
  - `prev` - Optional CID of previous commit
  - `sig` - Signature over the unsigned commit bytes

  Reference: https://atproto.com/specs/repository#commit-objects
  """

  alias Pds.Data.{Cbor, Cid, Tid}
  alias Pds.Crypto.{Key, Signer}

  @current_version 3

  defstruct [:did, :version, :data, :rev, :prev, :sig]

  @type t :: %__MODULE__{
          did: binary(),
          version: pos_integer(),
          data: Cid.t(),
          rev: binary(),
          prev: Cid.t() | nil,
          sig: binary() | nil
        }

  @doc """
  Create a new unsigned commit.

  ## Parameters

    * `did` - The DID of the repository owner
    * `data_cid` - CID of the MST root
    * `opts` - Options:
      * `:prev` - CID of previous commit (optional)
      * `:rev` - Revision TID (auto-generated if not provided)

  """
  @spec new(binary(), Cid.t(), keyword()) :: t()
  def new(did, data_cid, opts \\ []) do
    prev = Keyword.get(opts, :prev)
    rev = Keyword.get(opts, :rev, Tid.new())

    %__MODULE__{
      did: did,
      version: @current_version,
      data: data_cid,
      rev: rev,
      prev: prev,
      sig: nil
    }
  end

  @doc """
  Sign a commit with the given key.

  Returns `{:ok, signed_commit}` or `{:error, reason}`.
  """
  @spec sign(t(), Key.t()) :: {:ok, t()} | {:error, term()}
  def sign(%__MODULE__{} = commit, %Key{} = key) do
    # Get unsigned bytes
    {:ok, unsigned_bytes} = to_unsigned_cbor(commit)

    # Sign the bytes
    case Signer.sign_data(key, unsigned_bytes) do
      {:ok, signature} ->
        {:ok, %{commit | sig: signature}}

      {:error, _} = error ->
        error
    end
  end

  @doc """
  Sign a commit, raising on error.
  """
  @spec sign!(t(), Key.t()) :: t()
  def sign!(%__MODULE__{} = commit, %Key{} = key) do
    case sign(commit, key) do
      {:ok, signed} -> signed
      {:error, reason} -> raise "Failed to sign commit: #{inspect(reason)}"
    end
  end

  @doc """
  Verify a commit's signature against a public key.

  Returns `true` if valid, `false` otherwise.
  """
  @spec verify(t(), Key.t()) :: boolean()
  def verify(%__MODULE__{sig: nil}, _key), do: false

  def verify(%__MODULE__{sig: sig} = commit, %Key{} = key) do
    case to_unsigned_cbor(commit) do
      {:ok, unsigned_bytes} ->
        Signer.verify_data(key, unsigned_bytes, sig)

      {:error, _} ->
        false
    end
  end

  @doc """
  Encode a commit to DAG-CBOR bytes.

  The commit must be signed before encoding.
  Returns `{:ok, bytes}` or `{:error, reason}`.
  """
  @spec to_cbor(t()) :: {:ok, binary()} | {:error, term()}
  def to_cbor(%__MODULE__{sig: nil}) do
    {:error, :unsigned_commit}
  end

  def to_cbor(%__MODULE__{} = commit) do
    data = %{
      "did" => commit.did,
      "version" => commit.version,
      "data" => commit.data,
      "rev" => commit.rev,
      "sig" => commit.sig
    }

    data =
      if commit.prev do
        Map.put(data, "prev", commit.prev)
      else
        data
      end

    Cbor.encode(data)
  end

  @doc """
  Decode a commit from DAG-CBOR bytes.
  """
  @spec from_cbor(binary()) :: {:ok, t()} | {:error, term()}
  def from_cbor(bytes) when is_binary(bytes) do
    case Cbor.decode(bytes) do
      {:ok, data} when is_map(data) ->
        parse_commit(data)

      {:ok, _} ->
        {:error, :invalid_commit_structure}

      {:error, _} = error ->
        error
    end
  end

  @doc """
  Get the CID of a signed commit.
  """
  @spec cid(t()) :: {:ok, Cid.t()} | {:error, term()}
  def cid(%__MODULE__{sig: nil}), do: {:error, :unsigned_commit}

  def cid(%__MODULE__{} = commit) do
    case to_cbor(commit) do
      {:ok, bytes} -> {:ok, Cid.from_dag_cbor(bytes)}
      error -> error
    end
  end

  @doc """
  Get the CID of a signed commit, raising on error.
  """
  @spec cid!(t()) :: Cid.t()
  def cid!(%__MODULE__{} = commit) do
    case cid(commit) do
      {:ok, c} -> c
      {:error, reason} -> raise "Failed to get commit CID: #{inspect(reason)}"
    end
  end

  @doc """
  Check if a commit is signed.
  """
  @spec signed?(t()) :: boolean()
  def signed?(%__MODULE__{sig: nil}), do: false
  def signed?(%__MODULE__{}), do: true

  # Private functions

  defp to_unsigned_cbor(%__MODULE__{} = commit) do
    # Build map without signature for signing/verification
    data = %{
      "did" => commit.did,
      "version" => commit.version,
      "data" => commit.data,
      "rev" => commit.rev
    }

    data =
      if commit.prev do
        Map.put(data, "prev", commit.prev)
      else
        data
      end

    Cbor.encode(data)
  end

  defp parse_commit(data) do
    with {:ok, did} <- fetch_string(data, "did"),
         {:ok, version} <- fetch_integer(data, "version"),
         {:ok, data_cid} <- fetch_cid(data, "data"),
         {:ok, rev} <- fetch_string(data, "rev"),
         {:ok, sig} <- fetch_binary(data, "sig") do
      prev = Map.get(data, "prev")

      {:ok,
       %__MODULE__{
         did: did,
         version: version,
         data: data_cid,
         rev: rev,
         prev: prev,
         sig: sig
       }}
    end
  end

  defp fetch_string(data, key) do
    case Map.get(data, key) do
      nil -> {:error, {:missing_field, key}}
      value when is_binary(value) -> {:ok, value}
      _ -> {:error, {:invalid_field_type, key, :string}}
    end
  end

  defp fetch_integer(data, key) do
    case Map.get(data, key) do
      nil -> {:error, {:missing_field, key}}
      value when is_integer(value) -> {:ok, value}
      _ -> {:error, {:invalid_field_type, key, :integer}}
    end
  end

  defp fetch_cid(data, key) do
    case Map.get(data, key) do
      nil -> {:error, {:missing_field, key}}
      %Cid{} = cid -> {:ok, cid}
      _ -> {:error, {:invalid_field_type, key, :cid}}
    end
  end

  defp fetch_binary(data, key) do
    case Map.get(data, key) do
      nil -> {:error, {:missing_field, key}}
      value when is_binary(value) -> {:ok, value}
      _ -> {:error, {:invalid_field_type, key, :binary}}
    end
  end
end
