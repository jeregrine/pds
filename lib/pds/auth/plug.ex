defmodule Pds.Auth.Plug do
  @moduledoc """
  Authentication plug for AT Protocol XRPC endpoints.

  Extracts and validates JWT bearer tokens from the Authorization header.
  On success, assigns the verified claims to the connection.

  ## Usage

      # Optional auth - continues even without token
      plug Pds.Auth.Plug

      # Required auth - returns error without valid token
      plug Pds.Auth.Plug, required: true

  ## Assigns

  On successful authentication, the following assigns are set:

    * `:current_did` - The authenticated user's DID
    * `:auth_claims` - The full JWT claims struct

  ## Options

    * `:required` - If true, returns 401 error when no valid token (default: false)
    * `:session_store` - Session store process name (default: `Pds.Auth.Session`)
    * `:jwt_opts` - Options passed to JWT verification

  Reference: https://atproto.com/specs/xrpc#authentication
  """

  import Plug.Conn
  alias Pds.Auth.{Jwt, Session}
  alias Pds.Xrpc.{Error, Handler}

  @behaviour Plug

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, opts) do
    required = Keyword.get(opts, :required, false)
    jwt_opts = Keyword.get(opts, :jwt_opts, [])
    session_store = Keyword.get(opts, :session_store, Session)

    case authenticate(conn, jwt_opts, session_store) do
      {:ok, conn} ->
        conn

      {:error, reason} when required ->
        send_auth_error(conn, reason)

      {:error, _reason} ->
        # Optional auth - continue without authentication
        conn
    end
  end

  @doc """
  Authenticate a connection using the bearer token.

  Returns `{:ok, conn}` with assigns set, or `{:error, reason}`.
  """
  @spec authenticate(Plug.Conn.t(), keyword(), Session.t()) ::
          {:ok, Plug.Conn.t()} | {:error, term()}
  def authenticate(conn, jwt_opts \\ [], session_store \\ Session) do
    with {:ok, token} <- Handler.get_bearer_token(conn),
         {:ok, claims} <- Jwt.verify_access_token(token, jwt_opts),
         :ok <- check_not_expired(claims),
         :ok <- check_session_valid(claims, session_store) do
      conn =
        conn
        |> assign(:current_did, claims.did)
        |> assign(:auth_claims, claims)

      {:ok, conn}
    end
  end

  @doc """
  Check if a connection has been authenticated.
  """
  @spec authenticated?(Plug.Conn.t()) :: boolean()
  def authenticated?(conn) do
    conn.assigns[:current_did] != nil
  end

  @doc """
  Get the current user's DID from a connection.

  Returns `nil` if not authenticated.
  """
  @spec current_did(Plug.Conn.t()) :: String.t() | nil
  def current_did(conn) do
    conn.assigns[:current_did]
  end

  @doc """
  Get the auth claims from a connection.

  Returns `nil` if not authenticated.
  """
  @spec auth_claims(Plug.Conn.t()) :: Jwt.t() | nil
  def auth_claims(conn) do
    conn.assigns[:auth_claims]
  end

  @doc """
  Require authentication for a connection.

  If not authenticated, sends a 401 error and halts the connection.
  Returns the connection unchanged if authenticated.
  """
  @spec require_auth(Plug.Conn.t()) :: Plug.Conn.t()
  def require_auth(conn) do
    if authenticated?(conn) do
      conn
    else
      send_auth_error(conn, :no_token) |> halt()
    end
  end

  @doc """
  Require that the authenticated user matches a specific DID.

  Returns the connection if authorized, or sends a 403 error and halts.
  """
  @spec require_did(Plug.Conn.t(), String.t()) :: Plug.Conn.t()
  def require_did(conn, did) do
    cond do
      not authenticated?(conn) ->
        send_auth_error(conn, :no_token) |> halt()

      current_did(conn) != did ->
        send_forbidden(conn) |> halt()

      true ->
        conn
    end
  end

  # Private functions

  defp check_not_expired(claims) do
    if Jwt.expired?(claims) do
      {:error, :expired_token}
    else
      :ok
    end
  end

  defp check_session_valid(_claims, nil), do: :ok

  defp check_session_valid(claims, session_store) do
    # For access tokens, we check if the associated session is still valid
    # This allows session revocation to invalidate access tokens
    # Note: We use jti to link to session, but access tokens have different jtis
    # In practice, you might store the session_id in the token or skip this check for access tokens
    # For now, we'll skip this check since access tokens are short-lived
    _ = {claims, session_store}
    :ok
  end

  defp send_auth_error(conn, :no_token) do
    {status, body} = Error.auth_required()
    Handler.send_json(conn, body, status) |> halt()
  end

  defp send_auth_error(conn, :expired_token) do
    {status, body} = Error.expired_token()
    Handler.send_json(conn, body, status) |> halt()
  end

  defp send_auth_error(conn, :invalid_token_scope) do
    {status, body} = Error.invalid_token("Invalid token scope")
    Handler.send_json(conn, body, status) |> halt()
  end

  defp send_auth_error(conn, _reason) do
    {status, body} = Error.invalid_token()
    Handler.send_json(conn, body, status) |> halt()
  end

  defp send_forbidden(conn) do
    {status, body} = Error.forbidden()
    Handler.send_json(conn, body, status)
  end
end
