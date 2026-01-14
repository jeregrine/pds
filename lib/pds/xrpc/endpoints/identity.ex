defmodule Pds.Xrpc.Endpoints.Identity do
  @moduledoc """
  XRPC endpoints for com.atproto.identity.* methods.

  Handles:
  - resolveHandle - Resolve a handle to a DID

  Reference: https://atproto.com/lexicons/com-atproto-identity
  """

  alias Pds.Identity.Handle
  alias Pds.Xrpc.{Error, Handler}
  alias Pds.Config

  @doc """
  Resolve a handle to a DID.

  Query params:
  - handle (required): Handle to resolve

  Response:
  ```json
  {
    "did": "did:plc:..."
  }
  ```
  """
  def resolve_handle(conn) do
    params = Handler.parse_query_params(conn)

    case Handler.require_param(params, "handle") do
      {:ok, handle} ->
        resolve(conn, handle)

      {:error, message} ->
        Handler.send_error(conn, :invalid_request, message)
    end
  end

  defp resolve(conn, handle) do
    # First check if this is our local user
    config_handle = Config.user_handle()
    config_did = Config.user_did()

    cond do
      handle == config_handle && config_did != nil ->
        Handler.send_json(conn, %{did: config_did})

      Handle.valid?(handle) ->
        # Try to resolve externally
        case resolve_external(handle) do
          {:ok, did} ->
            Handler.send_json(conn, %{did: did})

          {:error, :not_found} ->
            {status, body} = Error.not_found("Handle not found")
            Handler.send_json(conn, body, status)

          {:error, _reason} ->
            {status, body} = Error.upstream_failure("Failed to resolve handle")
            Handler.send_json(conn, body, status)
        end

      true ->
        Handler.send_error(conn, :invalid_request, "Invalid handle format")
    end
  end

  defp resolve_external(handle) do
    # Try DNS TXT record first
    case resolve_via_dns(handle) do
      {:ok, did} ->
        {:ok, did}

      {:error, _} ->
        # Fall back to .well-known
        resolve_via_well_known(handle)
    end
  end

  defp resolve_via_dns(handle) do
    record_name = Handle.dns_txt_record(handle)

    case :inet_res.lookup(~c"#{record_name}", :in, :txt) do
      [] ->
        {:error, :not_found}

      results ->
        # Look for did=... entry
        results
        |> Enum.flat_map(& &1)
        |> Enum.find_value({:error, :not_found}, fn record ->
          case record do
            ~c"did=" ++ did_chars ->
              {:ok, List.to_string(did_chars)}

            _ ->
              nil
          end
        end)
    end
  rescue
    _ -> {:error, :dns_error}
  end

  defp resolve_via_well_known(handle) do
    url = Handle.well_known_url(handle)

    case Req.get(url, receive_timeout: 5000) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        did = String.trim(body)

        if String.starts_with?(did, "did:") do
          {:ok, did}
        else
          {:error, :invalid_response}
        end

      {:ok, %{status: 404}} ->
        {:error, :not_found}

      {:ok, _} ->
        {:error, :invalid_response}

      {:error, reason} ->
        {:error, reason}
    end
  rescue
    _ -> {:error, :http_error}
  end
end
