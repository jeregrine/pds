defmodule Pds.Auth.Jwt do
  @moduledoc """
  JWT token handling for AT Protocol authentication.

  AT Protocol uses JWT access tokens and refresh tokens for session management.
  Access tokens are short-lived and used for API requests.
  Refresh tokens are longer-lived and used to obtain new access tokens.

  Token structure:
  - `iss`: Issuer (the PDS service DID)
  - `aud`: Audience (the PDS service URL)
  - `sub`: Subject (the user's DID)
  - `iat`: Issued at timestamp
  - `exp`: Expiration timestamp
  - `scope`: Token scope ("com.atproto.access" or "com.atproto.refresh")
  - `jti`: JWT ID (unique token identifier)

  Reference: https://atproto.com/specs/xrpc#authentication
  """

  use Joken.Config

  alias Pds.Data.Tid

  @access_scope "com.atproto.access"
  @refresh_scope "com.atproto.refresh"

  # Token expiration times
  @access_token_ttl 2 * 60 * 60  # 2 hours in seconds
  @refresh_token_ttl 90 * 24 * 60 * 60  # 90 days in seconds

  @type token_type :: :access | :refresh
  @type claims :: map()

  defstruct [:did, :scope, :jti, :iat, :exp, :iss, :aud]

  @type t :: %__MODULE__{
          did: String.t(),
          scope: String.t(),
          jti: String.t(),
          iat: integer(),
          exp: integer(),
          iss: String.t(),
          aud: String.t()
        }

  @doc """
  Create an access token for a user session.

  ## Parameters

    * `did` - The user's DID
    * `opts` - Options:
      * `:iss` - Issuer (required, the PDS service DID)
      * `:aud` - Audience (required, the PDS service URL)
      * `:ttl` - Time to live in seconds (default: 2 hours)

  """
  @spec create_access_token(String.t(), keyword()) :: {:ok, String.t(), t()} | {:error, term()}
  def create_access_token(did, opts) do
    create_token(did, :access, opts)
  end

  @doc """
  Create a refresh token for a user session.

  ## Parameters

    * `did` - The user's DID
    * `opts` - Options:
      * `:iss` - Issuer (required, the PDS service DID)
      * `:aud` - Audience (required, the PDS service URL)
      * `:ttl` - Time to live in seconds (default: 90 days)

  """
  @spec create_refresh_token(String.t(), keyword()) :: {:ok, String.t(), t()} | {:error, term()}
  def create_refresh_token(did, opts) do
    create_token(did, :refresh, opts)
  end

  @doc """
  Verify and decode a JWT token.

  Returns `{:ok, claims}` if valid, `{:error, reason}` otherwise.
  """
  @spec verify_token(String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def verify_token(token, opts \\ []) do
    signer = get_signer(opts)

    case Joken.verify(token, signer) do
      {:ok, claims} ->
        parse_claims(claims)

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Verify an access token specifically.

  Ensures the token has the correct scope.
  """
  @spec verify_access_token(String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def verify_access_token(token, opts \\ []) do
    with {:ok, claims} <- verify_token(token, opts) do
      if claims.scope == @access_scope do
        {:ok, claims}
      else
        {:error, :invalid_token_scope}
      end
    end
  end

  @doc """
  Verify a refresh token specifically.

  Ensures the token has the correct scope.
  """
  @spec verify_refresh_token(String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def verify_refresh_token(token, opts \\ []) do
    with {:ok, claims} <- verify_token(token, opts) do
      if claims.scope == @refresh_scope do
        {:ok, claims}
      else
        {:error, :invalid_token_scope}
      end
    end
  end

  @doc """
  Check if a token is expired.
  """
  @spec expired?(t()) :: boolean()
  def expired?(%__MODULE__{exp: exp}) do
    now = System.system_time(:second)
    exp < now
  end

  @doc """
  Get the default access token TTL in seconds.
  """
  @spec access_token_ttl() :: pos_integer()
  def access_token_ttl, do: @access_token_ttl

  @doc """
  Get the default refresh token TTL in seconds.
  """
  @spec refresh_token_ttl() :: pos_integer()
  def refresh_token_ttl, do: @refresh_token_ttl

  @doc """
  Generate a unique token ID (JTI).
  """
  @spec generate_jti() :: String.t()
  def generate_jti do
    Tid.new()
  end

  # Private functions

  defp create_token(did, type, opts) do
    with {:ok, iss} <- fetch_required(opts, :iss),
         {:ok, aud} <- fetch_required(opts, :aud) do
      now = System.system_time(:second)
      ttl = Keyword.get(opts, :ttl, default_ttl(type))
      jti = generate_jti()
      scope = scope_for_type(type)

      claims = %{
        "sub" => did,
        "iss" => iss,
        "aud" => aud,
        "iat" => now,
        "exp" => now + ttl,
        "scope" => scope,
        "jti" => jti
      }

      signer = get_signer(opts)

      case Joken.encode_and_sign(claims, signer) do
        {:ok, token, _claims} ->
          parsed = %__MODULE__{
            did: did,
            scope: scope,
            jti: jti,
            iat: now,
            exp: now + ttl,
            iss: iss,
            aud: aud
          }

          {:ok, token, parsed}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp parse_claims(claims) do
    {:ok,
     %__MODULE__{
       did: Map.get(claims, "sub"),
       scope: Map.get(claims, "scope"),
       jti: Map.get(claims, "jti"),
       iat: Map.get(claims, "iat"),
       exp: Map.get(claims, "exp"),
       iss: Map.get(claims, "iss"),
       aud: Map.get(claims, "aud")
     }}
  end

  defp scope_for_type(:access), do: @access_scope
  defp scope_for_type(:refresh), do: @refresh_scope

  defp default_ttl(:access), do: @access_token_ttl
  defp default_ttl(:refresh), do: @refresh_token_ttl

  defp fetch_required(opts, key) do
    case Keyword.get(opts, key) do
      nil -> {:error, {:missing_option, key}}
      value -> {:ok, value}
    end
  end

  defp get_signer(opts) do
    case Keyword.get(opts, :secret) do
      nil ->
        # Use default secret from config or a fallback
        secret = Application.get_env(:pds, :jwt_secret, "default-dev-secret-change-me")
        Joken.Signer.create("HS256", secret)

      secret ->
        Joken.Signer.create("HS256", secret)
    end
  end
end
