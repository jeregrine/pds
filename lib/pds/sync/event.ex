defmodule Pds.Sync.Event do
  @moduledoc """
  Event encoding for AT Protocol firehose.

  The firehose sends events as framed messages with:
  - A frame header byte (operation type in high nibble, frame type in low nibble)
  - DAG-CBOR encoded message body

  Event types (operation codes):
  - 1: #commit - Repository commit
  - 2: #identity - Identity update (DID document change)
  - 3: #account - Account status change
  - 4: #handle - Handle change (deprecated, use #identity)

  Frame types:
  - 1: Message frame (contains data)
  - -1: Error frame

  Reference: https://atproto.com/specs/event-stream
  """

  import Bitwise

  alias Pds.Data.{Cbor, Cid}

  # Operation codes (high nibble of frame header)
  @op_commit 1
  @op_identity 2
  @op_account 3
  @op_handle 4

  # Frame types (low nibble of frame header)
  @frame_message 1
  @frame_error -1

  @type event_type :: :commit | :identity | :account | :handle
  @type seq :: non_neg_integer()

  @type commit_event :: %{
          seq: seq(),
          rebase: boolean(),
          tooBig: boolean(),
          repo: String.t(),
          commit: Cid.t(),
          prev: Cid.t() | nil,
          rev: String.t(),
          since: String.t() | nil,
          blocks: binary(),
          ops: [map()],
          blobs: [Cid.t()],
          time: String.t()
        }

  @type identity_event :: %{
          seq: seq(),
          did: String.t(),
          time: String.t(),
          handle: String.t() | nil
        }

  @type account_event :: %{
          seq: seq(),
          did: String.t(),
          time: String.t(),
          active: boolean(),
          status: String.t() | nil
        }

  @type handle_event :: %{
          seq: seq(),
          did: String.t(),
          handle: String.t(),
          time: String.t()
        }

  @doc """
  Create a #commit event.

  ## Parameters

    * `seq` - Sequence number
    * `repo` - Repository DID
    * `commit` - Commit CID
    * `opts` - Additional options:
      * `:prev` - Previous commit CID
      * `:rev` - Revision string (TID)
      * `:since` - Starting revision for incremental diff
      * `:blocks` - CAR file bytes containing blocks
      * `:ops` - List of operations (create, update, delete)
      * `:blobs` - List of blob CIDs referenced in this commit
      * `:rebase` - Whether this is a rebase (default: false)
      * `:tooBig` - Whether commit was too large to include (default: false)

  """
  @spec commit(seq(), String.t(), Cid.t(), keyword()) :: commit_event()
  def commit(seq, repo, commit_cid, opts \\ []) do
    %{
      seq: seq,
      rebase: Keyword.get(opts, :rebase, false),
      tooBig: Keyword.get(opts, :tooBig, false),
      repo: repo,
      commit: commit_cid,
      prev: Keyword.get(opts, :prev),
      rev: Keyword.get(opts, :rev, ""),
      since: Keyword.get(opts, :since),
      blocks: Keyword.get(opts, :blocks, <<>>),
      ops: Keyword.get(opts, :ops, []),
      blobs: Keyword.get(opts, :blobs, []),
      time: Keyword.get(opts, :time, DateTime.utc_now() |> DateTime.to_iso8601())
    }
  end

  @doc """
  Create a commit operation for inclusion in a #commit event.

  ## Parameters

    * `action` - One of "create", "update", or "delete"
    * `path` - Record path (collection/rkey)
    * `cid` - Record CID (nil for delete)

  """
  @spec commit_op(String.t(), String.t(), Cid.t() | nil) :: map()
  def commit_op(action, path, cid \\ nil) do
    op = %{
      action: action,
      path: path
    }

    if cid do
      Map.put(op, :cid, cid)
    else
      op
    end
  end

  @doc """
  Create an #identity event.

  Emitted when a user's DID document changes.
  """
  @spec identity(seq(), String.t(), keyword()) :: identity_event()
  def identity(seq, did, opts \\ []) do
    %{
      seq: seq,
      did: did,
      time: Keyword.get(opts, :time, DateTime.utc_now() |> DateTime.to_iso8601()),
      handle: Keyword.get(opts, :handle)
    }
  end

  @doc """
  Create an #account event.

  Emitted when account status changes (activation, deactivation, suspension).
  """
  @spec account(seq(), String.t(), boolean(), keyword()) :: account_event()
  def account(seq, did, active, opts \\ []) do
    %{
      seq: seq,
      did: did,
      time: Keyword.get(opts, :time, DateTime.utc_now() |> DateTime.to_iso8601()),
      active: active,
      status: Keyword.get(opts, :status)
    }
  end

  @doc """
  Create a #handle event (deprecated, prefer #identity).

  Emitted when a user's handle changes.
  """
  @spec handle(seq(), String.t(), String.t(), keyword()) :: handle_event()
  def handle(seq, did, handle, opts \\ []) do
    %{
      seq: seq,
      did: did,
      handle: handle,
      time: Keyword.get(opts, :time, DateTime.utc_now() |> DateTime.to_iso8601())
    }
  end

  @doc """
  Encode an event to a framed binary for transmission.

  Returns `{:ok, binary}` or `{:error, reason}`.
  """
  @spec encode(event_type(), map()) :: {:ok, binary()} | {:error, term()}
  def encode(type, event) do
    op_code = op_code_for_type(type)
    header = encode_header(op_code, @frame_message)

    # Build the message with $type field
    message =
      event
      |> Map.put(:"$type", type_string(type))
      |> encode_message()

    case Cbor.encode(message) do
      {:ok, body} ->
        {:ok, header <> body}

      error ->
        error
    end
  end

  @doc """
  Encode an error frame.
  """
  @spec encode_error(String.t(), String.t()) :: {:ok, binary()} | {:error, term()}
  def encode_error(error_type, message) do
    header = encode_header(0, @frame_error)

    body = %{
      "error" => error_type,
      "message" => message
    }

    case Cbor.encode(body) do
      {:ok, cbor} ->
        {:ok, header <> cbor}

      error ->
        error
    end
  end

  @doc """
  Decode a framed event binary.

  Returns `{:ok, type, event}` or `{:error, reason}`.
  """
  @spec decode(binary()) :: {:ok, event_type() | :error, map()} | {:error, term()}
  def decode(<<header::8, rest::binary>>) do
    {op_code, frame_type} = decode_header(header)

    case Cbor.decode(rest) do
      {:ok, body} ->
        type = type_for_op_code(op_code, frame_type)
        {:ok, type, body}

      error ->
        error
    end
  end

  def decode(_), do: {:error, :invalid_frame}

  @doc """
  Get the operation code for an event type.
  """
  @spec op_code_for_type(event_type()) :: non_neg_integer()
  def op_code_for_type(:commit), do: @op_commit
  def op_code_for_type(:identity), do: @op_identity
  def op_code_for_type(:account), do: @op_account
  def op_code_for_type(:handle), do: @op_handle

  @doc """
  Get the type string for an event type.
  """
  @spec type_string(event_type()) :: String.t()
  def type_string(:commit), do: "com.atproto.sync.subscribeRepos#commit"
  def type_string(:identity), do: "com.atproto.sync.subscribeRepos#identity"
  def type_string(:account), do: "com.atproto.sync.subscribeRepos#account"
  def type_string(:handle), do: "com.atproto.sync.subscribeRepos#handle"

  # Private helpers

  defp encode_header(op_code, frame_type) when frame_type >= 0 do
    # High nibble: op_code, Low nibble: frame_type
    <<(op_code <<< 4) ||| (frame_type &&& 0x0F)>>
  end

  defp encode_header(op_code, frame_type) when frame_type < 0 do
    # Negative frame types use two's complement in low nibble
    <<(op_code <<< 4) ||| ((16 + frame_type) &&& 0x0F)>>
  end

  defp decode_header(byte) do
    op_code = byte >>> 4
    frame_type_raw = byte &&& 0x0F

    # Convert from two's complement if needed
    frame_type =
      if frame_type_raw > 7 do
        frame_type_raw - 16
      else
        frame_type_raw
      end

    {op_code, frame_type}
  end

  defp type_for_op_code(_op_code, @frame_error), do: :error
  defp type_for_op_code(@op_commit, _), do: :commit
  defp type_for_op_code(@op_identity, _), do: :identity
  defp type_for_op_code(@op_account, _), do: :account
  defp type_for_op_code(@op_handle, _), do: :handle
  defp type_for_op_code(_, _), do: :unknown

  defp encode_message(event) do
    event
    |> Enum.reduce(%{}, fn
      {_key, nil}, acc ->
        acc

      {key, %Pds.Data.Cid{} = cid}, acc ->
        # CIDs need special encoding
        Map.put(acc, to_string(key), cid)

      {key, value}, acc when is_list(value) ->
        # Handle lists of CIDs
        encoded =
          Enum.map(value, fn
            %Pds.Data.Cid{} = cid -> cid
            other -> other
          end)

        Map.put(acc, to_string(key), encoded)

      {key, value}, acc ->
        Map.put(acc, to_string(key), value)
    end)
  end
end
