defmodule Pds.Xrpc.Endpoints.Sync do
  @moduledoc """
  XRPC endpoints for com.atproto.sync.* methods.

  Handles:
  - getRepo - Download repository as CAR file
  - getBlob - Download a blob

  Reference: https://atproto.com/lexicons/com-atproto-sync
  """

  alias Pds.Xrpc.{Error, Handler}

  @doc """
  Get a repository as a CAR file.

  Query params:
  - did (required): Repository DID
  - since (optional): Export commits after this rev
  """
  def get_repo(conn) do
    params = Handler.parse_query_params(conn)

    case Handler.require_param(params, "did") do
      {:ok, _did} ->
        # TODO: Implement CAR export
        {status, body} = Error.not_implemented("Repository export not yet implemented")
        Handler.send_json(conn, body, status)

      {:error, message} ->
        Handler.send_error(conn, :invalid_request, message)
    end
  end

  @doc """
  Get a blob by CID.

  Query params:
  - did (required): Repository DID
  - cid (required): Blob CID
  """
  def get_blob(conn) do
    params = Handler.parse_query_params(conn)

    with {:ok, _did} <- Handler.require_param(params, "did"),
         {:ok, cid} <- Handler.require_param(params, "cid") do
      case Pds.Blob.Store.get(cid) do
        {:ok, data, meta} ->
          content_type = Map.get(meta, "mimeType", "application/octet-stream")
          Handler.send_binary(conn, data, content_type)

        {:error, :not_found} ->
          {status, body} = Error.blob_not_found()
          Handler.send_json(conn, body, status)

        {:error, _reason} ->
          {status, body} = Error.internal_server_error("Failed to retrieve blob")
          Handler.send_json(conn, body, status)
      end
    else
      {:error, message} ->
        Handler.send_error(conn, :invalid_request, message)
    end
  end
end
