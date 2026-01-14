defmodule Pds.Xrpc.Endpoints.Server do
  @moduledoc """
  XRPC endpoints for com.atproto.server.* methods.

  Handles:
  - describeServer - Server information
  - createSession - Login
  - refreshSession - Refresh access token
  - deleteSession - Logout
  - getSession - Get current session info

  Reference: https://atproto.com/lexicons/com-atproto-server
  """

  alias Pds.Auth.{Jwt, Session}
  alias Pds.Xrpc.{Error, Handler}
  alias Pds.Config

  @doc """
  Describe the server capabilities and configuration.

  Response:
  ```json
  {
    "did": "did:web:example.com",
    "availableUserDomains": ["example.com"],
    "inviteCodeRequired": false
  }
  ```
  """
  def describe_server(conn) do
    response = %{
      did: Config.server_did(),
      availableUserDomains: Config.available_user_domains(),
      inviteCodeRequired: false,
      links: %{}
    }

    Handler.send_json(conn, response)
  end

  @doc """
  Create a new session (login).

  Request body:
  ```json
  {
    "identifier": "alice.example.com" or "did:plc:...",
    "password": "secret"
  }
  ```
  """
  def create_session(conn) do
    with :ok <- Handler.validate_json_content_type(conn),
         {:ok, body} <- Handler.parse_json_body(conn),
         {:ok, identifier} <- Handler.require_param(body, "identifier"),
         {:ok, password} <- Handler.require_param(body, "password") do
      # Look up user and verify password
      case authenticate_user(identifier, password) do
        {:ok, user} ->
          # Create tokens
          jwt_opts = jwt_opts()

          {:ok, access_token, _access_claims} =
            Jwt.create_access_token(user.did, jwt_opts)

          {:ok, refresh_token, refresh_claims} =
            Jwt.create_refresh_token(user.did, jwt_opts)

          # Store session
          Session.create(user.did, refresh_claims)

          response = %{
            did: user.did,
            handle: user.handle,
            accessJwt: access_token,
            refreshJwt: refresh_token
          }

          Handler.send_json(conn, response)

        {:error, :invalid_credentials} ->
          {status, body} = Error.auth_required("Invalid identifier or password")
          Handler.send_json(conn, body, status)
      end
    else
      {:error, message} when is_binary(message) ->
        Handler.send_error(conn, :invalid_request, message)

      {:error, _reason} ->
        Handler.send_error(conn, :invalid_request, "Invalid request body")
    end
  end

  @doc """
  Refresh the access token using a refresh token.

  Requires Authorization header with refresh JWT.
  """
  def refresh_session(conn) do
    with {:ok, token} <- Handler.get_bearer_token(conn),
         {:ok, claims} <- Jwt.verify_refresh_token(token, jwt_opts()),
         :ok <- check_session_valid(claims) do
      did = claims.did
      jwt_opts = jwt_opts()

      # Create new tokens
      {:ok, access_token, _access_claims} = Jwt.create_access_token(did, jwt_opts)
      {:ok, refresh_token, new_refresh_claims} = Jwt.create_refresh_token(did, jwt_opts)

      # Rotate the session
      Session.rotate(claims.jti, did, new_refresh_claims)

      # Get user info for response
      case get_user_by_did(did) do
        {:ok, user} ->
          response = %{
            did: user.did,
            handle: user.handle,
            accessJwt: access_token,
            refreshJwt: refresh_token
          }

          Handler.send_json(conn, response)

        {:error, _} ->
          # User no longer exists
          {status, body} = Error.auth_required("Account not found")
          Handler.send_json(conn, body, status)
      end
    else
      {:error, :no_token} ->
        {status, body} = Error.auth_required()
        Handler.send_json(conn, body, status)

      {:error, :invalid_token_scope} ->
        {status, body} = Error.invalid_token("Expected refresh token")
        Handler.send_json(conn, body, status)

      {:error, :session_not_found} ->
        {status, body} = Error.invalid_token("Session has been revoked")
        Handler.send_json(conn, body, status)

      {:error, _reason} ->
        {status, body} = Error.invalid_token()
        Handler.send_json(conn, body, status)
    end
  end

  @doc """
  Delete the current session (logout).

  Requires Authorization header with refresh JWT.
  """
  def delete_session(conn) do
    with {:ok, token} <- Handler.get_bearer_token(conn),
         {:ok, claims} <- Jwt.verify_refresh_token(token, jwt_opts()) do
      # Delete the session
      Session.delete(claims.jti)
      Handler.send_json(conn, %{})
    else
      {:error, :no_token} ->
        {status, body} = Error.auth_required()
        Handler.send_json(conn, body, status)

      {:error, _reason} ->
        {status, body} = Error.invalid_token()
        Handler.send_json(conn, body, status)
    end
  end

  @doc """
  Get information about the current session.

  Requires Authorization header with access JWT.
  """
  def get_session(conn) do
    with {:ok, token} <- Handler.get_bearer_token(conn),
         {:ok, claims} <- Jwt.verify_access_token(token, jwt_opts()),
         :ok <- check_not_expired(claims) do
      did = claims.did

      case get_user_by_did(did) do
        {:ok, user} ->
          response = %{
            did: user.did,
            handle: user.handle,
            email: Map.get(user, :email),
            emailConfirmed: Map.get(user, :email_confirmed, false)
          }

          Handler.send_json(conn, response)

        {:error, _} ->
          {status, body} = Error.auth_required("Account not found")
          Handler.send_json(conn, body, status)
      end
    else
      {:error, :no_token} ->
        {status, body} = Error.auth_required()
        Handler.send_json(conn, body, status)

      {:error, :expired_token} ->
        {status, body} = Error.expired_token()
        Handler.send_json(conn, body, status)

      {:error, _reason} ->
        {status, body} = Error.invalid_token()
        Handler.send_json(conn, body, status)
    end
  end

  # Private helpers

  defp jwt_opts do
    [
      iss: Config.server_did(),
      aud: Config.server_url()
    ]
  end

  defp check_not_expired(claims) do
    if Jwt.expired?(claims) do
      {:error, :expired_token}
    else
      :ok
    end
  end

  defp check_session_valid(claims) do
    if Session.valid?(claims.jti) do
      :ok
    else
      {:error, :session_not_found}
    end
  end

  # User management - stub implementation
  # In a real implementation, these would look up users from a database

  defp authenticate_user(identifier, password) do
    # For single-user PDS, check against configured user
    config_did = Config.user_did()
    config_handle = Config.user_handle()
    config_password = Config.user_password()

    cond do
      identifier == config_did && password == config_password ->
        {:ok, %{did: config_did, handle: config_handle}}

      identifier == config_handle && password == config_password ->
        {:ok, %{did: config_did, handle: config_handle}}

      true ->
        {:error, :invalid_credentials}
    end
  end

  defp get_user_by_did(did) do
    config_did = Config.user_did()
    config_handle = Config.user_handle()

    if did == config_did do
      {:ok, %{did: config_did, handle: config_handle}}
    else
      {:error, :user_not_found}
    end
  end
end
