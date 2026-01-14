defmodule Pds.Lexicon.Nsid do
  @moduledoc """
  Namespaced Identifier (NSID) parsing and validation for AT Protocol.

  NSIDs are used to identify lexicon schemas and XRPC methods.
  They follow a reverse-domain name format:

      <authority>.<name>

  Where:
  - `authority` is a reversed domain (e.g., "com.atproto")
  - `name` is one or more name segments (e.g., "repo.getRecord")

  Full example: `com.atproto.repo.getRecord`

  Reference: https://atproto.com/specs/nsid
  """

  @type t :: String.t()
  @type segment :: String.t()

  # NSID constraints
  @max_length 317
  @max_authority_length 253
  @max_name_length 63

  # Patterns for validation
  @segment_pattern ~r/^[a-zA-Z][a-zA-Z0-9]*$/
  @authority_segment_pattern ~r/^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$/

  defstruct [:authority, :name]

  @type parsed :: %__MODULE__{
          authority: String.t(),
          name: String.t()
        }

  @doc """
  Parse an NSID string into its components.

  ## Examples

      iex> {:ok, parsed} = Pds.Lexicon.Nsid.parse("com.atproto.repo.getRecord")
      iex> parsed.authority
      "com.atproto"
      iex> parsed.name
      "repo.getRecord"

      iex> Pds.Lexicon.Nsid.parse("invalid")
      {:error, :too_few_segments}

  """
  @spec parse(String.t()) :: {:ok, parsed()} | {:error, term()}
  def parse(nsid) when is_binary(nsid) do
    cond do
      byte_size(nsid) > @max_length ->
        {:error, :too_long}

      byte_size(nsid) == 0 ->
        {:error, :empty}

      true ->
        do_parse(nsid)
    end
  end

  def parse(_), do: {:error, :not_a_string}

  @doc """
  Validate an NSID string.

  ## Examples

      iex> Pds.Lexicon.Nsid.valid?("com.atproto.repo.getRecord")
      true

      iex> Pds.Lexicon.Nsid.valid?("invalid")
      false

  """
  @spec valid?(String.t()) :: boolean()
  def valid?(nsid) do
    case parse(nsid) do
      {:ok, _} -> true
      _ -> false
    end
  end

  @doc """
  Create an NSID from authority and name components.

  ## Examples

      iex> Pds.Lexicon.Nsid.create("com.atproto", "repo.getRecord")
      {:ok, "com.atproto.repo.getRecord"}

  """
  @spec create(String.t(), String.t()) :: {:ok, t()} | {:error, term()}
  def create(authority, name) when is_binary(authority) and is_binary(name) do
    nsid = "#{authority}.#{name}"

    case parse(nsid) do
      {:ok, _} -> {:ok, nsid}
      error -> error
    end
  end

  @doc """
  Get the authority (namespace) portion of an NSID.

  ## Examples

      iex> Pds.Lexicon.Nsid.authority("com.atproto.repo.getRecord")
      {:ok, "com.atproto"}

  """
  @spec authority(t()) :: {:ok, String.t()} | {:error, term()}
  def authority(nsid) do
    case parse(nsid) do
      {:ok, parsed} -> {:ok, parsed.authority}
      error -> error
    end
  end

  @doc """
  Get the name portion of an NSID.

  ## Examples

      iex> Pds.Lexicon.Nsid.name("com.atproto.repo.getRecord")
      {:ok, "repo.getRecord"}

  """
  @spec name(t()) :: {:ok, String.t()} | {:error, term()}
  def name(nsid) do
    case parse(nsid) do
      {:ok, parsed} -> {:ok, parsed.name}
      error -> error
    end
  end

  @doc """
  Check if an NSID belongs to a specific authority namespace.

  ## Examples

      iex> Pds.Lexicon.Nsid.under_authority?("com.atproto.repo.getRecord", "com.atproto")
      true

      iex> Pds.Lexicon.Nsid.under_authority?("app.bsky.feed.post", "com.atproto")
      false

  """
  @spec under_authority?(t(), String.t()) :: boolean()
  def under_authority?(nsid, authority_prefix) do
    case parse(nsid) do
      {:ok, %{authority: auth}} ->
        auth == authority_prefix or String.starts_with?(auth, authority_prefix <> ".")

      _ ->
        false
    end
  end

  @doc """
  Get all segments of an NSID.

  ## Examples

      iex> Pds.Lexicon.Nsid.segments("com.atproto.repo.getRecord")
      {:ok, ["com", "atproto", "repo", "getRecord"]}

  """
  @spec segments(t()) :: {:ok, [segment()]} | {:error, term()}
  def segments(nsid) when is_binary(nsid) do
    case parse(nsid) do
      {:ok, _} -> {:ok, String.split(nsid, ".")}
      error -> error
    end
  end

  @doc """
  Normalize an NSID (lowercase for comparison).

  Note: NSIDs are case-sensitive in AT Protocol, but this function
  is provided for case-insensitive lookups when needed.
  """
  @spec normalize(t()) :: t()
  def normalize(nsid) when is_binary(nsid) do
    String.downcase(nsid)
  end

  @doc """
  Convert a domain to NSID authority format (reversed).

  ## Examples

      iex> Pds.Lexicon.Nsid.domain_to_authority("atproto.com")
      "com.atproto"

      iex> Pds.Lexicon.Nsid.domain_to_authority("feed.bsky.app")
      "app.bsky.feed"

  """
  @spec domain_to_authority(String.t()) :: String.t()
  def domain_to_authority(domain) when is_binary(domain) do
    domain
    |> String.split(".")
    |> Enum.reverse()
    |> Enum.join(".")
  end

  @doc """
  Convert NSID authority to domain format (reversed back).

  ## Examples

      iex> Pds.Lexicon.Nsid.authority_to_domain("com.atproto")
      "atproto.com"

  """
  @spec authority_to_domain(String.t()) :: String.t()
  def authority_to_domain(authority) when is_binary(authority) do
    authority
    |> String.split(".")
    |> Enum.reverse()
    |> Enum.join(".")
  end

  # Private functions

  defp do_parse(nsid) do
    segments = String.split(nsid, ".")

    cond do
      length(segments) < 3 ->
        {:error, :too_few_segments}

      not valid_segments?(segments) ->
        {:error, :invalid_segment}

      true ->
        # Authority is the first two or more segments that look like a reversed domain
        # Name is the rest (method/type name)
        {authority_segments, name_segments} = split_authority_name(segments)

        authority = Enum.join(authority_segments, ".")
        name = Enum.join(name_segments, ".")

        cond do
          byte_size(authority) > @max_authority_length ->
            {:error, :authority_too_long}

          byte_size(name) > @max_name_length ->
            {:error, :name_too_long}

          Enum.empty?(name_segments) ->
            {:error, :missing_name}

          true ->
            {:ok, %__MODULE__{authority: authority, name: name}}
        end
    end
  end

  defp valid_segments?(segments) do
    {authority_segs, name_segs} = split_authority_name(segments)

    Enum.all?(authority_segs, &valid_authority_segment?/1) and
      Enum.all?(name_segs, &valid_name_segment?/1)
  end

  defp split_authority_name(segments) do
    # Authority segments are domain-like (can have hyphens)
    # Name segments are identifier-like (start with letter, alphanumeric)
    # The split happens when we find a segment starting with lowercase letter
    # that looks like a method/type name (typically CamelCase or camelCase)

    # Find the boundary: authority ends when we hit a segment that starts
    # with a lowercase letter and contains an uppercase letter (like "getRecord")
    # or is a single-word name like "post"

    # For standard AT Protocol NSIDs like "com.atproto.repo.getRecord":
    # - com, atproto = authority (domain parts)
    # - repo, getRecord = name (method path)

    # Heuristic: authority segments are TLD-like, name segments are code-like
    # In practice: at least 2 segments are authority, rest is name
    case segments do
      [a, b | rest] when rest != [] ->
        {[a, b], rest}

      _ ->
        # Not enough segments
        {segments, []}
    end
  end

  defp valid_authority_segment?(segment) do
    byte_size(segment) > 0 and
      byte_size(segment) <= 63 and
      Regex.match?(@authority_segment_pattern, segment)
  end

  defp valid_name_segment?(segment) do
    byte_size(segment) > 0 and
      byte_size(segment) <= 63 and
      Regex.match?(@segment_pattern, segment)
  end
end
