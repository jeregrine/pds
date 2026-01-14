defmodule Pds.Auth.SessionTest do
  use ExUnit.Case, async: true

  alias Pds.Auth.Session
  alias Pds.Auth.Jwt

  @test_did "did:plc:testuser123"
  @test_iss "did:web:test.pds.example"
  @test_aud "https://test.pds.example"
  @test_secret "test-secret-for-sessions"

  defp jwt_opts do
    [iss: @test_iss, aud: @test_aud, secret: @test_secret]
  end

  defp start_store(_context) do
    {:ok, store} = Session.start_link(name: nil)

    on_exit(fn ->
      if Process.alive?(store), do: Session.stop(store)
    end)

    %{store: store}
  end

  describe "start_link/1" do
    test "starts the session store" do
      {:ok, store} = Session.start_link(name: nil)
      assert Process.alive?(store)
      Session.stop(store)
    end

    test "can register with a custom name" do
      {:ok, _store} = Session.start_link(name: :test_session_store)
      assert Process.whereis(:test_session_store) != nil
      Session.stop(:test_session_store)
    end
  end

  describe "create/3" do
    setup [:start_store]

    test "creates a session from refresh token claims", %{store: store} do
      {:ok, _token, claims} = Jwt.create_refresh_token(@test_did, jwt_opts())

      assert {:ok, session} = Session.create(store, @test_did, claims)
      assert session.did == @test_did
      assert session.jti == claims.jti
      assert session.expires_at == claims.exp
      assert is_integer(session.created_at)
      assert is_integer(session.last_used_at)
    end
  end

  describe "get/2" do
    setup [:start_store]

    test "retrieves existing session", %{store: store} do
      {:ok, _token, claims} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, created} = Session.create(store, @test_did, claims)

      assert {:ok, session} = Session.get(store, claims.jti)
      assert session.jti == created.jti
      assert session.did == created.did
    end

    test "returns error for non-existent session", %{store: store} do
      assert {:error, :not_found} = Session.get(store, "non-existent-jti")
    end
  end

  describe "get_by_did/2" do
    setup [:start_store]

    test "returns all sessions for a DID", %{store: store} do
      {:ok, _token1, claims1} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, _token2, claims2} = Jwt.create_refresh_token(@test_did, jwt_opts())

      {:ok, _} = Session.create(store, @test_did, claims1)
      {:ok, _} = Session.create(store, @test_did, claims2)

      sessions = Session.get_by_did(store, @test_did)
      assert length(sessions) == 2

      jtis = Enum.map(sessions, & &1.jti)
      assert claims1.jti in jtis
      assert claims2.jti in jtis
    end

    test "returns empty list for unknown DID", %{store: store} do
      sessions = Session.get_by_did(store, "did:plc:unknown")
      assert sessions == []
    end
  end

  describe "touch/2" do
    setup [:start_store]

    test "updates last_used_at timestamp", %{store: store} do
      {:ok, _token, claims} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, session} = Session.create(store, @test_did, claims)
      original_last_used = session.last_used_at

      # Small delay to ensure timestamp changes
      Process.sleep(10)

      assert :ok = Session.touch(store, claims.jti)

      {:ok, updated} = Session.get(store, claims.jti)
      assert updated.last_used_at >= original_last_used
    end

    test "returns error for non-existent session", %{store: store} do
      assert {:error, :not_found} = Session.touch(store, "non-existent-jti")
    end
  end

  describe "rotate/4" do
    setup [:start_store]

    test "rotates session with new refresh token", %{store: store} do
      {:ok, _token1, old_claims} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, old_session} = Session.create(store, @test_did, old_claims)

      {:ok, _token2, new_claims} = Jwt.create_refresh_token(@test_did, jwt_opts())

      assert {:ok, new_session} =
               Session.rotate(store, old_claims.jti, @test_did, new_claims)

      # New session should have new JTI
      assert new_session.jti == new_claims.jti
      assert new_session.did == @test_did

      # Should preserve original created_at
      assert new_session.created_at == old_session.created_at

      # Old session should be gone
      assert {:error, :not_found} = Session.get(store, old_claims.jti)

      # New session should exist
      assert {:ok, _} = Session.get(store, new_claims.jti)
    end

    test "returns error for non-existent old session", %{store: store} do
      {:ok, _token, new_claims} = Jwt.create_refresh_token(@test_did, jwt_opts())

      assert {:error, :not_found} =
               Session.rotate(store, "non-existent", @test_did, new_claims)
    end
  end

  describe "delete/2" do
    setup [:start_store]

    test "deletes existing session", %{store: store} do
      {:ok, _token, claims} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, _} = Session.create(store, @test_did, claims)

      assert :ok = Session.delete(store, claims.jti)
      assert {:error, :not_found} = Session.get(store, claims.jti)
    end

    test "succeeds for non-existent session", %{store: store} do
      assert :ok = Session.delete(store, "non-existent-jti")
    end
  end

  describe "delete_all/2" do
    setup [:start_store]

    test "deletes all sessions for a DID", %{store: store} do
      {:ok, _token1, claims1} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, _token2, claims2} = Jwt.create_refresh_token(@test_did, jwt_opts())

      {:ok, _} = Session.create(store, @test_did, claims1)
      {:ok, _} = Session.create(store, @test_did, claims2)

      assert :ok = Session.delete_all(store, @test_did)

      assert Session.get_by_did(store, @test_did) == []
      assert {:error, :not_found} = Session.get(store, claims1.jti)
      assert {:error, :not_found} = Session.get(store, claims2.jti)
    end

    test "doesn't affect other DIDs", %{store: store} do
      other_did = "did:plc:otheruser456"

      {:ok, _token1, claims1} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, _token2, claims2} = Jwt.create_refresh_token(other_did, jwt_opts())

      {:ok, _} = Session.create(store, @test_did, claims1)
      {:ok, _} = Session.create(store, other_did, claims2)

      assert :ok = Session.delete_all(store, @test_did)

      assert {:error, :not_found} = Session.get(store, claims1.jti)
      assert {:ok, _} = Session.get(store, claims2.jti)
    end
  end

  describe "valid?/2" do
    setup [:start_store]

    test "returns true for valid session", %{store: store} do
      {:ok, _token, claims} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, _} = Session.create(store, @test_did, claims)

      assert Session.valid?(store, claims.jti)
    end

    test "returns false for non-existent session", %{store: store} do
      refute Session.valid?(store, "non-existent-jti")
    end

    test "returns false for expired session", %{store: store} do
      # Create token that's already expired
      opts = jwt_opts() ++ [ttl: -1]
      {:ok, _token, claims} = Jwt.create_refresh_token(@test_did, opts)
      {:ok, _} = Session.create(store, @test_did, claims)

      refute Session.valid?(store, claims.jti)
    end
  end

  describe "expired?/1" do
    test "returns false for non-expired session" do
      future = System.system_time(:second) + 3600

      session = %{
        did: @test_did,
        jti: "test-jti",
        created_at: 0,
        last_used_at: 0,
        expires_at: future
      }

      refute Session.expired?(session)
    end

    test "returns true for expired session" do
      past = System.system_time(:second) - 3600

      session = %{
        did: @test_did,
        jti: "test-jti",
        created_at: 0,
        last_used_at: 0,
        expires_at: past
      }

      assert Session.expired?(session)
    end
  end

  describe "cleanup_expired/1" do
    setup [:start_store]

    test "removes expired sessions", %{store: store} do
      # Create one valid and one expired session
      {:ok, _token1, valid_claims} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, _} = Session.create(store, @test_did, valid_claims)

      opts = jwt_opts() ++ [ttl: -1]
      {:ok, _token2, expired_claims} = Jwt.create_refresh_token(@test_did, opts)
      {:ok, _} = Session.create(store, @test_did, expired_claims)

      assert {:ok, count} = Session.cleanup_expired(store)
      assert count == 1

      # Valid session still exists
      assert {:ok, _} = Session.get(store, valid_claims.jti)

      # Expired session is gone
      assert {:error, :not_found} = Session.get(store, expired_claims.jti)
    end

    test "returns 0 when no expired sessions", %{store: store} do
      {:ok, _token, claims} = Jwt.create_refresh_token(@test_did, jwt_opts())
      {:ok, _} = Session.create(store, @test_did, claims)

      assert {:ok, 0} = Session.cleanup_expired(store)
    end
  end
end
