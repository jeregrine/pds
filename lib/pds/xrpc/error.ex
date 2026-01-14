defmodule Pds.Xrpc.Error do
  @moduledoc """
  Standard XRPC error responses for AT Protocol.

  XRPC errors are returned as JSON with the structure:
  ```json
  {
    "error": "ErrorName",
    "message": "Human-readable description"
  }
  ```

  Reference: https://atproto.com/specs/xrpc#error-responses
  """

  @type error_name :: String.t()
  @type error_message :: String.t()

  @type t :: %{
          error: error_name(),
          message: error_message()
        }

  # Standard HTTP status codes for XRPC errors
  @status_codes %{
    # 400 Bad Request
    invalid_request: 400,
    invalid_token: 400,
    expired_token: 400,
    invalid_swap: 400,

    # 401 Unauthorized
    authentication_required: 401,
    auth_required: 401,

    # 403 Forbidden
    forbidden: 403,

    # 404 Not Found
    not_found: 404,
    repo_not_found: 404,
    record_not_found: 404,
    blob_not_found: 404,

    # 405 Method Not Allowed
    method_not_allowed: 405,

    # 409 Conflict
    duplicate_record: 409,

    # 413 Payload Too Large
    payload_too_large: 413,

    # 429 Too Many Requests
    rate_limit_exceeded: 429,

    # 500 Internal Server Error
    internal_server_error: 500,

    # 501 Not Implemented
    not_implemented: 501,

    # 502 Bad Gateway
    upstream_failure: 502,

    # 503 Service Unavailable
    service_unavailable: 503
  }

  @doc """
  Create an error response structure.

  ## Examples

      iex> Pds.Xrpc.Error.new(:invalid_request, "Missing required field: repo")
      %{error: "InvalidRequest", message: "Missing required field: repo"}

  """
  @spec new(atom() | String.t(), String.t()) :: t()
  def new(error_name, message) when is_atom(error_name) do
    %{
      error: atom_to_error_name(error_name),
      message: message
    }
  end

  def new(error_name, message) when is_binary(error_name) do
    %{
      error: error_name,
      message: message
    }
  end

  @doc """
  Get the HTTP status code for an error type.

  ## Examples

      iex> Pds.Xrpc.Error.status_code(:invalid_request)
      400

      iex> Pds.Xrpc.Error.status_code(:not_found)
      404

  """
  @spec status_code(atom()) :: pos_integer()
  def status_code(error_name) when is_atom(error_name) do
    Map.get(@status_codes, error_name, 500)
  end

  @doc """
  Create a complete error response with status code.

  Returns `{status_code, error_body}`.
  """
  @spec response(atom() | String.t(), String.t()) :: {pos_integer(), t()}
  def response(error_name, message) when is_atom(error_name) do
    {status_code(error_name), new(error_name, message)}
  end

  def response(error_name, message) when is_binary(error_name) do
    {500, new(error_name, message)}
  end

  # Common error constructors

  @doc "Invalid request parameters"
  @spec invalid_request(String.t()) :: {pos_integer(), t()}
  def invalid_request(message \\ "Invalid request") do
    response(:invalid_request, message)
  end

  @doc "Authentication required"
  @spec auth_required(String.t()) :: {pos_integer(), t()}
  def auth_required(message \\ "Authentication required") do
    response(:auth_required, message)
  end

  @doc "Invalid authentication token"
  @spec invalid_token(String.t()) :: {pos_integer(), t()}
  def invalid_token(message \\ "Invalid token") do
    response(:invalid_token, message)
  end

  @doc "Expired authentication token"
  @spec expired_token(String.t()) :: {pos_integer(), t()}
  def expired_token(message \\ "Token has expired") do
    response(:expired_token, message)
  end

  @doc "Forbidden action"
  @spec forbidden(String.t()) :: {pos_integer(), t()}
  def forbidden(message \\ "Forbidden") do
    response(:forbidden, message)
  end

  @doc "Resource not found"
  @spec not_found(String.t()) :: {pos_integer(), t()}
  def not_found(message \\ "Not found") do
    response(:not_found, message)
  end

  @doc "Repository not found"
  @spec repo_not_found(String.t()) :: {pos_integer(), t()}
  def repo_not_found(message \\ "Repository not found") do
    response(:repo_not_found, message)
  end

  @doc "Record not found"
  @spec record_not_found(String.t()) :: {pos_integer(), t()}
  def record_not_found(message \\ "Record not found") do
    response(:record_not_found, message)
  end

  @doc "Blob not found"
  @spec blob_not_found(String.t()) :: {pos_integer(), t()}
  def blob_not_found(message \\ "Blob not found") do
    response(:blob_not_found, message)
  end

  @doc "Method not allowed"
  @spec method_not_allowed(String.t()) :: {pos_integer(), t()}
  def method_not_allowed(message \\ "Method not allowed") do
    response(:method_not_allowed, message)
  end

  @doc "Duplicate record"
  @spec duplicate_record(String.t()) :: {pos_integer(), t()}
  def duplicate_record(message \\ "Record already exists") do
    response(:duplicate_record, message)
  end

  @doc "Payload too large"
  @spec payload_too_large(String.t()) :: {pos_integer(), t()}
  def payload_too_large(message \\ "Payload too large") do
    response(:payload_too_large, message)
  end

  @doc "Rate limit exceeded"
  @spec rate_limit_exceeded(String.t()) :: {pos_integer(), t()}
  def rate_limit_exceeded(message \\ "Rate limit exceeded") do
    response(:rate_limit_exceeded, message)
  end

  @doc "Internal server error"
  @spec internal_server_error(String.t()) :: {pos_integer(), t()}
  def internal_server_error(message \\ "Internal server error") do
    response(:internal_server_error, message)
  end

  @doc "Not implemented"
  @spec not_implemented(String.t()) :: {pos_integer(), t()}
  def not_implemented(message \\ "Not implemented") do
    response(:not_implemented, message)
  end

  @doc "Upstream service failure"
  @spec upstream_failure(String.t()) :: {pos_integer(), t()}
  def upstream_failure(message \\ "Upstream service failure") do
    response(:upstream_failure, message)
  end

  # Invalid swap error for CAS operations
  @doc "Invalid swap - CAS mismatch"
  @spec invalid_swap(String.t()) :: {pos_integer(), t()}
  def invalid_swap(message \\ "Invalid swap") do
    response(:invalid_swap, message)
  end

  # Private helpers

  defp atom_to_error_name(atom) do
    atom
    |> Atom.to_string()
    |> String.split("_")
    |> Enum.map(&String.capitalize/1)
    |> Enum.join()
  end
end
