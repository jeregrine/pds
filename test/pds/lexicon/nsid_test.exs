defmodule Pds.Lexicon.NsidTest do
  use ExUnit.Case, async: true
  doctest Pds.Lexicon.Nsid

  alias Pds.Lexicon.Nsid

  describe "parse/1" do
    test "parses valid NSID" do
      assert {:ok, parsed} = Nsid.parse("com.atproto.repo.getRecord")
      assert parsed.authority == "com.atproto"
      assert parsed.name == "repo.getRecord"
    end

    test "parses Bluesky NSIDs" do
      assert {:ok, parsed} = Nsid.parse("app.bsky.feed.post")
      assert parsed.authority == "app.bsky"
      assert parsed.name == "feed.post"

      assert {:ok, parsed} = Nsid.parse("app.bsky.actor.profile")
      assert parsed.authority == "app.bsky"
      assert parsed.name == "actor.profile"
    end

    test "parses AT Protocol NSIDs" do
      assert {:ok, _} = Nsid.parse("com.atproto.server.createSession")
      assert {:ok, _} = Nsid.parse("com.atproto.sync.subscribeRepos")
      assert {:ok, _} = Nsid.parse("com.atproto.identity.resolveHandle")
    end

    test "rejects too few segments" do
      assert {:error, :too_few_segments} = Nsid.parse("com")
      assert {:error, :too_few_segments} = Nsid.parse("com.atproto")
    end

    test "rejects empty string" do
      assert {:error, :empty} = Nsid.parse("")
    end

    test "rejects non-string input" do
      assert {:error, :not_a_string} = Nsid.parse(nil)
      assert {:error, :not_a_string} = Nsid.parse(123)
    end

    test "rejects invalid segments" do
      # Empty segment
      assert {:error, :invalid_segment} = Nsid.parse("com..repo.get")
      # Name segment starting with number (authority can start with number, name cannot)
      assert {:error, :invalid_segment} = Nsid.parse("com.atproto.123method.get")
    end
  end

  describe "valid?/1" do
    test "returns true for valid NSIDs" do
      assert Nsid.valid?("com.atproto.repo.getRecord")
      assert Nsid.valid?("app.bsky.feed.post")
      assert Nsid.valid?("io.example.service.method")
    end

    test "returns false for invalid NSIDs" do
      refute Nsid.valid?("invalid")
      refute Nsid.valid?("")
      refute Nsid.valid?("com.atproto")
      refute Nsid.valid?(nil)
    end
  end

  describe "create/2" do
    test "creates valid NSID from parts" do
      assert {:ok, "com.atproto.repo.getRecord"} =
               Nsid.create("com.atproto", "repo.getRecord")
    end

    test "rejects invalid combinations" do
      # Would result in too few segments
      assert {:error, _} = Nsid.create("com", "get")
    end
  end

  describe "authority/1" do
    test "extracts authority from NSID" do
      assert {:ok, "com.atproto"} = Nsid.authority("com.atproto.repo.getRecord")
      assert {:ok, "app.bsky"} = Nsid.authority("app.bsky.feed.post")
    end

    test "returns error for invalid NSID" do
      assert {:error, _} = Nsid.authority("invalid")
    end
  end

  describe "name/1" do
    test "extracts name from NSID" do
      assert {:ok, "repo.getRecord"} = Nsid.name("com.atproto.repo.getRecord")
      assert {:ok, "feed.post"} = Nsid.name("app.bsky.feed.post")
    end

    test "returns error for invalid NSID" do
      assert {:error, _} = Nsid.name("invalid")
    end
  end

  describe "under_authority?/2" do
    test "returns true when NSID is under authority" do
      assert Nsid.under_authority?("com.atproto.repo.getRecord", "com.atproto")
      assert Nsid.under_authority?("app.bsky.feed.post", "app.bsky")
    end

    test "returns false when NSID is not under authority" do
      refute Nsid.under_authority?("app.bsky.feed.post", "com.atproto")
      refute Nsid.under_authority?("com.atproto.repo.getRecord", "app.bsky")
    end

    test "returns false for invalid NSID" do
      refute Nsid.under_authority?("invalid", "com.atproto")
    end
  end

  describe "segments/1" do
    test "returns all segments" do
      assert {:ok, ["com", "atproto", "repo", "getRecord"]} =
               Nsid.segments("com.atproto.repo.getRecord")

      assert {:ok, ["app", "bsky", "feed", "post"]} =
               Nsid.segments("app.bsky.feed.post")
    end

    test "returns error for invalid NSID" do
      assert {:error, _} = Nsid.segments("invalid")
    end
  end

  describe "normalize/1" do
    test "converts to lowercase" do
      assert "com.atproto.repo.getrecord" =
               Nsid.normalize("com.atproto.repo.GetRecord")
    end
  end

  describe "domain_to_authority/1" do
    test "reverses domain to authority format" do
      assert "com.atproto" = Nsid.domain_to_authority("atproto.com")
      assert "app.bsky.feed" = Nsid.domain_to_authority("feed.bsky.app")
      assert "social.bsky" = Nsid.domain_to_authority("bsky.social")
    end
  end

  describe "authority_to_domain/1" do
    test "reverses authority to domain format" do
      assert "atproto.com" = Nsid.authority_to_domain("com.atproto")
      assert "feed.bsky.app" = Nsid.authority_to_domain("app.bsky.feed")
    end
  end

  describe "real-world NSIDs" do
    test "all standard com.atproto NSIDs are valid" do
      nsids = [
        "com.atproto.server.describeServer",
        "com.atproto.server.createSession",
        "com.atproto.server.refreshSession",
        "com.atproto.server.deleteSession",
        "com.atproto.server.getSession",
        "com.atproto.repo.describeRepo",
        "com.atproto.repo.getRecord",
        "com.atproto.repo.listRecords",
        "com.atproto.repo.createRecord",
        "com.atproto.repo.putRecord",
        "com.atproto.repo.deleteRecord",
        "com.atproto.repo.uploadBlob",
        "com.atproto.sync.getRepo",
        "com.atproto.sync.getBlob",
        "com.atproto.sync.subscribeRepos",
        "com.atproto.identity.resolveHandle"
      ]

      for nsid <- nsids do
        assert Nsid.valid?(nsid), "Expected #{nsid} to be valid"
        assert {:ok, parsed} = Nsid.parse(nsid)
        assert parsed.authority == "com.atproto"
      end
    end

    test "all standard app.bsky NSIDs are valid" do
      nsids = [
        "app.bsky.feed.post",
        "app.bsky.feed.like",
        "app.bsky.feed.repost",
        "app.bsky.actor.profile",
        "app.bsky.graph.follow",
        "app.bsky.graph.block"
      ]

      for nsid <- nsids do
        assert Nsid.valid?(nsid), "Expected #{nsid} to be valid"
        assert {:ok, parsed} = Nsid.parse(nsid)
        assert parsed.authority == "app.bsky"
      end
    end
  end
end
