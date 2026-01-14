defmodule Pds.Identity.Handle do
  @moduledoc """
  Handle validation and resolution for AT Protocol.

  Handles are human-readable identifiers that map to DIDs. They follow
  domain name syntax (e.g., "alice.bsky.social") and can be resolved via:

  1. DNS TXT record: `_atproto.<handle>` containing `did=<did>`
  2. HTTPS well-known: `https://<handle>/.well-known/atproto-did` returning the DID

  Reference: https://atproto.com/specs/handle
  """

  @type handle :: String.t()

  # Maximum handle length
  @max_length 253

  # Domain label constraints
  @max_label_length 63

  # Reserved TLDs that cannot be handles
  @reserved_tlds ~w(arpa example invalid local localhost onion test)

  # Pattern for valid handle characters
  @label_pattern ~r/^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$/

  @doc """
  Validate a handle string.

  Handles must:
  - Be valid domain names (ASCII only, no punycode in AT Protocol)
  - Have at least 2 labels (e.g., "user.example.com")
  - Not exceed 253 characters total
  - Not use reserved TLDs
  - Have labels that start/end with alphanumeric characters

  ## Examples

      iex> Pds.Identity.Handle.valid?("alice.bsky.social")
      true

      iex> Pds.Identity.Handle.valid?("invalid")
      false

      iex> Pds.Identity.Handle.valid?("test.localhost")
      false

  """
  @spec valid?(handle()) :: boolean()
  def valid?(handle) when is_binary(handle) do
    case validate(handle) do
      :ok -> true
      _ -> false
    end
  end

  def valid?(_), do: false

  @doc """
  Validate a handle and return detailed error information.

  ## Examples

      iex> Pds.Identity.Handle.validate("alice.bsky.social")
      :ok

      iex> Pds.Identity.Handle.validate("x")
      {:error, :too_few_labels}

  """
  @spec validate(handle()) :: :ok | {:error, term()}
  def validate(handle) when is_binary(handle) do
    cond do
      byte_size(handle) > @max_length ->
        {:error, :too_long}

      byte_size(handle) == 0 ->
        {:error, :empty}

      true ->
        validate_labels(handle)
    end
  end

  def validate(_), do: {:error, :not_a_string}

  @doc """
  Normalize a handle to lowercase.

  Handles are case-insensitive, so this normalizes for comparison.

  ## Examples

      iex> Pds.Identity.Handle.normalize("Alice.Bsky.Social")
      "alice.bsky.social"

  """
  @spec normalize(handle()) :: handle()
  def normalize(handle) when is_binary(handle) do
    String.downcase(handle)
  end

  @doc """
  Check if two handles are equivalent (case-insensitive comparison).
  """
  @spec equivalent?(handle(), handle()) :: boolean()
  def equivalent?(handle1, handle2) do
    normalize(handle1) == normalize(handle2)
  end

  @doc """
  Get the TLD (top-level domain) of a handle.

  ## Examples

      iex> Pds.Identity.Handle.tld("alice.bsky.social")
      "social"

  """
  @spec tld(handle()) :: String.t() | nil
  def tld(handle) when is_binary(handle) do
    handle
    |> String.split(".")
    |> List.last()
  end

  @doc """
  Get the DNS TXT record name for handle resolution.

  ## Examples

      iex> Pds.Identity.Handle.dns_txt_record("alice.bsky.social")
      "_atproto.alice.bsky.social"

  """
  @spec dns_txt_record(handle()) :: String.t()
  def dns_txt_record(handle) when is_binary(handle) do
    "_atproto.#{handle}"
  end

  @doc """
  Get the HTTPS well-known URL for handle resolution.

  ## Examples

      iex> Pds.Identity.Handle.well_known_url("alice.bsky.social")
      "https://alice.bsky.social/.well-known/atproto-did"

  """
  @spec well_known_url(handle()) :: String.t()
  def well_known_url(handle) when is_binary(handle) do
    "https://#{handle}/.well-known/atproto-did"
  end

  @doc """
  Parse a DID from a DNS TXT record value.

  TXT records should contain `did=<did>`.

  ## Examples

      iex> Pds.Identity.Handle.parse_dns_txt("did=did:plc:z72i7hdynmk6r22z27h6tvur")
      {:ok, "did:plc:z72i7hdynmk6r22z27h6tvur"}

      iex> Pds.Identity.Handle.parse_dns_txt("invalid")
      {:error, :invalid_format}

  """
  @spec parse_dns_txt(String.t()) :: {:ok, String.t()} | {:error, term()}
  def parse_dns_txt(txt_value) when is_binary(txt_value) do
    txt_value = String.trim(txt_value)

    case String.split(txt_value, "=", parts: 2) do
      ["did", did] when did != "" ->
        if String.starts_with?(did, "did:") do
          {:ok, did}
        else
          {:error, :invalid_did}
        end

      _ ->
        {:error, :invalid_format}
    end
  end

  @doc """
  Extract handle from an at:// URI.

  ## Examples

      iex> Pds.Identity.Handle.from_at_uri("at://alice.bsky.social")
      {:ok, "alice.bsky.social"}

      iex> Pds.Identity.Handle.from_at_uri("at://alice.bsky.social/app.bsky.feed.post/123")
      {:ok, "alice.bsky.social"}

      iex> Pds.Identity.Handle.from_at_uri("https://example.com")
      {:error, :not_at_uri}

  """
  @spec from_at_uri(String.t()) :: {:ok, handle()} | {:error, term()}
  def from_at_uri("at://" <> rest) do
    # Handle might be followed by a path
    handle =
      rest
      |> String.split("/", parts: 2)
      |> hd()

    if valid?(handle) or Pds.Identity.Did.valid?(handle) do
      {:ok, handle}
    else
      {:error, :invalid_handle}
    end
  end

  def from_at_uri(_), do: {:error, :not_at_uri}

  @doc """
  Construct an at:// URI from a handle.

  ## Examples

      iex> Pds.Identity.Handle.to_at_uri("alice.bsky.social")
      "at://alice.bsky.social"

  """
  @spec to_at_uri(handle()) :: String.t()
  def to_at_uri(handle) when is_binary(handle) do
    "at://#{handle}"
  end

  # Private functions

  defp validate_labels(handle) do
    labels = String.split(handle, ".")

    cond do
      length(labels) < 2 ->
        {:error, :too_few_labels}

      Enum.any?(labels, &(byte_size(&1) > @max_label_length)) ->
        {:error, :label_too_long}

      Enum.any?(labels, &(byte_size(&1) == 0)) ->
        {:error, :empty_label}

      not Enum.all?(labels, &valid_label?/1) ->
        {:error, :invalid_label_chars}

      tld_reserved?(List.last(labels)) ->
        {:error, :reserved_tld}

      true ->
        :ok
    end
  end

  defp valid_label?(label) do
    Regex.match?(@label_pattern, label)
  end

  defp tld_reserved?(tld) do
    String.downcase(tld) in @reserved_tlds
  end
end
