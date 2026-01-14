defmodule Pds.Auth.JwtTest do
  use ExUnit.Case, async: true

  alias Pds.Auth.Jwt

  @test_secret "test-secret-for-jwt-signing"
  @test_did "did:plc:testuser123"
  @test_iss "did:web:test.pds.example"
  @test_aud "https://test.pds.example"

  defp common_opts do
    [iss: @test_iss, aud: @test_aud, secret: @test_secret]
  end

  describe "create_access_token/2" do
    test "creates a valid access token" do
      opts = common_opts()
      assert {:ok, token, claims} = Jwt.create_access_token(@test_did, opts)

      assert is_binary(token)
      assert claims.did == @test_did
      assert claims.scope == "com.atproto.access"
      assert claims.iss == @test_iss
      assert claims.aud == @test_aud
      assert is_binary(claims.jti)
      assert is_integer(claims.iat)
      assert is_integer(claims.exp)
      assert claims.exp > claims.iat
    end

    test "uses default TTL" do
      opts = common_opts()
      {:ok, _token, claims} = Jwt.create_access_token(@test_did, opts)

      expected_exp = claims.iat + Jwt.access_token_ttl()
      assert claims.exp == expected_exp
    end

    test "accepts custom TTL" do
      opts = common_opts() ++ [ttl: 3600]
      {:ok, _token, claims} = Jwt.create_access_token(@test_did, opts)

      assert claims.exp == claims.iat + 3600
    end

    test "returns error when iss is missing" do
      opts = [aud: @test_aud, secret: @test_secret]
      assert {:error, {:missing_option, :iss}} = Jwt.create_access_token(@test_did, opts)
    end

    test "returns error when aud is missing" do
      opts = [iss: @test_iss, secret: @test_secret]
      assert {:error, {:missing_option, :aud}} = Jwt.create_access_token(@test_did, opts)
    end
  end

  describe "create_refresh_token/2" do
    test "creates a valid refresh token" do
      opts = common_opts()
      assert {:ok, token, claims} = Jwt.create_refresh_token(@test_did, opts)

      assert is_binary(token)
      assert claims.did == @test_did
      assert claims.scope == "com.atproto.refresh"
    end

    test "uses default TTL (90 days)" do
      opts = common_opts()
      {:ok, _token, claims} = Jwt.create_refresh_token(@test_did, opts)

      expected_exp = claims.iat + Jwt.refresh_token_ttl()
      assert claims.exp == expected_exp
    end
  end

  describe "verify_token/2" do
    test "verifies a valid token" do
      opts = common_opts()
      {:ok, token, original} = Jwt.create_access_token(@test_did, opts)

      assert {:ok, verified} = Jwt.verify_token(token, opts)
      assert verified.did == original.did
      assert verified.scope == original.scope
      assert verified.jti == original.jti
    end

    test "rejects token with wrong secret" do
      opts = common_opts()
      {:ok, token, _} = Jwt.create_access_token(@test_did, opts)

      wrong_opts = Keyword.put(opts, :secret, "wrong-secret")
      assert {:error, _} = Jwt.verify_token(token, wrong_opts)
    end

    test "rejects malformed token" do
      assert {:error, _} = Jwt.verify_token("not.a.valid.token", common_opts())
    end
  end

  describe "verify_access_token/2" do
    test "verifies access token" do
      opts = common_opts()
      {:ok, token, _} = Jwt.create_access_token(@test_did, opts)

      assert {:ok, claims} = Jwt.verify_access_token(token, opts)
      assert claims.scope == "com.atproto.access"
    end

    test "rejects refresh token" do
      opts = common_opts()
      {:ok, token, _} = Jwt.create_refresh_token(@test_did, opts)

      assert {:error, :invalid_token_scope} = Jwt.verify_access_token(token, opts)
    end
  end

  describe "verify_refresh_token/2" do
    test "verifies refresh token" do
      opts = common_opts()
      {:ok, token, _} = Jwt.create_refresh_token(@test_did, opts)

      assert {:ok, claims} = Jwt.verify_refresh_token(token, opts)
      assert claims.scope == "com.atproto.refresh"
    end

    test "rejects access token" do
      opts = common_opts()
      {:ok, token, _} = Jwt.create_access_token(@test_did, opts)

      assert {:error, :invalid_token_scope} = Jwt.verify_refresh_token(token, opts)
    end
  end

  describe "expired?/1" do
    test "returns false for non-expired token" do
      opts = common_opts()
      {:ok, _token, claims} = Jwt.create_access_token(@test_did, opts)

      refute Jwt.expired?(claims)
    end

    test "returns true for expired token" do
      opts = common_opts() ++ [ttl: -1]  # Already expired
      {:ok, _token, claims} = Jwt.create_access_token(@test_did, opts)

      assert Jwt.expired?(claims)
    end
  end

  describe "generate_jti/0" do
    test "generates unique IDs" do
      jti1 = Jwt.generate_jti()
      jti2 = Jwt.generate_jti()

      assert is_binary(jti1)
      assert is_binary(jti2)
      assert jti1 != jti2
    end
  end

  describe "token TTL functions" do
    test "access_token_ttl returns 2 hours" do
      assert Jwt.access_token_ttl() == 2 * 60 * 60
    end

    test "refresh_token_ttl returns 90 days" do
      assert Jwt.refresh_token_ttl() == 90 * 24 * 60 * 60
    end
  end

  describe "roundtrip" do
    test "create and verify access token" do
      opts = common_opts()
      {:ok, token, original} = Jwt.create_access_token(@test_did, opts)
      {:ok, verified} = Jwt.verify_access_token(token, opts)

      assert verified.did == original.did
      assert verified.scope == original.scope
      assert verified.iss == original.iss
      assert verified.aud == original.aud
    end

    test "create and verify refresh token" do
      opts = common_opts()
      {:ok, token, original} = Jwt.create_refresh_token(@test_did, opts)
      {:ok, verified} = Jwt.verify_refresh_token(token, opts)

      assert verified.did == original.did
      assert verified.scope == original.scope
    end
  end
end
