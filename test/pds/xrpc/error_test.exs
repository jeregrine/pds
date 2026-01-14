defmodule Pds.Xrpc.ErrorTest do
  use ExUnit.Case, async: true
  doctest Pds.Xrpc.Error

  alias Pds.Xrpc.Error

  describe "new/2" do
    test "creates error from atom" do
      error = Error.new(:invalid_request, "Test message")
      assert error.error == "InvalidRequest"
      assert error.message == "Test message"
    end

    test "creates error from string" do
      error = Error.new("CustomError", "Test message")
      assert error.error == "CustomError"
      assert error.message == "Test message"
    end

    test "converts snake_case atoms to PascalCase" do
      assert Error.new(:not_found, "msg").error == "NotFound"
      assert Error.new(:internal_server_error, "msg").error == "InternalServerError"
      assert Error.new(:rate_limit_exceeded, "msg").error == "RateLimitExceeded"
    end
  end

  describe "status_code/1" do
    test "returns correct codes for common errors" do
      assert Error.status_code(:invalid_request) == 400
      assert Error.status_code(:auth_required) == 401
      assert Error.status_code(:forbidden) == 403
      assert Error.status_code(:not_found) == 404
      assert Error.status_code(:internal_server_error) == 500
    end

    test "returns 500 for unknown errors" do
      assert Error.status_code(:unknown_error) == 500
    end
  end

  describe "response/2" do
    test "returns tuple with status and error body" do
      {status, body} = Error.response(:not_found, "Resource not found")
      assert status == 404
      assert body.error == "NotFound"
      assert body.message == "Resource not found"
    end
  end

  describe "error constructors" do
    test "invalid_request/1" do
      {status, body} = Error.invalid_request("Missing field")
      assert status == 400
      assert body.error == "InvalidRequest"
    end

    test "auth_required/1" do
      {status, body} = Error.auth_required()
      assert status == 401
      assert body.error == "AuthRequired"
    end

    test "invalid_token/1" do
      {status, body} = Error.invalid_token()
      assert status == 400
      assert body.error == "InvalidToken"
    end

    test "expired_token/1" do
      {status, body} = Error.expired_token()
      assert status == 400
      assert body.error == "ExpiredToken"
    end

    test "forbidden/1" do
      {status, body} = Error.forbidden()
      assert status == 403
      assert body.error == "Forbidden"
    end

    test "not_found/1" do
      {status, body} = Error.not_found()
      assert status == 404
      assert body.error == "NotFound"
    end

    test "repo_not_found/1" do
      {status, body} = Error.repo_not_found()
      assert status == 404
      assert body.error == "RepoNotFound"
    end

    test "record_not_found/1" do
      {status, body} = Error.record_not_found()
      assert status == 404
      assert body.error == "RecordNotFound"
    end

    test "method_not_allowed/1" do
      {status, body} = Error.method_not_allowed()
      assert status == 405
      assert body.error == "MethodNotAllowed"
    end

    test "duplicate_record/1" do
      {status, body} = Error.duplicate_record()
      assert status == 409
      assert body.error == "DuplicateRecord"
    end

    test "payload_too_large/1" do
      {status, body} = Error.payload_too_large()
      assert status == 413
      assert body.error == "PayloadTooLarge"
    end

    test "rate_limit_exceeded/1" do
      {status, body} = Error.rate_limit_exceeded()
      assert status == 429
      assert body.error == "RateLimitExceeded"
    end

    test "internal_server_error/1" do
      {status, body} = Error.internal_server_error()
      assert status == 500
      assert body.error == "InternalServerError"
    end

    test "not_implemented/1" do
      {status, body} = Error.not_implemented()
      assert status == 501
      assert body.error == "NotImplemented"
    end

    test "upstream_failure/1" do
      {status, body} = Error.upstream_failure()
      assert status == 502
      assert body.error == "UpstreamFailure"
    end

    test "invalid_swap/1" do
      {status, body} = Error.invalid_swap()
      assert status == 400
      assert body.error == "InvalidSwap"
    end
  end
end
