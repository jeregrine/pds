defmodule Pds.Xrpc.RouterTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias Pds.Xrpc.Router

  @opts Router.init([])

  describe "health check" do
    test "returns ok status" do
      conn =
        conn(:get, "/health")
        |> Router.call(@opts)

      assert conn.status == 200
      body = JSON.decode!(conn.resp_body)
      assert body["status"] == "ok"
    end
  end

  describe "describeServer" do
    test "returns server info" do
      conn =
        conn(:get, "/xrpc/com.atproto.server.describeServer")
        |> Router.call(@opts)

      assert conn.status == 200
      body = JSON.decode!(conn.resp_body)
      assert is_binary(body["did"])
      assert is_list(body["availableUserDomains"])
    end
  end

  describe "unknown endpoints" do
    test "returns not implemented for unknown XRPC method" do
      conn =
        conn(:get, "/com.example.unknown.method")
        |> Router.call(@opts)

      assert conn.status == 501
      body = JSON.decode!(conn.resp_body)
      assert body["error"] == "NotImplemented"
    end
  end

  describe "getRecord" do
    test "returns error for missing repo param" do
      conn =
        conn(:get, "/xrpc/com.atproto.repo.getRecord?collection=app.bsky.feed.post&rkey=123")
        |> Router.call(@opts)

      assert conn.status == 400
      body = JSON.decode!(conn.resp_body)
      assert body["error"] == "InvalidRequest"
      assert body["message"] =~ "repo"
    end

    test "returns error for missing collection param" do
      conn =
        conn(:get, "/xrpc/com.atproto.repo.getRecord?repo=did:plc:test&rkey=123")
        |> Router.call(@opts)

      assert conn.status == 400
      body = JSON.decode!(conn.resp_body)
      assert body["message"] =~ "collection"
    end

    test "returns not found for valid params" do
      conn =
        conn(:get, "/xrpc/com.atproto.repo.getRecord?repo=did:plc:test&collection=app.bsky.feed.post&rkey=123")
        |> Router.call(@opts)

      assert conn.status == 404
      body = JSON.decode!(conn.resp_body)
      assert body["error"] == "RecordNotFound"
    end
  end

  describe "listRecords" do
    test "returns empty list for valid params" do
      conn =
        conn(:get, "/xrpc/com.atproto.repo.listRecords?repo=did:plc:test&collection=app.bsky.feed.post")
        |> Router.call(@opts)

      assert conn.status == 200
      body = JSON.decode!(conn.resp_body)
      assert body["records"] == []
    end
  end

  describe "createRecord" do
    test "returns auth required without token" do
      conn =
        conn(:post, "/xrpc/com.atproto.repo.createRecord")
        |> put_req_header("content-type", "application/json")
        |> Router.call(@opts)

      assert conn.status == 401
      body = JSON.decode!(conn.resp_body)
      assert body["error"] == "AuthRequired"
    end
  end

  describe "resolveHandle" do
    test "returns error for missing handle param" do
      conn =
        conn(:get, "/xrpc/com.atproto.identity.resolveHandle")
        |> Router.call(@opts)

      assert conn.status == 400
      body = JSON.decode!(conn.resp_body)
      assert body["message"] =~ "handle"
    end

    test "returns error for invalid handle format" do
      conn =
        conn(:get, "/xrpc/com.atproto.identity.resolveHandle?handle=not valid")
        |> Router.call(@opts)

      assert conn.status == 400
      body = JSON.decode!(conn.resp_body)
      assert body["message"] =~ "Invalid"
    end
  end

  describe "sync endpoints" do
    test "getRepo returns error for missing did" do
      conn =
        conn(:get, "/xrpc/com.atproto.sync.getRepo")
        |> Router.call(@opts)

      assert conn.status == 400
      body = JSON.decode!(conn.resp_body)
      assert body["message"] =~ "did"
    end

    test "getBlob returns error for missing params" do
      conn =
        conn(:get, "/xrpc/com.atproto.sync.getBlob")
        |> Router.call(@opts)

      assert conn.status == 400
    end

    test "getBlob returns not found for valid params" do
      conn =
        conn(:get, "/xrpc/com.atproto.sync.getBlob?did=did:plc:test&cid=bafytest")
        |> Router.call(@opts)

      assert conn.status == 404
      body = JSON.decode!(conn.resp_body)
      assert body["error"] == "BlobNotFound"
    end
  end

  describe "session endpoints" do
    test "getSession returns auth required without token" do
      conn =
        conn(:get, "/xrpc/com.atproto.server.getSession")
        |> Router.call(@opts)

      assert conn.status == 401
    end

    test "deleteSession returns auth required without token" do
      conn =
        conn(:post, "/xrpc/com.atproto.server.deleteSession")
        |> Router.call(@opts)

      assert conn.status == 401
    end

    test "refreshSession returns auth required without token" do
      conn =
        conn(:post, "/xrpc/com.atproto.server.refreshSession")
        |> Router.call(@opts)

      assert conn.status == 401
    end

    test "createSession returns error for invalid request" do
      conn =
        conn(:post, "/xrpc/com.atproto.server.createSession")
        |> put_req_header("content-type", "application/json")
        |> Router.call(@opts)

      assert conn.status == 400
      body = JSON.decode!(conn.resp_body)
      assert body["error"] == "InvalidRequest"
    end
  end
end
