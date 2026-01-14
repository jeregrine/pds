defmodule Pds.Xrpc.Endpoints.Repo do
  @moduledoc """
  XRPC endpoints for com.atproto.repo.* methods.

  Handles:
  - describeRepo - Repository information
  - getRecord - Get a single record
  - listRecords - List records in a collection
  - createRecord - Create a new record
  - putRecord - Create or update a record
  - deleteRecord - Delete a record
  - uploadBlob - Upload a blob

  Reference: https://atproto.com/lexicons/com-atproto-repo
  """

  alias Pds.Auth.Plug, as: AuthPlug
  alias Pds.Xrpc.{Error, Handler}

  @doc """
  Describe a repository.

  Query params:
  - repo (required): DID or handle

  Response:
  ```json
  {
    "handle": "alice.example.com",
    "did": "did:plc:...",
    "collections": ["app.bsky.feed.post"],
    "handleIsCorrect": true
  }
  ```
  """
  def describe_repo(conn) do
    params = Handler.parse_query_params(conn)

    case Handler.require_param(params, "repo") do
      {:ok, repo} ->
        # TODO: Implement actual repo lookup
        response = %{
          handle: repo,
          did: "did:plc:example",
          didDoc: %{},
          collections: [],
          handleIsCorrect: true
        }

        Handler.send_json(conn, response)

      {:error, message} ->
        Handler.send_error(conn, :invalid_request, message)
    end
  end

  @doc """
  Get a single record.

  Query params:
  - repo (required): DID or handle
  - collection (required): NSID
  - rkey (required): Record key
  - cid (optional): CID to verify
  """
  def get_record(conn) do
    params = Handler.parse_query_params(conn)

    with {:ok, _repo} <- Handler.require_param(params, "repo"),
         {:ok, _collection} <- Handler.require_param(params, "collection"),
         {:ok, _rkey} <- Handler.require_param(params, "rkey") do
      # TODO: Implement actual record lookup
      {status, body} = Error.record_not_found()
      Handler.send_json(conn, body, status)
    else
      {:error, message} ->
        Handler.send_error(conn, :invalid_request, message)
    end
  end

  @doc """
  List records in a collection.

  Query params:
  - repo (required): DID or handle
  - collection (required): NSID
  - limit (optional): Max records (default 50, max 100)
  - cursor (optional): Pagination cursor
  - reverse (optional): Reverse order
  """
  def list_records(conn) do
    params = Handler.parse_query_params(conn)

    with {:ok, _repo} <- Handler.require_param(params, "repo"),
         {:ok, _collection} <- Handler.require_param(params, "collection"),
         {:ok, _limit} <- Handler.parse_int_param(params, "limit", 50) do
      # TODO: Implement actual record listing
      response = %{
        records: []
      }

      Handler.send_json(conn, response)
    else
      {:error, message} ->
        Handler.send_error(conn, :invalid_request, message)
    end
  end

  @doc """
  Create a new record.

  Requires authentication.

  Request body:
  ```json
  {
    "repo": "did:plc:...",
    "collection": "app.bsky.feed.post",
    "rkey": "optional-key",
    "record": { ... },
    "validate": true
  }
  ```
  """
  def create_record(conn) do
    conn = AuthPlug.call(conn, required: true)

    if conn.halted do
      conn
    else
      with :ok <- Handler.validate_json_content_type(conn),
           {:ok, body} <- Handler.parse_json_body(conn),
           {:ok, _repo} <- Handler.require_param(body, "repo"),
           {:ok, _collection} <- Handler.require_param(body, "collection"),
           {:ok, _record} <- Handler.require_param(body, "record") do
        # TODO: Verify repo matches authenticated user
        # TODO: Implement actual record creation
        {status, body} = Error.not_implemented("Record creation not yet implemented")
        Handler.send_json(conn, body, status)
      else
        {:error, message} when is_binary(message) ->
          Handler.send_error(conn, :invalid_request, message)

        {:error, _reason} ->
          Handler.send_error(conn, :invalid_request, "Invalid request body")
      end
    end
  end

  @doc """
  Create or update a record.

  Requires authentication.
  """
  def put_record(conn) do
    conn = AuthPlug.call(conn, required: true)

    if conn.halted do
      conn
    else
      with :ok <- Handler.validate_json_content_type(conn),
           {:ok, body} <- Handler.parse_json_body(conn),
           {:ok, _repo} <- Handler.require_param(body, "repo"),
           {:ok, _collection} <- Handler.require_param(body, "collection"),
           {:ok, _rkey} <- Handler.require_param(body, "rkey"),
           {:ok, _record} <- Handler.require_param(body, "record") do
        # TODO: Implement actual record update
        {status, body} = Error.not_implemented("Record update not yet implemented")
        Handler.send_json(conn, body, status)
      else
        {:error, message} when is_binary(message) ->
          Handler.send_error(conn, :invalid_request, message)

        {:error, _reason} ->
          Handler.send_error(conn, :invalid_request, "Invalid request body")
      end
    end
  end

  @doc """
  Delete a record.

  Requires authentication.
  """
  def delete_record(conn) do
    conn = AuthPlug.call(conn, required: true)

    if conn.halted do
      conn
    else
      with :ok <- Handler.validate_json_content_type(conn),
           {:ok, body} <- Handler.parse_json_body(conn),
           {:ok, _repo} <- Handler.require_param(body, "repo"),
           {:ok, _collection} <- Handler.require_param(body, "collection"),
           {:ok, _rkey} <- Handler.require_param(body, "rkey") do
        # TODO: Implement actual record deletion
        {status, body} = Error.not_implemented("Record deletion not yet implemented")
        Handler.send_json(conn, body, status)
      else
        {:error, message} when is_binary(message) ->
          Handler.send_error(conn, :invalid_request, message)

        {:error, _reason} ->
          Handler.send_error(conn, :invalid_request, "Invalid request body")
      end
    end
  end

  @doc """
  Upload a blob.

  Requires authentication.
  Content-Type should be the blob's MIME type.
  """
  def upload_blob(conn) do
    conn = AuthPlug.call(conn, required: true)

    if conn.halted do
      conn
    else
      do_upload_blob(conn)
    end
  end

  defp do_upload_blob(conn) do
    # Get content type from header
    content_type =
      case Plug.Conn.get_req_header(conn, "content-type") do
        [ct | _] -> ct
        [] -> "application/octet-stream"
      end

    # Read the body
    case Plug.Conn.read_body(conn) do
      {:ok, data, _conn} when byte_size(data) > 0 ->
        case Pds.Blob.Store.put(data, mime_type: content_type) do
          {:ok, _cid, blob_ref} ->
            response = %{blob: blob_ref}
            Handler.send_json(conn, response)

          {:error, {:too_large, size, max}} ->
            {status, body} =
              Error.payload_too_large("Blob size #{size} exceeds maximum #{max}")

            Handler.send_json(conn, body, status)

          {:error, reason} ->
            Handler.send_error(conn, :invalid_request, "Failed to store blob: #{inspect(reason)}")
        end

      {:ok, "", _conn} ->
        Handler.send_error(conn, :invalid_request, "Empty blob")

      {:more, _partial, _conn} ->
        {status, body} = Error.payload_too_large("Blob exceeds maximum size")
        Handler.send_json(conn, body, status)

      {:error, reason} ->
        Handler.send_error(conn, :invalid_request, "Failed to read body: #{inspect(reason)}")
    end
  end
end
