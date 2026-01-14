defmodule Pds.Config do
  @moduledoc """
  Configuration management for the PDS server.

  Provides runtime access to configuration values with sensible defaults
  for development.

  ## Configuration

  Set these in your config files or as environment variables:

      config :pds,
        server_did: "did:web:example.com",
        server_url: "https://example.com",
        user_did: "did:plc:...",
        user_handle: "alice.example.com",
        user_password: "secret",
        jwt_secret: "your-secret-key"

  Or via environment variables:
  - PDS_SERVER_DID
  - PDS_SERVER_URL
  - PDS_USER_DID
  - PDS_USER_HANDLE
  - PDS_USER_PASSWORD
  - PDS_JWT_SECRET
  """

  @doc """
  Get the server's DID (typically did:web:hostname).
  """
  @spec server_did() :: String.t()
  def server_did do
    get_env(:server_did, "did:web:localhost")
  end

  @doc """
  Get the server's URL.
  """
  @spec server_url() :: String.t()
  def server_url do
    get_env(:server_url, "http://localhost:4000")
  end

  @doc """
  Get available user domains for registration.
  """
  @spec available_user_domains() :: [String.t()]
  def available_user_domains do
    case get_env(:available_user_domains, nil) do
      nil ->
        # Extract domain from server URL
        uri = URI.parse(server_url())
        [uri.host || "localhost"]

      domains when is_list(domains) ->
        domains

      domain when is_binary(domain) ->
        [domain]
    end
  end

  @doc """
  Get the configured user's DID (for single-user PDS).
  """
  @spec user_did() :: String.t() | nil
  def user_did do
    get_env(:user_did, nil)
  end

  @doc """
  Get the configured user's handle (for single-user PDS).
  """
  @spec user_handle() :: String.t() | nil
  def user_handle do
    get_env(:user_handle, nil)
  end

  @doc """
  Get the configured user's password (for single-user PDS).
  """
  @spec user_password() :: String.t() | nil
  def user_password do
    get_env(:user_password, nil)
  end

  @doc """
  Get the JWT signing secret.
  """
  @spec jwt_secret() :: String.t()
  def jwt_secret do
    get_env(:jwt_secret, "default-dev-secret-change-me")
  end

  @doc """
  Get the data directory for persistent storage.
  """
  @spec data_dir() :: String.t()
  def data_dir do
    get_env(:data_dir, "priv/data")
  end

  @doc """
  Get the blob storage directory.
  """
  @spec blob_dir() :: String.t()
  def blob_dir do
    Path.join(data_dir(), "blobs")
  end

  @doc """
  Check if the server is in development mode.
  """
  @spec dev_mode?() :: boolean()
  def dev_mode? do
    Application.get_env(:pds, :env, :dev) == :dev
  end

  # Private helpers

  defp get_env(key, default) do
    env_key = "PDS_#{key |> Atom.to_string() |> String.upcase()}"

    case System.get_env(env_key) do
      nil -> Application.get_env(:pds, key, default)
      value -> value
    end
  end
end
