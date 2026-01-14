defmodule Pds.Identity.DidTest do
  use ExUnit.Case, async: true
  doctest Pds.Identity.Did

  alias Pds.Identity.Did

  describe "parse/1" do
    test "parses valid did:plc" do
      assert {:ok, :plc, "z72i7hdynmk6r22z27h6tvur"} =
               Did.parse("did:plc:z72i7hdynmk6r22z27h6tvur")
    end

    test "parses valid did:web" do
      assert {:ok, :web, "example.com"} = Did.parse("did:web:example.com")
      assert {:ok, :web, "bsky.social"} = Did.parse("did:web:bsky.social")
    end

    test "parses did:web with path" do
      assert {:ok, :web, "example.com:user:alice"} =
               Did.parse("did:web:example.com:user:alice")
    end

    test "rejects invalid did:plc format" do
      # Too short
      assert {:error, :invalid_did_format} = Did.parse("did:plc:abc")
      # Invalid characters
      assert {:error, :invalid_did_format} = Did.parse("did:plc:ABC123456789012345678901")
    end

    test "rejects unknown method" do
      assert {:error, :invalid_did_format} = Did.parse("did:unknown:identifier")
    end

    test "rejects non-DID strings" do
      assert {:error, :invalid_did_format} = Did.parse("not a did")
      assert {:error, :invalid_did_format} = Did.parse("")
    end
  end

  describe "valid?/1" do
    test "returns true for valid DIDs" do
      assert Did.valid?("did:plc:z72i7hdynmk6r22z27h6tvur")
      assert Did.valid?("did:web:example.com")
    end

    test "returns false for invalid DIDs" do
      refute Did.valid?("not a did")
      refute Did.valid?("did:plc:short")
      refute Did.valid?(nil)
      refute Did.valid?(123)
    end
  end

  describe "method/1" do
    test "returns method for valid DIDs" do
      assert {:ok, :plc} = Did.method("did:plc:z72i7hdynmk6r22z27h6tvur")
      assert {:ok, :web} = Did.method("did:web:example.com")
    end

    test "returns error for invalid DIDs" do
      assert {:error, _} = Did.method("invalid")
    end
  end

  describe "from_document/1" do
    test "parses minimal DID document" do
      doc = %{
        "id" => "did:plc:z72i7hdynmk6r22z27h6tvur",
        "alsoKnownAs" => [],
        "verificationMethod" => [],
        "service" => []
      }

      assert {:ok, parsed} = Did.from_document(doc)
      assert parsed.id == "did:plc:z72i7hdynmk6r22z27h6tvur"
      assert parsed.also_known_as == []
      assert parsed.verification_methods == []
      assert parsed.services == []
    end

    test "parses full DID document" do
      doc = %{
        "id" => "did:plc:z72i7hdynmk6r22z27h6tvur",
        "alsoKnownAs" => ["at://jay.bsky.social"],
        "verificationMethod" => [
          %{
            "id" => "did:plc:z72i7hdynmk6r22z27h6tvur#atproto",
            "type" => "Multikey",
            "controller" => "did:plc:z72i7hdynmk6r22z27h6tvur",
            "publicKeyMultibase" => "zQ3shXjHeiBuRCKmM36cuYnm7YEMzhGnCmCyW92sRJ9pribSF"
          }
        ],
        "service" => [
          %{
            "id" => "#atproto_pds",
            "type" => "AtprotoPersonalDataServer",
            "serviceEndpoint" => "https://bsky.social"
          }
        ]
      }

      assert {:ok, parsed} = Did.from_document(doc)
      assert parsed.id == "did:plc:z72i7hdynmk6r22z27h6tvur"
      assert parsed.also_known_as == ["at://jay.bsky.social"]
      assert length(parsed.verification_methods) == 1
      assert length(parsed.services) == 1
    end

    test "returns error for missing id" do
      doc = %{"alsoKnownAs" => []}
      assert {:error, {:missing_field, "id"}} = Did.from_document(doc)
    end

    test "returns error for invalid id" do
      doc = %{"id" => "not a did"}
      assert {:error, :invalid_did} = Did.from_document(doc)
    end

    test "returns error for non-map input" do
      assert {:error, :invalid_document} = Did.from_document("not a map")
      assert {:error, :invalid_document} = Did.from_document(nil)
    end
  end

  describe "get_handle/1" do
    test "extracts handle from alsoKnownAs" do
      did_doc = %Did{
        id: "did:plc:test",
        also_known_as: ["at://alice.example.com", "https://other.example.com"],
        verification_methods: [],
        services: []
      }

      assert {:ok, "alice.example.com"} = Did.get_handle(did_doc)
    end

    test "returns error when no at:// URI" do
      did_doc = %Did{
        id: "did:plc:test",
        also_known_as: ["https://example.com"],
        verification_methods: [],
        services: []
      }

      assert {:error, :no_handle} = Did.get_handle(did_doc)
    end

    test "returns error when alsoKnownAs is empty" do
      did_doc = %Did{
        id: "did:plc:test",
        also_known_as: [],
        verification_methods: [],
        services: []
      }

      assert {:error, :no_handle} = Did.get_handle(did_doc)
    end
  end

  describe "get_pds_endpoint/1" do
    test "extracts PDS endpoint from services" do
      did_doc = %Did{
        id: "did:plc:test",
        also_known_as: [],
        verification_methods: [],
        services: [
          %{
            id: "#atproto_pds",
            type: "AtprotoPersonalDataServer",
            service_endpoint: "https://pds.example.com"
          }
        ]
      }

      assert {:ok, "https://pds.example.com"} = Did.get_pds_endpoint(did_doc)
    end

    test "returns error when no PDS service" do
      did_doc = %Did{
        id: "did:plc:test",
        also_known_as: [],
        verification_methods: [],
        services: [
          %{
            id: "#other",
            type: "OtherService",
            service_endpoint: "https://other.example.com"
          }
        ]
      }

      assert {:error, :no_pds_service} = Did.get_pds_endpoint(did_doc)
    end
  end

  describe "web_document_url/1" do
    test "generates URL for simple domain" do
      assert {:ok, "https://example.com/.well-known/did.json"} =
               Did.web_document_url("did:web:example.com")
    end

    test "generates URL for domain with path" do
      assert {:ok, "https://example.com/user/alice/did.json"} =
               Did.web_document_url("did:web:example.com:user:alice")
    end

    test "returns error for did:plc" do
      assert {:error, :not_did_web} =
               Did.web_document_url("did:plc:z72i7hdynmk6r22z27h6tvur")
    end
  end

  describe "plc_document_url/1" do
    test "generates URL with default host" do
      assert {:ok, "https://plc.directory/did:plc:z72i7hdynmk6r22z27h6tvur"} =
               Did.plc_document_url("did:plc:z72i7hdynmk6r22z27h6tvur")
    end

    test "generates URL with custom host" do
      assert {:ok, "https://custom.plc.example/did:plc:z72i7hdynmk6r22z27h6tvur"} =
               Did.plc_document_url("did:plc:z72i7hdynmk6r22z27h6tvur", "custom.plc.example")
    end

    test "returns error for did:web" do
      assert {:error, :not_did_plc} = Did.plc_document_url("did:web:example.com")
    end
  end

  describe "document_url/2" do
    test "routes to correct URL generator" do
      assert {:ok, "https://plc.directory/did:plc:z72i7hdynmk6r22z27h6tvur"} =
               Did.document_url("did:plc:z72i7hdynmk6r22z27h6tvur")

      assert {:ok, "https://example.com/.well-known/did.json"} =
               Did.document_url("did:web:example.com")
    end

    test "accepts custom PLC host" do
      assert {:ok, "https://custom.plc/did:plc:z72i7hdynmk6r22z27h6tvur"} =
               Did.document_url("did:plc:z72i7hdynmk6r22z27h6tvur", plc_host: "custom.plc")
    end
  end
end
