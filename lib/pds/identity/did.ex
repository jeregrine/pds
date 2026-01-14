defmodule Pds.Identity.Did do
  @moduledoc """
  DID (Decentralized Identifier) parsing and resolution for AT Protocol.

  Supports two DID methods:
  - `did:plc` - Hosted on the PLC directory (plc.directory)
  - `did:web` - Domain-based DIDs resolved via HTTPS

  ## DID Document Structure

  A DID document contains:
  - `id` - The DID itself
  - `alsoKnownAs` - Handle aliases (e.g., "at://handle.example.com")
  - `verificationMethod` - Public keys for signing
  - `service` - Service endpoints (e.g., PDS URL)

  Reference: https://atproto.com/specs/did
  """

  alias Pds.Crypto.Key

  @type method :: :plc | :web
  @type did :: String.t()

  defstruct [
    :id,
    :also_known_as,
    :verification_methods,
    :services
  ]

  @type verification_method :: %{
          id: String.t(),
          type: String.t(),
          controller: String.t(),
          public_key_multibase: String.t() | nil
        }

  @type service :: %{
          id: String.t(),
          type: String.t(),
          service_endpoint: String.t()
        }

  @type t :: %__MODULE__{
          id: did(),
          also_known_as: [String.t()],
          verification_methods: [verification_method()],
          services: [service()]
        }

  @did_plc_pattern ~r/^did:plc:[a-z2-7]{24}$/
  @did_web_pattern ~r/^did:web:[a-zA-Z0-9._%-]+(?::[a-zA-Z0-9._%-]+)*$/

  @doc """
  Parse a DID string to extract the method and identifier.

  ## Examples

      iex> Pds.Identity.Did.parse("did:plc:ewvi7nxzy3ubrhc4hj")
      {:error, :invalid_did_format}

      iex> Pds.Identity.Did.parse("did:plc:z72i7hdynmk6r22z27h6tvur")
      {:ok, :plc, "z72i7hdynmk6r22z27h6tvur"}

      iex> Pds.Identity.Did.parse("did:web:example.com")
      {:ok, :web, "example.com"}

  """
  @spec parse(String.t()) :: {:ok, method(), String.t()} | {:error, term()}
  def parse("did:plc:" <> identifier = did) do
    if Regex.match?(@did_plc_pattern, did) do
      {:ok, :plc, identifier}
    else
      {:error, :invalid_did_format}
    end
  end

  def parse("did:web:" <> identifier = did) do
    if Regex.match?(@did_web_pattern, did) do
      {:ok, :web, identifier}
    else
      {:error, :invalid_did_format}
    end
  end

  def parse(_), do: {:error, :invalid_did_format}

  @doc """
  Check if a string is a valid DID.
  """
  @spec valid?(String.t()) :: boolean()
  def valid?(did) when is_binary(did) do
    case parse(did) do
      {:ok, _, _} -> true
      _ -> false
    end
  end

  def valid?(_), do: false

  @doc """
  Get the method of a DID (:plc or :web).
  """
  @spec method(String.t()) :: {:ok, method()} | {:error, term()}
  def method(did) do
    case parse(did) do
      {:ok, method, _} -> {:ok, method}
      error -> error
    end
  end

  @doc """
  Parse a DID document from a JSON map.

  ## Examples

      iex> doc = %{
      ...>   "id" => "did:plc:z72i7hdynmk6r22z27h6tvur",
      ...>   "alsoKnownAs" => ["at://jay.bsky.social"],
      ...>   "verificationMethod" => [],
      ...>   "service" => []
      ...> }
      iex> {:ok, parsed} = Pds.Identity.Did.from_document(doc)
      iex> parsed.id
      "did:plc:z72i7hdynmk6r22z27h6tvur"

  """
  @spec from_document(map()) :: {:ok, t()} | {:error, term()}
  def from_document(doc) when is_map(doc) do
    with {:ok, id} <- get_required_string(doc, "id"),
         :ok <- validate_did(id),
         also_known_as <- Map.get(doc, "alsoKnownAs", []),
         verification_methods <- parse_verification_methods(doc),
         services <- parse_services(doc) do
      {:ok,
       %__MODULE__{
         id: id,
         also_known_as: also_known_as,
         verification_methods: verification_methods,
         services: services
       }}
    end
  end

  def from_document(_), do: {:error, :invalid_document}

  @doc """
  Get the handle from a DID document.

  Returns the first `at://` URI from alsoKnownAs, with the prefix stripped.
  """
  @spec get_handle(t()) :: {:ok, String.t()} | {:error, :no_handle}
  def get_handle(%__MODULE__{also_known_as: aliases}) do
    aliases
    |> Enum.find_value(fn
      "at://" <> handle -> handle
      _ -> nil
    end)
    |> case do
      nil -> {:error, :no_handle}
      handle -> {:ok, handle}
    end
  end

  @doc """
  Get the PDS service endpoint from a DID document.
  """
  @spec get_pds_endpoint(t()) :: {:ok, String.t()} | {:error, :no_pds_service}
  def get_pds_endpoint(%__MODULE__{services: services}) do
    services
    |> Enum.find_value(fn
      %{type: "AtprotoPersonalDataServer", service_endpoint: endpoint} -> endpoint
      _ -> nil
    end)
    |> case do
      nil -> {:error, :no_pds_service}
      endpoint -> {:ok, endpoint}
    end
  end

  @doc """
  Get the signing key from a DID document.

  Returns the public key for the #atproto verification method.
  """
  @spec get_signing_key(t()) :: {:ok, Key.t()} | {:error, term()}
  def get_signing_key(%__MODULE__{verification_methods: methods, id: did}) do
    # Look for the #atproto verification method
    atproto_key_id = "#{did}#atproto"

    methods
    |> Enum.find(fn vm -> vm.id == atproto_key_id end)
    |> case do
      nil ->
        {:error, :no_signing_key}

      %{public_key_multibase: nil} ->
        {:error, :no_public_key}

      %{public_key_multibase: multibase} ->
        Key.from_did_key("did:key:" <> multibase)
    end
  end

  @doc """
  Resolve a did:web DID to its document URL.

  ## Examples

      iex> Pds.Identity.Did.web_document_url("did:web:example.com")
      {:ok, "https://example.com/.well-known/did.json"}

      iex> Pds.Identity.Did.web_document_url("did:web:example.com:user:alice")
      {:ok, "https://example.com/user/alice/did.json"}

  """
  @spec web_document_url(String.t()) :: {:ok, String.t()} | {:error, term()}
  def web_document_url(did) do
    case parse(did) do
      {:ok, :web, identifier} ->
        # Split on colons, URL-decode each part
        parts =
          identifier
          |> String.split(":")
          |> Enum.map(&URI.decode/1)

        url =
          case parts do
            [domain] ->
              "https://#{domain}/.well-known/did.json"

            [domain | path_parts] ->
              path = Enum.join(path_parts, "/")
              "https://#{domain}/#{path}/did.json"
          end

        {:ok, url}

      {:ok, :plc, _} ->
        {:error, :not_did_web}

      error ->
        error
    end
  end

  @doc """
  Resolve a did:plc DID to its PLC directory URL.

  ## Examples

      iex> Pds.Identity.Did.plc_document_url("did:plc:z72i7hdynmk6r22z27h6tvur")
      {:ok, "https://plc.directory/did:plc:z72i7hdynmk6r22z27h6tvur"}

  """
  @spec plc_document_url(String.t(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def plc_document_url(did, plc_host \\ "plc.directory") do
    case parse(did) do
      {:ok, :plc, _} ->
        {:ok, "https://#{plc_host}/#{did}"}

      {:ok, :web, _} ->
        {:error, :not_did_plc}

      error ->
        error
    end
  end

  @doc """
  Resolve a DID to its document URL based on method.
  """
  @spec document_url(String.t(), keyword()) :: {:ok, String.t()} | {:error, term()}
  def document_url(did, opts \\ []) do
    plc_host = Keyword.get(opts, :plc_host, "plc.directory")

    case parse(did) do
      {:ok, :plc, _} -> plc_document_url(did, plc_host)
      {:ok, :web, _} -> web_document_url(did)
      error -> error
    end
  end

  # Private functions

  defp get_required_string(map, key) do
    case Map.get(map, key) do
      nil -> {:error, {:missing_field, key}}
      value when is_binary(value) -> {:ok, value}
      _ -> {:error, {:invalid_field_type, key}}
    end
  end

  defp validate_did(did) do
    if valid?(did), do: :ok, else: {:error, :invalid_did}
  end

  defp parse_verification_methods(doc) do
    doc
    |> Map.get("verificationMethod", [])
    |> Enum.map(fn vm ->
      %{
        id: Map.get(vm, "id"),
        type: Map.get(vm, "type"),
        controller: Map.get(vm, "controller"),
        public_key_multibase: Map.get(vm, "publicKeyMultibase")
      }
    end)
  end

  defp parse_services(doc) do
    doc
    |> Map.get("service", [])
    |> Enum.map(fn svc ->
      %{
        id: Map.get(svc, "id"),
        type: Map.get(svc, "type"),
        service_endpoint: Map.get(svc, "serviceEndpoint")
      }
    end)
  end
end
