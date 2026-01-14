defmodule Pds.Xrpc.Handler do
  @moduledoc """
  XRPC request and response handling for AT Protocol.

  Handles:
  - Query (GET) request parameter parsing
  - Procedure (POST) request body parsing
  - JSON response formatting
  - Error response formatting

  Reference: https://atproto.com/specs/xrpc
  """

  import Plug.Conn
  alias Pds.Xrpc.Error

  @json_content_type "application/json"

  @doc """
  Parse query parameters from a GET request.

  Returns a map of parameter name -> value.
  Handles array parameters (multiple values for same key).
  """
  @spec parse_query_params(Plug.Conn.t()) :: map()
  def parse_query_params(conn) do
    conn = fetch_query_params(conn)

    conn.query_params
    |> Enum.reduce(%{}, fn {key, value}, acc ->
      Map.put(acc, key, value)
    end)
  end

  @doc """
  Parse JSON body from a POST request.

  Returns `{:ok, map}` or `{:error, reason}`.
  """
  @spec parse_json_body(Plug.Conn.t()) :: {:ok, map()} | {:error, term()}
  def parse_json_body(conn) do
    case read_body(conn) do
      {:ok, "", _conn} ->
        {:ok, %{}}

      {:ok, body, _conn} ->
        case JSON.decode(body) do
          {:ok, data} when is_map(data) ->
            {:ok, data}

          {:ok, _} ->
            {:error, :invalid_json_structure}

          {:error, _} = error ->
            error
        end

      {:more, _partial, _conn} ->
        {:error, :body_too_large}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Send a successful JSON response.
  """
  @spec send_json(Plug.Conn.t(), term(), pos_integer()) :: Plug.Conn.t()
  def send_json(conn, data, status \\ 200) do
    body = JSON.encode!(data)

    conn
    |> put_resp_content_type(@json_content_type)
    |> send_resp(status, body)
  end

  @doc """
  Send an error response.

  Accepts either a pre-built error tuple `{status, body}` or
  an error atom and message.
  """
  @spec send_error(Plug.Conn.t(), {pos_integer(), map()} | atom(), String.t() | nil) ::
          Plug.Conn.t()
  def send_error(conn, error_or_tuple, message \\ nil)

  def send_error(conn, {status, body}, _message) do
    send_json(conn, body, status)
  end

  def send_error(conn, error_type, message) when is_atom(error_type) do
    {status, body} = Error.response(error_type, message || default_message(error_type))
    send_json(conn, body, status)
  end

  @doc """
  Send a binary response (for blobs, CAR files, etc.).
  """
  @spec send_binary(Plug.Conn.t(), binary(), String.t(), pos_integer()) :: Plug.Conn.t()
  def send_binary(conn, data, content_type, status \\ 200) do
    conn
    |> put_resp_content_type(content_type)
    |> send_resp(status, data)
  end

  @doc """
  Extract the NSID (method name) from the request path.

  XRPC paths have the format: /xrpc/<nsid>

  ## Examples

      iex> Pds.Xrpc.Handler.extract_nsid("/xrpc/com.atproto.repo.getRecord")
      {:ok, "com.atproto.repo.getRecord"}

      iex> Pds.Xrpc.Handler.extract_nsid("/other/path")
      {:error, :invalid_xrpc_path}

  """
  @spec extract_nsid(String.t()) :: {:ok, String.t()} | {:error, :invalid_xrpc_path}
  def extract_nsid("/xrpc/" <> nsid) when nsid != "" do
    # Remove any query string
    nsid = nsid |> String.split("?") |> hd()
    {:ok, nsid}
  end

  def extract_nsid(_), do: {:error, :invalid_xrpc_path}

  @doc """
  Get the request method type (:query for GET, :procedure for POST).
  """
  @spec request_type(Plug.Conn.t()) :: :query | :procedure | :unknown
  def request_type(%{method: "GET"}), do: :query
  def request_type(%{method: "POST"}), do: :procedure
  def request_type(_), do: :unknown

  @doc """
  Get a required parameter from params, returning an error if missing.
  """
  @spec require_param(map(), String.t()) :: {:ok, term()} | {:error, String.t()}
  def require_param(params, key) do
    case Map.get(params, key) do
      nil -> {:error, "Missing required parameter: #{key}"}
      "" -> {:error, "Missing required parameter: #{key}"}
      value -> {:ok, value}
    end
  end

  @doc """
  Get an optional parameter with a default value.
  """
  @spec get_param(map(), String.t(), term()) :: term()
  def get_param(params, key, default \\ nil) do
    case Map.get(params, key) do
      nil -> default
      "" -> default
      value -> value
    end
  end

  @doc """
  Parse an integer parameter.
  """
  @spec parse_int_param(map(), String.t(), integer() | nil) :: {:ok, integer() | nil} | {:error, String.t()}
  def parse_int_param(params, key, default \\ nil) do
    case Map.get(params, key) do
      nil ->
        {:ok, default}

      value when is_integer(value) ->
        {:ok, value}

      value when is_binary(value) ->
        case Integer.parse(value) do
          {int, ""} -> {:ok, int}
          _ -> {:error, "Invalid integer value for: #{key}"}
        end
    end
  end

  @doc """
  Parse a boolean parameter.
  """
  @spec parse_bool_param(map(), String.t(), boolean()) :: {:ok, boolean()} | {:error, String.t()}
  def parse_bool_param(params, key, default \\ false) do
    case Map.get(params, key) do
      nil -> {:ok, default}
      true -> {:ok, true}
      false -> {:ok, false}
      "true" -> {:ok, true}
      "false" -> {:ok, false}
      "1" -> {:ok, true}
      "0" -> {:ok, false}
      _ -> {:error, "Invalid boolean value for: #{key}"}
    end
  end

  @doc """
  Validate that the content type is JSON for procedures.
  """
  @spec validate_json_content_type(Plug.Conn.t()) :: :ok | {:error, String.t()}
  def validate_json_content_type(conn) do
    case get_req_header(conn, "content-type") do
      [] ->
        :ok  # Empty body is ok

      [content_type | _] ->
        if String.starts_with?(content_type, "application/json") do
          :ok
        else
          {:error, "Expected application/json content type"}
        end
    end
  end

  @doc """
  Get the Authorization header bearer token.
  """
  @spec get_bearer_token(Plug.Conn.t()) :: {:ok, String.t()} | {:error, :no_token}
  def get_bearer_token(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token | _] -> {:ok, token}
      _ -> {:error, :no_token}
    end
  end

  # Private helpers

  defp default_message(:invalid_request), do: "Invalid request"
  defp default_message(:auth_required), do: "Authentication required"
  defp default_message(:not_found), do: "Not found"
  defp default_message(:forbidden), do: "Forbidden"
  defp default_message(_), do: "An error occurred"
end
