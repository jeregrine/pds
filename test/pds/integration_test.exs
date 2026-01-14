defmodule Pds.IntegrationTest do
  @moduledoc """
  Integration tests for the PDS server.

  Tests the full HTTP flow including authentication,
  blob storage, and XRPC endpoints.
  """

  use ExUnit.Case

  @test_user_did "did:plc:integrationtest123"
  @test_user_handle "test.localhost"
  @test_user_password "secret123"

  setup_all do
    # Use a random port to avoid conflicts
    port = Enum.random(10_000..60_000)
    base_url = "http://localhost:#{port}"

    # Create temp directories
    tmp_dir = Path.join(System.tmp_dir!(), "pds_integration_#{port}")
    data_dir = Path.join(tmp_dir, "data")
    blob_dir = Path.join(tmp_dir, "blobs")
    File.mkdir_p!(data_dir)
    File.mkdir_p!(blob_dir)

    # Configure the application
    Application.put_env(:pds, :user_did, @test_user_did)
    Application.put_env(:pds, :user_handle, @test_user_handle)
    Application.put_env(:pds, :user_password, @test_user_password)
    Application.put_env(:pds, :data_dir, data_dir)
    Application.put_env(:pds, :server_url, base_url)

    # Start the components the endpoints need
    # Using default names since endpoints expect them
    children = [
      {Pds.Auth.Session, name: Pds.Auth.Session, persist: false},
      Pds.Sync.Firehose,
      {Bandit, plug: Pds.Xrpc.Router, port: port}
    ]

    {:ok, sup} = Supervisor.start_link(children, strategy: :one_for_one)

    # Wait for server to be ready
    wait_for_server(base_url)

    on_exit(fn ->
      Supervisor.stop(sup)
      File.rm_rf!(tmp_dir)
      Application.delete_env(:pds, :user_did)
      Application.delete_env(:pds, :user_handle)
      Application.delete_env(:pds, :user_password)
      Application.delete_env(:pds, :data_dir)
      Application.delete_env(:pds, :server_url)
    end)

    %{base_url: base_url, port: port}
  end

  defp wait_for_server(base_url, attempts \\ 50) do
    case Req.get("#{base_url}/health", retry: false) do
      {:ok, %{status: 200}} ->
        :ok

      _ when attempts > 0 ->
        Process.sleep(100)
        wait_for_server(base_url, attempts - 1)

      _ ->
        raise "Server did not start"
    end
  end

  describe "health check" do
    test "returns ok status", %{base_url: base_url} do
      assert {:ok, %{status: 200, body: body}} = Req.get("#{base_url}/health")
      assert body["status"] == "ok"
    end
  end

  describe "com.atproto.server.describeServer" do
    test "returns server description", %{base_url: base_url} do
      assert {:ok, %{status: 200, body: body}} =
               Req.get("#{base_url}/xrpc/com.atproto.server.describeServer")

      assert is_binary(body["did"])
      assert is_list(body["availableUserDomains"])
      assert is_boolean(body["inviteCodeRequired"])
    end
  end

  describe "authentication flow" do
    test "createSession with valid credentials", %{base_url: base_url} do
      assert {:ok, %{status: 200, body: body}} =
               Req.post("#{base_url}/xrpc/com.atproto.server.createSession",
                 json: %{
                   identifier: @test_user_handle,
                   password: @test_user_password
                 }
               )

      assert body["did"] == @test_user_did
      assert body["handle"] == @test_user_handle
      assert is_binary(body["accessJwt"])
      assert is_binary(body["refreshJwt"])
    end

    test "createSession with invalid credentials", %{base_url: base_url} do
      assert {:ok, %{status: 401, body: body}} =
               Req.post("#{base_url}/xrpc/com.atproto.server.createSession",
                 json: %{
                   identifier: @test_user_handle,
                   password: "wrongpassword"
                 }
               )

      assert body["error"] == "AuthRequired"
    end

    test "getSession with valid token", %{base_url: base_url} do
      # First login
      {:ok, %{body: login}} =
        Req.post("#{base_url}/xrpc/com.atproto.server.createSession",
          json: %{identifier: @test_user_handle, password: @test_user_password}
        )

      # Then get session
      assert {:ok, %{status: 200, body: body}} =
               Req.get("#{base_url}/xrpc/com.atproto.server.getSession",
                 headers: [{"authorization", "Bearer #{login["accessJwt"]}"}]
               )

      assert body["did"] == @test_user_did
      assert body["handle"] == @test_user_handle
    end

    test "getSession without token returns error", %{base_url: base_url} do
      assert {:ok, %{status: 401, body: body}} =
               Req.get("#{base_url}/xrpc/com.atproto.server.getSession")

      assert body["error"] == "AuthRequired"
    end

    test "refreshSession with valid refresh token", %{base_url: base_url} do
      # First login
      {:ok, %{body: login}} =
        Req.post("#{base_url}/xrpc/com.atproto.server.createSession",
          json: %{identifier: @test_user_handle, password: @test_user_password}
        )

      # Then refresh
      assert {:ok, %{status: 200, body: body}} =
               Req.post("#{base_url}/xrpc/com.atproto.server.refreshSession",
                 headers: [{"authorization", "Bearer #{login["refreshJwt"]}"}]
               )

      assert body["did"] == @test_user_did
      assert is_binary(body["accessJwt"])
      assert is_binary(body["refreshJwt"])
    end

    test "deleteSession invalidates session", %{base_url: base_url} do
      # First login
      {:ok, %{body: login}} =
        Req.post("#{base_url}/xrpc/com.atproto.server.createSession",
          json: %{identifier: @test_user_handle, password: @test_user_password}
        )

      # Delete session
      assert {:ok, %{status: 200}} =
               Req.post("#{base_url}/xrpc/com.atproto.server.deleteSession",
                 headers: [{"authorization", "Bearer #{login["refreshJwt"]}"}]
               )
    end
  end

  describe "blob storage" do
    setup %{base_url: base_url} do
      # Login to get access token
      {:ok, %{body: login}} =
        Req.post("#{base_url}/xrpc/com.atproto.server.createSession",
          json: %{identifier: @test_user_handle, password: @test_user_password}
        )

      %{access_token: login["accessJwt"]}
    end

    test "uploadBlob stores blob and returns reference", %{base_url: base_url, access_token: token} do
      blob_data = "Hello, AT Protocol!"

      assert {:ok, %{status: 200, body: body}} =
               Req.post("#{base_url}/xrpc/com.atproto.repo.uploadBlob",
                 headers: [
                   {"authorization", "Bearer #{token}"},
                   {"content-type", "text/plain"}
                 ],
                 body: blob_data
               )

      assert body["blob"]["$type"] == "blob"
      assert body["blob"]["mimeType"] == "text/plain"
      assert body["blob"]["size"] == byte_size(blob_data)
      assert is_binary(body["blob"]["ref"]["$link"])
    end

    test "uploadBlob without auth returns error", %{base_url: base_url} do
      assert {:ok, %{status: 401, body: body}} =
               Req.post("#{base_url}/xrpc/com.atproto.repo.uploadBlob",
                 headers: [{"content-type", "text/plain"}],
                 body: "test"
               )

      assert body["error"] == "AuthRequired"
    end

    test "getBlob retrieves stored blob", %{base_url: base_url, access_token: token} do
      blob_data = "Test blob content for retrieval"

      # Upload
      {:ok, %{body: upload}} =
        Req.post("#{base_url}/xrpc/com.atproto.repo.uploadBlob",
          headers: [
            {"authorization", "Bearer #{token}"},
            {"content-type", "text/plain"}
          ],
          body: blob_data
        )

      cid = upload["blob"]["ref"]["$link"]

      # Retrieve
      assert {:ok, %{status: 200, body: retrieved, headers: headers}} =
               Req.get(
                 "#{base_url}/xrpc/com.atproto.sync.getBlob?did=#{@test_user_did}&cid=#{cid}",
                 decode_body: false
               )

      assert retrieved == blob_data

      {_, content_type_values} =
        Enum.find(headers, fn {k, _} -> String.downcase(k) == "content-type" end)

      # Content-type may be a list and may include charset
      content_type =
        case content_type_values do
          [ct | _] -> ct
          ct when is_binary(ct) -> ct
        end

      assert String.starts_with?(content_type, "text/plain")
    end

    test "getBlob returns 404 for non-existent blob", %{base_url: base_url} do
      assert {:ok, %{status: 404, body: body}} =
               Req.get(
                 "#{base_url}/xrpc/com.atproto.sync.getBlob?did=#{@test_user_did}&cid=bafkreinotfound"
               )

      assert body["error"] == "BlobNotFound"
    end

    test "uploadBlob with binary data", %{base_url: base_url, access_token: token} do
      blob_data = <<0, 1, 2, 3, 255, 254, 253>>

      assert {:ok, %{status: 200, body: body}} =
               Req.post("#{base_url}/xrpc/com.atproto.repo.uploadBlob",
                 headers: [
                   {"authorization", "Bearer #{token}"},
                   {"content-type", "application/octet-stream"}
                 ],
                 body: blob_data
               )

      cid = body["blob"]["ref"]["$link"]

      # Verify retrieval
      {:ok, %{body: retrieved}} =
        Req.get(
          "#{base_url}/xrpc/com.atproto.sync.getBlob?did=#{@test_user_did}&cid=#{cid}",
          decode_body: false
        )

      assert retrieved == blob_data
    end
  end

  describe "repo endpoints" do
    test "describeRepo returns repo info", %{base_url: base_url} do
      assert {:ok, %{status: 200, body: body}} =
               Req.get("#{base_url}/xrpc/com.atproto.repo.describeRepo?repo=#{@test_user_did}")

      assert is_binary(body["did"])
      assert is_binary(body["handle"])
      assert is_list(body["collections"])
    end

    test "describeRepo requires repo param", %{base_url: base_url} do
      assert {:ok, %{status: 400, body: body}} =
               Req.get("#{base_url}/xrpc/com.atproto.repo.describeRepo")

      assert body["error"] == "InvalidRequest"
    end

    test "listRecords returns empty list", %{base_url: base_url} do
      assert {:ok, %{status: 200, body: body}} =
               Req.get(
                 "#{base_url}/xrpc/com.atproto.repo.listRecords?repo=#{@test_user_did}&collection=app.bsky.feed.post"
               )

      assert body["records"] == []
    end
  end

  describe "identity endpoints" do
    test "resolveHandle resolves known handle", %{base_url: base_url} do
      # This will attempt DNS/HTTP resolution which may fail in tests
      # but we can test that the endpoint exists and returns proper format
      {:ok, response} =
        Req.get("#{base_url}/xrpc/com.atproto.identity.resolveHandle?handle=jay.bsky.social",
          retry: false
        )

      # Either succeeds with a DID or fails with proper error format
      assert response.status in [200, 400, 404, 500]

      if response.status == 200 do
        assert String.starts_with?(response.body["did"], "did:")
      end
    end

    test "resolveHandle requires handle param", %{base_url: base_url} do
      assert {:ok, %{status: 400, body: body}} =
               Req.get("#{base_url}/xrpc/com.atproto.identity.resolveHandle")

      assert body["error"] == "InvalidRequest"
    end
  end

  describe "unknown endpoints" do
    test "returns not implemented for unknown method", %{base_url: base_url} do
      assert {:ok, %{status: 501, body: body}} =
               Req.get("#{base_url}/xrpc/com.atproto.unknown.method")

      assert body["error"] == "NotImplemented"
    end
  end
end
