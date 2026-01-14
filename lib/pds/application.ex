defmodule Pds.Application do
  @moduledoc """
  OTP Application for the AT Protocol PDS.

  Starts the supervision tree with:
  - HTTP server (Bandit)
  - Session manager
  - Sequence tracker
  - Firehose (WebSocket event stream)
  """

  use Application

  @impl true
  def start(_type, _args) do
    # Ensure data directories exist
    ensure_directories()

    children = [
      # Session management
      {Pds.Auth.Session, name: Pds.Auth.Session, persist: true},

      # Firehose supervisor (includes Registry + Sequence)
      Pds.Sync.Firehose,

      # HTTP server
      {Bandit, plug: Pds.Xrpc.Router, port: port()}
    ]

    opts = [strategy: :one_for_one, name: Pds.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp port do
    case System.get_env("PORT") do
      nil -> 4000
      port -> String.to_integer(port)
    end
  end

  defp ensure_directories do
    File.mkdir_p!(Pds.Config.data_dir())
    File.mkdir_p!(Pds.Config.blob_dir())
  end
end
