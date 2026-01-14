defmodule Pds.Xrpc.HandlerTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test
  doctest Pds.Xrpc.Handler

  alias Pds.Xrpc.Handler

  describe "extract_nsid/1" do
    test "extracts NSID from valid path" do
      assert {:ok, "com.atproto.repo.getRecord"} =
               Handler.extract_nsid("/xrpc/com.atproto.repo.getRecord")
    end

    test "extracts NSID ignoring query string" do
      assert {:ok, "com.atproto.repo.getRecord"} =
               Handler.extract_nsid("/xrpc/com.atproto.repo.getRecord?repo=test")
    end

    test "returns error for invalid paths" do
      assert {:error, :invalid_xrpc_path} = Handler.extract_nsid("/other/path")
      assert {:error, :invalid_xrpc_path} = Handler.extract_nsid("/xrpc/")
      assert {:error, :invalid_xrpc_path} = Handler.extract_nsid("")
    end
  end

  describe "request_type/1" do
    test "returns :query for GET" do
      conn = conn(:get, "/xrpc/test")
      assert Handler.request_type(conn) == :query
    end

    test "returns :procedure for POST" do
      conn = conn(:post, "/xrpc/test")
      assert Handler.request_type(conn) == :procedure
    end

    test "returns :unknown for other methods" do
      conn = conn(:delete, "/xrpc/test")
      assert Handler.request_type(conn) == :unknown
    end
  end

  describe "parse_query_params/1" do
    test "parses simple query params" do
      conn = conn(:get, "/xrpc/test?repo=did:plc:test&collection=app.bsky.feed.post")
      params = Handler.parse_query_params(conn)

      assert params["repo"] == "did:plc:test"
      assert params["collection"] == "app.bsky.feed.post"
    end

    test "returns empty map for no params" do
      conn = conn(:get, "/xrpc/test")
      params = Handler.parse_query_params(conn)

      assert params == %{}
    end
  end

  describe "require_param/2" do
    test "returns value for existing param" do
      params = %{"repo" => "did:plc:test"}
      assert {:ok, "did:plc:test"} = Handler.require_param(params, "repo")
    end

    test "returns error for missing param" do
      params = %{}
      assert {:error, msg} = Handler.require_param(params, "repo")
      assert msg =~ "Missing required parameter"
    end

    test "returns error for empty param" do
      params = %{"repo" => ""}
      assert {:error, _} = Handler.require_param(params, "repo")
    end
  end

  describe "get_param/3" do
    test "returns value for existing param" do
      params = %{"limit" => "50"}
      assert "50" = Handler.get_param(params, "limit", "25")
    end

    test "returns default for missing param" do
      params = %{}
      assert "25" = Handler.get_param(params, "limit", "25")
    end

    test "returns default for empty param" do
      params = %{"limit" => ""}
      assert "25" = Handler.get_param(params, "limit", "25")
    end
  end

  describe "parse_int_param/3" do
    test "parses integer string" do
      params = %{"limit" => "50"}
      assert {:ok, 50} = Handler.parse_int_param(params, "limit")
    end

    test "returns default for missing" do
      params = %{}
      assert {:ok, 25} = Handler.parse_int_param(params, "limit", 25)
    end

    test "returns error for invalid integer" do
      params = %{"limit" => "abc"}
      assert {:error, _} = Handler.parse_int_param(params, "limit")
    end

    test "accepts integer values directly" do
      params = %{"limit" => 50}
      assert {:ok, 50} = Handler.parse_int_param(params, "limit")
    end
  end

  describe "parse_bool_param/3" do
    test "parses boolean strings" do
      assert {:ok, true} = Handler.parse_bool_param(%{"flag" => "true"}, "flag")
      assert {:ok, false} = Handler.parse_bool_param(%{"flag" => "false"}, "flag")
      assert {:ok, true} = Handler.parse_bool_param(%{"flag" => "1"}, "flag")
      assert {:ok, false} = Handler.parse_bool_param(%{"flag" => "0"}, "flag")
    end

    test "accepts boolean values directly" do
      assert {:ok, true} = Handler.parse_bool_param(%{"flag" => true}, "flag")
      assert {:ok, false} = Handler.parse_bool_param(%{"flag" => false}, "flag")
    end

    test "returns default for missing" do
      assert {:ok, true} = Handler.parse_bool_param(%{}, "flag", true)
      assert {:ok, false} = Handler.parse_bool_param(%{}, "flag", false)
    end

    test "returns error for invalid boolean" do
      assert {:error, _} = Handler.parse_bool_param(%{"flag" => "maybe"}, "flag")
    end
  end

  describe "get_bearer_token/1" do
    test "extracts bearer token from header" do
      conn =
        conn(:get, "/xrpc/test")
        |> put_req_header("authorization", "Bearer abc123")

      assert {:ok, "abc123"} = Handler.get_bearer_token(conn)
    end

    test "returns error when no token" do
      conn = conn(:get, "/xrpc/test")
      assert {:error, :no_token} = Handler.get_bearer_token(conn)
    end

    test "returns error for non-bearer auth" do
      conn =
        conn(:get, "/xrpc/test")
        |> put_req_header("authorization", "Basic abc123")

      assert {:error, :no_token} = Handler.get_bearer_token(conn)
    end
  end

  describe "validate_json_content_type/1" do
    test "accepts application/json" do
      conn =
        conn(:post, "/xrpc/test")
        |> put_req_header("content-type", "application/json")

      assert :ok = Handler.validate_json_content_type(conn)
    end

    test "accepts application/json with charset" do
      conn =
        conn(:post, "/xrpc/test")
        |> put_req_header("content-type", "application/json; charset=utf-8")

      assert :ok = Handler.validate_json_content_type(conn)
    end

    test "accepts empty content type (empty body)" do
      conn = conn(:post, "/xrpc/test")
      assert :ok = Handler.validate_json_content_type(conn)
    end

    test "rejects other content types" do
      conn =
        conn(:post, "/xrpc/test")
        |> put_req_header("content-type", "text/plain")

      assert {:error, _} = Handler.validate_json_content_type(conn)
    end
  end

  describe "send_json/3" do
    test "sends JSON response with correct content type" do
      conn =
        conn(:get, "/xrpc/test")
        |> Handler.send_json(%{data: "test"})

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") |> hd() =~ "application/json"
      assert conn.resp_body == ~s({"data":"test"})
    end

    test "sends with custom status code" do
      conn =
        conn(:get, "/xrpc/test")
        |> Handler.send_json(%{created: true}, 201)

      assert conn.status == 201
    end
  end

  describe "send_error/3" do
    test "sends error response with correct status" do
      conn =
        conn(:get, "/xrpc/test")
        |> Handler.send_error(:not_found, "Resource not found")

      assert conn.status == 404
      body = JSON.decode!(conn.resp_body)
      assert body["error"] == "NotFound"
      assert body["message"] == "Resource not found"
    end

    test "accepts pre-built error tuple" do
      error = Pds.Xrpc.Error.invalid_request("Bad input")

      conn =
        conn(:get, "/xrpc/test")
        |> Handler.send_error(error)

      assert conn.status == 400
      body = JSON.decode!(conn.resp_body)
      assert body["error"] == "InvalidRequest"
    end
  end

  describe "send_binary/4" do
    test "sends binary with correct content type" do
      conn =
        conn(:get, "/xrpc/test")
        |> Handler.send_binary("binary data", "application/octet-stream")

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") |> hd() =~ "application/octet-stream"
      assert conn.resp_body == "binary data"
    end
  end
end
