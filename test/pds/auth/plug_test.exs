defmodule Pds.Auth.PlugTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias Pds.Auth.Plug, as: AuthPlug
  alias Pds.Auth.Jwt

  @test_secret "test-secret-for-auth-plug"
  @test_did "did:plc:testuser123"
  @test_iss "did:web:test.pds.example"
  @test_aud "https://test.pds.example"

  defp jwt_opts do
    [iss: @test_iss, aud: @test_aud, secret: @test_secret]
  end

  defp create_valid_token do
    {:ok, token, _claims} = Jwt.create_access_token(@test_did, jwt_opts())
    token
  end

  defp create_expired_token do
    opts = jwt_opts() ++ [ttl: -1]
    {:ok, token, _claims} = Jwt.create_access_token(@test_did, opts)
    token
  end

  defp create_refresh_token do
    {:ok, token, _claims} = Jwt.create_refresh_token(@test_did, jwt_opts())
    token
  end

  defp conn_with_token(token) do
    conn(:get, "/xrpc/test")
    |> put_req_header("authorization", "Bearer #{token}")
  end

  describe "call/2 with optional auth" do
    test "continues without token" do
      conn = conn(:get, "/xrpc/test")
      result = AuthPlug.call(conn, jwt_opts: jwt_opts())

      refute result.halted
      assert result.assigns[:current_did] == nil
    end

    test "authenticates with valid token" do
      token = create_valid_token()
      conn = conn_with_token(token)
      result = AuthPlug.call(conn, jwt_opts: jwt_opts())

      refute result.halted
      assert result.assigns[:current_did] == @test_did
      assert result.assigns[:auth_claims] != nil
    end

    test "continues with invalid token (optional)" do
      conn =
        conn(:get, "/xrpc/test")
        |> put_req_header("authorization", "Bearer invalid-token")

      result = AuthPlug.call(conn, jwt_opts: jwt_opts())

      refute result.halted
      assert result.assigns[:current_did] == nil
    end
  end

  describe "call/2 with required auth" do
    test "returns 401 without token" do
      conn = conn(:get, "/xrpc/test")
      result = AuthPlug.call(conn, required: true, jwt_opts: jwt_opts())

      assert result.halted
      assert result.status == 401

      body = JSON.decode!(result.resp_body)
      assert body["error"] == "AuthRequired"
    end

    test "returns 400 with invalid token" do
      conn =
        conn(:get, "/xrpc/test")
        |> put_req_header("authorization", "Bearer invalid-token")

      result = AuthPlug.call(conn, required: true, jwt_opts: jwt_opts())

      assert result.halted
      assert result.status == 400

      body = JSON.decode!(result.resp_body)
      assert body["error"] == "InvalidToken"
    end

    test "returns 400 with expired token" do
      token = create_expired_token()
      conn = conn_with_token(token)
      result = AuthPlug.call(conn, required: true, jwt_opts: jwt_opts())

      assert result.halted
      assert result.status == 400

      body = JSON.decode!(result.resp_body)
      assert body["error"] == "ExpiredToken"
    end

    test "returns 400 with refresh token (wrong scope)" do
      token = create_refresh_token()
      conn = conn_with_token(token)
      result = AuthPlug.call(conn, required: true, jwt_opts: jwt_opts())

      assert result.halted
      assert result.status == 400

      body = JSON.decode!(result.resp_body)
      assert body["error"] == "InvalidToken"
    end

    test "authenticates with valid token" do
      token = create_valid_token()
      conn = conn_with_token(token)
      result = AuthPlug.call(conn, required: true, jwt_opts: jwt_opts())

      refute result.halted
      assert result.assigns[:current_did] == @test_did
    end
  end

  describe "authenticate/3" do
    test "returns ok with valid token" do
      token = create_valid_token()
      conn = conn_with_token(token)

      assert {:ok, result} = AuthPlug.authenticate(conn, jwt_opts())
      assert result.assigns[:current_did] == @test_did
      assert result.assigns[:auth_claims].did == @test_did
    end

    test "returns error without token" do
      conn = conn(:get, "/xrpc/test")

      assert {:error, :no_token} = AuthPlug.authenticate(conn, jwt_opts())
    end

    test "returns error with invalid token" do
      conn =
        conn(:get, "/xrpc/test")
        |> put_req_header("authorization", "Bearer bad-token")

      assert {:error, _reason} = AuthPlug.authenticate(conn, jwt_opts())
    end

    test "returns error with expired token" do
      token = create_expired_token()
      conn = conn_with_token(token)

      assert {:error, :expired_token} = AuthPlug.authenticate(conn, jwt_opts())
    end
  end

  describe "authenticated?/1" do
    test "returns true when authenticated" do
      token = create_valid_token()
      conn = conn_with_token(token)
      {:ok, authed_conn} = AuthPlug.authenticate(conn, jwt_opts())

      assert AuthPlug.authenticated?(authed_conn)
    end

    test "returns false when not authenticated" do
      conn = conn(:get, "/xrpc/test")
      refute AuthPlug.authenticated?(conn)
    end
  end

  describe "current_did/1" do
    test "returns DID when authenticated" do
      token = create_valid_token()
      conn = conn_with_token(token)
      {:ok, authed_conn} = AuthPlug.authenticate(conn, jwt_opts())

      assert AuthPlug.current_did(authed_conn) == @test_did
    end

    test "returns nil when not authenticated" do
      conn = conn(:get, "/xrpc/test")
      assert AuthPlug.current_did(conn) == nil
    end
  end

  describe "auth_claims/1" do
    test "returns claims when authenticated" do
      token = create_valid_token()
      conn = conn_with_token(token)
      {:ok, authed_conn} = AuthPlug.authenticate(conn, jwt_opts())

      claims = AuthPlug.auth_claims(authed_conn)
      assert claims != nil
      assert claims.did == @test_did
      assert claims.scope == "com.atproto.access"
    end

    test "returns nil when not authenticated" do
      conn = conn(:get, "/xrpc/test")
      assert AuthPlug.auth_claims(conn) == nil
    end
  end

  describe "require_auth/1" do
    test "returns conn unchanged when authenticated" do
      token = create_valid_token()
      conn = conn_with_token(token)
      {:ok, authed_conn} = AuthPlug.authenticate(conn, jwt_opts())

      result = AuthPlug.require_auth(authed_conn)
      refute result.halted
      assert result == authed_conn
    end

    test "sends 401 and halts when not authenticated" do
      conn = conn(:get, "/xrpc/test")
      result = AuthPlug.require_auth(conn)

      assert result.halted
      assert result.status == 401
    end
  end

  describe "require_did/2" do
    test "returns conn when DID matches" do
      token = create_valid_token()
      conn = conn_with_token(token)
      {:ok, authed_conn} = AuthPlug.authenticate(conn, jwt_opts())

      result = AuthPlug.require_did(authed_conn, @test_did)
      refute result.halted
    end

    test "sends 403 when DID doesn't match" do
      token = create_valid_token()
      conn = conn_with_token(token)
      {:ok, authed_conn} = AuthPlug.authenticate(conn, jwt_opts())

      result = AuthPlug.require_did(authed_conn, "did:plc:otheruser")
      assert result.halted
      assert result.status == 403

      body = JSON.decode!(result.resp_body)
      assert body["error"] == "Forbidden"
    end

    test "sends 401 when not authenticated" do
      conn = conn(:get, "/xrpc/test")
      result = AuthPlug.require_did(conn, @test_did)

      assert result.halted
      assert result.status == 401
    end
  end
end
