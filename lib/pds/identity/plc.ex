defmodule Pds.Identity.Plc do
  @moduledoc """
  PLC (Placeholder) directory client for AT Protocol.

  The PLC directory is the primary DID method registry for AT Protocol.
  This module provides functions to:
  - Resolve DID documents
  - Get audit logs
  - Check handle associations

  Reference: https://web.plc.directory/spec/v0.1/did-plc
  """

  alias Pds.Identity.Did

  @default_host "plc.directory"
  @default_timeout 10_000

  @type opts :: [
          host: String.t(),
          timeout: non_neg_integer()
        ]

  @doc """
  Resolve a DID to its document from the PLC directory.

  ## Options

    * `:host` - PLC directory host (default: "plc.directory")
    * `:timeout` - Request timeout in ms (default: 10000)

  ## Examples

      # In real usage (makes HTTP request):
      {:ok, doc} = Pds.Identity.Plc.resolve_did("did:plc:z72i7hdynmk6r22z27h6tvur")

  """
  @spec resolve_did(String.t(), opts()) :: {:ok, Did.t()} | {:error, term()}
  def resolve_did(did, opts \\ []) do
    host = Keyword.get(opts, :host, @default_host)
    timeout = Keyword.get(opts, :timeout, @default_timeout)

    case Did.parse(did) do
      {:ok, :plc, _} ->
        url = "https://#{host}/#{did}"
        fetch_and_parse_document(url, timeout)

      {:ok, :web, _} ->
        {:error, :not_plc_did}

      error ->
        error
    end
  end

  @doc """
  Resolve a did:web DID by fetching its document.

  ## Examples

      {:ok, doc} = Pds.Identity.Plc.resolve_did_web("did:web:example.com")

  """
  @spec resolve_did_web(String.t(), opts()) :: {:ok, Did.t()} | {:error, term()}
  def resolve_did_web(did, opts \\ []) do
    timeout = Keyword.get(opts, :timeout, @default_timeout)

    case Did.web_document_url(did) do
      {:ok, url} ->
        fetch_and_parse_document(url, timeout)

      error ->
        error
    end
  end

  @doc """
  Resolve any DID (plc or web) to its document.

  Routes to the appropriate resolver based on DID method.
  """
  @spec resolve(String.t(), opts()) :: {:ok, Did.t()} | {:error, term()}
  def resolve(did, opts \\ []) do
    case Did.method(did) do
      {:ok, :plc} -> resolve_did(did, opts)
      {:ok, :web} -> resolve_did_web(did, opts)
      error -> error
    end
  end

  @doc """
  Get the audit log for a DID from the PLC directory.

  Returns the operation history for the DID.

  ## Examples

      {:ok, operations} = Pds.Identity.Plc.get_audit_log("did:plc:z72i7hdynmk6r22z27h6tvur")

  """
  @spec get_audit_log(String.t(), opts()) :: {:ok, [map()]} | {:error, term()}
  def get_audit_log(did, opts \\ []) do
    host = Keyword.get(opts, :host, @default_host)
    timeout = Keyword.get(opts, :timeout, @default_timeout)

    case Did.parse(did) do
      {:ok, :plc, _} ->
        url = "https://#{host}/#{did}/log/audit"

        case Req.get(url, receive_timeout: timeout) do
          {:ok, %{status: 200, body: body}} when is_list(body) ->
            {:ok, body}

          {:ok, %{status: 404}} ->
            {:error, :not_found}

          {:ok, %{status: status}} ->
            {:error, {:http_error, status}}

          {:error, reason} ->
            {:error, {:request_failed, reason}}
        end

      {:ok, :web, _} ->
        {:error, :not_plc_did}

      error ->
        error
    end
  end

  @doc """
  Resolve a handle to a DID using the PLC directory.

  This queries the directory's handle resolution endpoint.
  Note: In practice, handle resolution usually goes through DNS or HTTPS
  directly, but PLC also caches handle->DID mappings.

  ## Examples

      {:ok, did} = Pds.Identity.Plc.resolve_handle("jay.bsky.social")

  """
  @spec resolve_handle(String.t(), opts()) :: {:ok, String.t()} | {:error, term()}
  def resolve_handle(handle, opts \\ []) do
    timeout = Keyword.get(opts, :timeout, @default_timeout)

    # First try HTTPS well-known
    url = Pds.Identity.Handle.well_known_url(handle)

    case Req.get(url, receive_timeout: timeout) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        did = String.trim(body)

        if Did.valid?(did) do
          {:ok, did}
        else
          {:error, :invalid_did_response}
        end

      {:ok, %{status: 404}} ->
        {:error, :not_found}

      {:ok, %{status: status}} ->
        {:error, {:http_error, status}}

      {:error, reason} ->
        {:error, {:request_failed, reason}}
    end
  end

  @doc """
  Verify that a handle correctly resolves to a DID.

  This performs bidirectional verification:
  1. Resolves the handle to get the DID
  2. Fetches the DID document
  3. Verifies the handle is in alsoKnownAs

  ## Examples

      :ok = Pds.Identity.Plc.verify_handle("jay.bsky.social", "did:plc:z72i7hdynmk6r22z27h6tvur")

  """
  @spec verify_handle(String.t(), String.t(), opts()) :: :ok | {:error, term()}
  def verify_handle(handle, expected_did, opts \\ []) do
    with {:ok, resolved_did} <- resolve_handle(handle, opts),
         :ok <- verify_did_match(resolved_did, expected_did),
         {:ok, doc} <- resolve(expected_did, opts),
         :ok <- verify_handle_in_document(handle, doc) do
      :ok
    end
  end

  @doc """
  Check if the PLC directory is reachable.

  ## Examples

      :ok = Pds.Identity.Plc.health_check()

  """
  @spec health_check(opts()) :: :ok | {:error, term()}
  def health_check(opts \\ []) do
    host = Keyword.get(opts, :host, @default_host)
    timeout = Keyword.get(opts, :timeout, @default_timeout)

    url = "https://#{host}/_health"

    case Req.get(url, receive_timeout: timeout) do
      {:ok, %{status: 200}} ->
        :ok

      {:ok, %{status: status}} ->
        {:error, {:unhealthy, status}}

      {:error, reason} ->
        {:error, {:request_failed, reason}}
    end
  end

  # Private functions

  defp fetch_and_parse_document(url, timeout) do
    case Req.get(url, receive_timeout: timeout) do
      {:ok, %{status: 200, body: body}} when is_map(body) ->
        Did.from_document(body)

      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        # Body wasn't auto-decoded, try manual JSON decode
        case JSON.decode(body) do
          {:ok, data} when is_map(data) -> Did.from_document(data)
          _ -> {:error, :invalid_response}
        end

      {:ok, %{status: 404}} ->
        {:error, :not_found}

      {:ok, %{status: status}} ->
        {:error, {:http_error, status}}

      {:error, reason} ->
        {:error, {:request_failed, reason}}
    end
  end

  defp verify_did_match(resolved_did, expected_did) do
    if resolved_did == expected_did do
      :ok
    else
      {:error, {:did_mismatch, resolved_did, expected_did}}
    end
  end

  defp verify_handle_in_document(handle, %Did{also_known_as: aliases}) do
    at_uri = "at://#{handle}"

    if Enum.any?(aliases, fn alias ->
         String.downcase(alias) == String.downcase(at_uri)
       end) do
      :ok
    else
      {:error, :handle_not_in_document}
    end
  end
end
