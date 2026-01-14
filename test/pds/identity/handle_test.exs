defmodule Pds.Identity.HandleTest do
  use ExUnit.Case, async: true
  doctest Pds.Identity.Handle

  alias Pds.Identity.Handle

  describe "valid?/1" do
    test "accepts valid handles" do
      assert Handle.valid?("alice.bsky.social")
      assert Handle.valid?("user.example.com")
      assert Handle.valid?("a.b.c")
      assert Handle.valid?("test-user.example.com")
      assert Handle.valid?("user123.example.com")
    end

    test "rejects single-label handles" do
      refute Handle.valid?("example")
      refute Handle.valid?("localhost")
    end

    test "rejects empty handles" do
      refute Handle.valid?("")
    end

    test "rejects handles with reserved TLDs" do
      refute Handle.valid?("user.localhost")
      refute Handle.valid?("user.local")
      refute Handle.valid?("user.test")
      refute Handle.valid?("user.invalid")
      refute Handle.valid?("user.onion")
    end

    test "rejects handles with invalid characters" do
      refute Handle.valid?("user_.example.com")
      refute Handle.valid?("-user.example.com")
      refute Handle.valid?("user-.example.com")
      refute Handle.valid?("user..example.com")
    end

    test "rejects non-string inputs" do
      refute Handle.valid?(nil)
      refute Handle.valid?(123)
      refute Handle.valid?([])
    end

    test "rejects overly long handles" do
      long_handle = String.duplicate("a", 250) <> ".com"
      refute Handle.valid?(long_handle)
    end

    test "rejects handles with overly long labels" do
      long_label = String.duplicate("a", 64)
      refute Handle.valid?("#{long_label}.example.com")
    end
  end

  describe "validate/1" do
    test "returns :ok for valid handles" do
      assert :ok = Handle.validate("alice.bsky.social")
    end

    test "returns error with reason for invalid handles" do
      assert {:error, :too_few_labels} = Handle.validate("single")
      assert {:error, :empty} = Handle.validate("")
      assert {:error, :reserved_tld} = Handle.validate("user.localhost")
      assert {:error, :empty_label} = Handle.validate("user..com")
    end
  end

  describe "normalize/1" do
    test "converts to lowercase" do
      assert "alice.bsky.social" = Handle.normalize("Alice.Bsky.Social")
      assert "alice.bsky.social" = Handle.normalize("ALICE.BSKY.SOCIAL")
    end

    test "preserves already lowercase handles" do
      assert "alice.bsky.social" = Handle.normalize("alice.bsky.social")
    end
  end

  describe "equivalent?/2" do
    test "returns true for case-different but equal handles" do
      assert Handle.equivalent?("alice.bsky.social", "Alice.Bsky.Social")
      assert Handle.equivalent?("alice.bsky.social", "ALICE.BSKY.SOCIAL")
    end

    test "returns false for different handles" do
      refute Handle.equivalent?("alice.bsky.social", "bob.bsky.social")
    end
  end

  describe "tld/1" do
    test "extracts the TLD" do
      assert "social" = Handle.tld("alice.bsky.social")
      assert "com" = Handle.tld("example.com")
      assert "io" = Handle.tld("test.example.io")
    end
  end

  describe "dns_txt_record/1" do
    test "generates correct TXT record name" do
      assert "_atproto.alice.bsky.social" = Handle.dns_txt_record("alice.bsky.social")
      assert "_atproto.example.com" = Handle.dns_txt_record("example.com")
    end
  end

  describe "well_known_url/1" do
    test "generates correct HTTPS URL" do
      assert "https://alice.bsky.social/.well-known/atproto-did" =
               Handle.well_known_url("alice.bsky.social")

      assert "https://example.com/.well-known/atproto-did" =
               Handle.well_known_url("example.com")
    end
  end

  describe "parse_dns_txt/1" do
    test "parses valid did= format" do
      assert {:ok, "did:plc:z72i7hdynmk6r22z27h6tvur"} =
               Handle.parse_dns_txt("did=did:plc:z72i7hdynmk6r22z27h6tvur")
    end

    test "handles whitespace" do
      assert {:ok, "did:plc:z72i7hdynmk6r22z27h6tvur"} =
               Handle.parse_dns_txt("  did=did:plc:z72i7hdynmk6r22z27h6tvur  ")
    end

    test "parses did:web DIDs" do
      assert {:ok, "did:web:example.com"} =
               Handle.parse_dns_txt("did=did:web:example.com")
    end

    test "rejects invalid formats" do
      assert {:error, :invalid_format} = Handle.parse_dns_txt("invalid")
      assert {:error, :invalid_format} = Handle.parse_dns_txt("key=value")
      assert {:error, :invalid_format} = Handle.parse_dns_txt("did=")
    end

    test "rejects invalid DIDs" do
      assert {:error, :invalid_did} = Handle.parse_dns_txt("did=notadid")
    end
  end

  describe "from_at_uri/1" do
    test "extracts handle from at:// URI" do
      assert {:ok, "alice.bsky.social"} = Handle.from_at_uri("at://alice.bsky.social")
    end

    test "extracts handle from at:// URI with path" do
      assert {:ok, "alice.bsky.social"} =
               Handle.from_at_uri("at://alice.bsky.social/app.bsky.feed.post/123")
    end

    test "extracts DID from at:// URI" do
      assert {:ok, "did:plc:z72i7hdynmk6r22z27h6tvur"} =
               Handle.from_at_uri("at://did:plc:z72i7hdynmk6r22z27h6tvur")
    end

    test "rejects non-at:// URIs" do
      assert {:error, :not_at_uri} = Handle.from_at_uri("https://example.com")
      assert {:error, :not_at_uri} = Handle.from_at_uri("example.com")
    end
  end

  describe "to_at_uri/1" do
    test "constructs at:// URI" do
      assert "at://alice.bsky.social" = Handle.to_at_uri("alice.bsky.social")
    end
  end
end
