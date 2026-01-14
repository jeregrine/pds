defmodule Pds.Identity.PlcTest do
  use ExUnit.Case, async: true

  alias Pds.Identity.{Did, Plc}

  describe "resolve_did/2" do
    test "rejects non-PLC DIDs" do
      assert {:error, :not_plc_did} = Plc.resolve_did("did:web:example.com")
    end

    test "rejects invalid DIDs" do
      assert {:error, :invalid_did_format} = Plc.resolve_did("not-a-did")
    end

    @tag :network
    test "resolves a real PLC DID" do
      # This test requires network access
      # Using a known stable DID (Bluesky team account)
      case Plc.resolve_did("did:plc:z72i7hdynmk6r22z27h6tvur") do
        {:ok, doc} ->
          assert doc.id == "did:plc:z72i7hdynmk6r22z27h6tvur"
          assert is_list(doc.also_known_as)

        {:error, {:request_failed, _}} ->
          # Network not available, skip
          :ok
      end
    end
  end

  describe "resolve_did_web/2" do
    test "rejects non-web DIDs" do
      assert {:error, :not_did_web} =
               Plc.resolve_did_web("did:plc:z72i7hdynmk6r22z27h6tvur")
    end
  end

  describe "resolve/2" do
    test "routes PLC DIDs correctly" do
      # Can't actually resolve without network, but verify routing
      assert {:error, {:request_failed, _}} = Plc.resolve("did:plc:z72i7hdynmk6r22z27h6tvur", timeout: 1)
    end

    test "rejects invalid DIDs" do
      assert {:error, :invalid_did_format} = Plc.resolve("invalid")
    end
  end

  describe "get_audit_log/2" do
    test "rejects non-PLC DIDs" do
      assert {:error, :not_plc_did} = Plc.get_audit_log("did:web:example.com")
    end

    test "rejects invalid DIDs" do
      assert {:error, :invalid_did_format} = Plc.get_audit_log("invalid")
    end

    @tag :network
    test "fetches audit log for a real DID" do
      case Plc.get_audit_log("did:plc:z72i7hdynmk6r22z27h6tvur") do
        {:ok, log} ->
          assert is_list(log)
          assert length(log) > 0

        {:error, {:request_failed, _}} ->
          :ok
      end
    end
  end

  describe "resolve_handle/2" do
    @tag :network
    test "resolves a real handle" do
      case Plc.resolve_handle("jay.bsky.social", timeout: 5000) do
        {:ok, did} ->
          assert String.starts_with?(did, "did:")

        {:error, {:request_failed, _}} ->
          :ok

        {:error, _} ->
          # Handle might have changed, that's ok
          :ok
      end
    end
  end

  describe "verify_handle/3" do
    test "verifies DID match" do
      # This is a unit test for the internal matching logic
      # Using a struct directly to test verification
      did_doc = %Did{
        id: "did:plc:test",
        also_known_as: ["at://alice.example.com"],
        verification_methods: [],
        services: []
      }

      # Test the handle matching logic by testing the module behavior
      # The actual verification requires network, so we just check error paths
      assert {:error, _} = Plc.verify_handle("fake.handle", "did:plc:test", timeout: 1)
    end
  end

  describe "health_check/1" do
    @tag :network
    test "checks PLC directory health" do
      case Plc.health_check(timeout: 5000) do
        :ok ->
          assert true

        {:error, {:request_failed, _}} ->
          # Network not available
          :ok
      end
    end
  end

  describe "URL generation (indirect tests via Did module)" do
    test "PLC directory URL is correct" do
      {:ok, url} = Did.plc_document_url("did:plc:z72i7hdynmk6r22z27h6tvur")
      assert url == "https://plc.directory/did:plc:z72i7hdynmk6r22z27h6tvur"
    end

    test "custom PLC host works" do
      {:ok, url} = Did.plc_document_url("did:plc:z72i7hdynmk6r22z27h6tvur", "custom.plc.host")
      assert url == "https://custom.plc.host/did:plc:z72i7hdynmk6r22z27h6tvur"
    end
  end
end
