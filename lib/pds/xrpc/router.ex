defmodule Pds.Xrpc.Router do
  @moduledoc """
  XRPC router for AT Protocol endpoints.

  Routes /xrpc/<nsid> requests to appropriate handler modules.

  ## Usage

  Add to your supervision tree or use directly:

      # In a Phoenix endpoint or Plug router
      forward "/xrpc", Pds.Xrpc.Router

  ## Configuration

  The router can be configured with:

    * `:jwt_opts` - JWT verification options (passed to auth plug)
    * `:session_store` - Session store process name

  Reference: https://atproto.com/specs/xrpc
  """

  use Plug.Router
  use Plug.ErrorHandler

  alias Pds.Xrpc.{Error, Handler}
  alias Pds.Xrpc.Endpoints

  # Parse URL-encoded query strings
  plug Plug.Parsers,
    parsers: [:urlencoded],
    pass: ["*/*"]

  plug :match
  plug :dispatch

  # Server endpoints
  get "/xrpc/com.atproto.server.describeServer" do
    Endpoints.Server.describe_server(conn)
  end

  post "/xrpc/com.atproto.server.createSession" do
    Endpoints.Server.create_session(conn)
  end

  post "/xrpc/com.atproto.server.refreshSession" do
    Endpoints.Server.refresh_session(conn)
  end

  post "/xrpc/com.atproto.server.deleteSession" do
    Endpoints.Server.delete_session(conn)
  end

  get "/xrpc/com.atproto.server.getSession" do
    Endpoints.Server.get_session(conn)
  end

  # Repo endpoints
  get "/xrpc/com.atproto.repo.describeRepo" do
    Endpoints.Repo.describe_repo(conn)
  end

  get "/xrpc/com.atproto.repo.getRecord" do
    Endpoints.Repo.get_record(conn)
  end

  get "/xrpc/com.atproto.repo.listRecords" do
    Endpoints.Repo.list_records(conn)
  end

  post "/xrpc/com.atproto.repo.createRecord" do
    Endpoints.Repo.create_record(conn)
  end

  post "/xrpc/com.atproto.repo.putRecord" do
    Endpoints.Repo.put_record(conn)
  end

  post "/xrpc/com.atproto.repo.deleteRecord" do
    Endpoints.Repo.delete_record(conn)
  end

  post "/xrpc/com.atproto.repo.uploadBlob" do
    Endpoints.Repo.upload_blob(conn)
  end

  # Sync endpoints
  get "/xrpc/com.atproto.sync.getRepo" do
    Endpoints.Sync.get_repo(conn)
  end

  get "/xrpc/com.atproto.sync.getBlob" do
    Endpoints.Sync.get_blob(conn)
  end

  # WebSocket subscription endpoint
  get "/xrpc/com.atproto.sync.subscribeRepos" do
    Pds.Sync.Firehose.Plug.call(conn, [])
  end

  # Identity endpoints
  get "/xrpc/com.atproto.identity.resolveHandle" do
    Endpoints.Identity.resolve_handle(conn)
  end

  # Health check
  get "/health" do
    Handler.send_json(conn, %{status: "ok"})
  end

  # Catch-all for unknown methods
  match _ do
    {status, body} = Error.not_implemented("Method not found")
    Handler.send_json(conn, body, status)
  end

  # Error handler
  @impl Plug.ErrorHandler
  def handle_errors(conn, %{kind: _kind, reason: _reason, stack: _stack}) do
    {status, body} = Error.internal_server_error()
    Handler.send_json(conn, body, status)
  end
end
