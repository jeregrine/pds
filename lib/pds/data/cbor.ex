defmodule Pds.Data.Cbor do
  @moduledoc """
  DAG-CBOR encoding wrapper for AT Protocol.

  DAG-CBOR is a deterministic subset of CBOR with:
  - Map keys sorted lexicographically by raw bytes
  - No floating point values
  - Integers in minimal encoding form
  - No indefinite-length encodings
  - CID links encoded with CBOR tag 42
  """

  alias Pds.Data.Cid

  # CBOR tag for CID links (IPLD convention)
  @cid_tag 42

  @doc """
  Encode an Elixir term to DAG-CBOR bytes.

  Supports: maps, lists, strings, integers, booleans, nil, bytes, and CID links.
  Maps are automatically sorted by key bytes.

  ## Examples

      iex> Pds.Data.Cbor.encode(%{"a" => 1, "b" => 2})
      {:ok, <<162, 97, 97, 1, 97, 98, 2>>}

      iex> Pds.Data.Cbor.encode([1, 2, 3])
      {:ok, <<131, 1, 2, 3>>}

      iex> Pds.Data.Cbor.encode("hello")
      {:ok, <<101, 104, 101, 108, 108, 111>>}

      iex> Pds.Data.Cbor.encode(1.5)
      {:error, :float_not_allowed}

  """
  @spec encode(term()) :: {:ok, binary()} | {:error, term()}
  def encode(term) do
    case normalize(term) do
      {:ok, normalized} ->
        {:ok, CBOR.encode(normalized)}

      {:error, _} = error ->
        error
    end
  end

  @doc """
  Encode a term, raising on error.
  """
  @spec encode!(term()) :: binary()
  def encode!(term) do
    case encode(term) do
      {:ok, bytes} -> bytes
      {:error, reason} -> raise ArgumentError, "DAG-CBOR encode error: #{inspect(reason)}"
    end
  end

  @doc """
  Decode DAG-CBOR bytes to an Elixir term.

  CID tags (42) are decoded to `Pds.Data.Cid` structs.

  ## Examples

      iex> {:ok, bytes} = Pds.Data.Cbor.encode(%{"a" => 1})
      iex> Pds.Data.Cbor.decode(bytes)
      {:ok, %{"a" => 1}}

  """
  @spec decode(binary()) :: {:ok, term()} | {:error, term()}
  def decode(bytes) when is_binary(bytes) do
    case CBOR.decode(bytes) do
      {:ok, term, _rest} ->
        {:ok, denormalize(term)}

      {:error, reason} ->
        {:error, reason}
    end
  rescue
    e -> {:error, {:decode_error, e}}
  end

  @doc """
  Decode bytes, raising on error.
  """
  @spec decode!(binary()) :: term()
  def decode!(bytes) do
    case decode(bytes) do
      {:ok, term} -> term
      {:error, reason} -> raise ArgumentError, "DAG-CBOR decode error: #{inspect(reason)}"
    end
  end

  # Normalize term for DAG-CBOR encoding
  # Check for structs first (before is_map, since structs are maps)
  defp normalize(%Cid{} = cid) do
    # CID bytes with 0x00 prefix (multibase identity)
    cid_bytes = <<0x00>> <> Cid.to_bytes(cid)
    {:ok, %CBOR.Tag{tag: @cid_tag, value: cid_bytes}}
  end

  # Raw bytes struct (for explicit byte strings)
  defp normalize(%{__struct__: :bytes, data: data}) when is_binary(data) do
    {:ok, %CBOR.Tag{tag: :bytes, value: data}}
  end

  # Regular maps (not structs)
  defp normalize(term) when is_map(term) and not is_struct(term) do
    # Sort map entries by key bytes and normalize values
    term
    |> Enum.map(fn {k, v} ->
      with {:ok, k_norm} <- normalize_key(k),
           {:ok, v_norm} <- normalize(v) do
        {:ok, {k_norm, v_norm}}
      end
    end)
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, pair}, {:ok, acc} -> {:cont, {:ok, [pair | acc]}}
      {:error, _} = err, _acc -> {:halt, err}
    end)
    |> case do
      {:ok, pairs} ->
        # Sort by raw key bytes
        sorted =
          pairs
          |> Enum.sort_by(fn {k, _v} -> k end)
          |> Map.new()

        {:ok, sorted}

      {:error, _} = err ->
        err
    end
  end

  defp normalize(term) when is_list(term) do
    term
    |> Enum.map(&normalize/1)
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, item}, {:ok, acc} -> {:cont, {:ok, [item | acc]}}
      {:error, _} = err, _acc -> {:halt, err}
    end)
    |> case do
      {:ok, items} -> {:ok, Enum.reverse(items)}
      {:error, _} = err -> err
    end
  end

  defp normalize(term) when is_binary(term), do: {:ok, term}
  defp normalize(term) when is_integer(term), do: {:ok, term}
  defp normalize(term) when is_boolean(term), do: {:ok, term}
  defp normalize(nil), do: {:ok, nil}
  defp normalize(term) when is_float(term), do: {:error, :float_not_allowed}
  defp normalize(term), do: {:error, {:unsupported_type, term}}

  defp normalize_key(key) when is_binary(key), do: {:ok, key}
  defp normalize_key(key), do: {:error, {:invalid_map_key, key}}

  # Denormalize decoded term (convert CID tags back to structs)
  defp denormalize(%CBOR.Tag{tag: @cid_tag, value: <<0x00, cid_bytes::binary>>}) do
    case Cid.from_bytes(cid_bytes) do
      {:ok, cid} -> cid
      {:error, _} -> %CBOR.Tag{tag: @cid_tag, value: <<0x00, cid_bytes::binary>>}
    end
  end

  defp denormalize(%CBOR.Tag{} = tag), do: tag

  defp denormalize(term) when is_map(term) do
    Map.new(term, fn {k, v} -> {k, denormalize(v)} end)
  end

  defp denormalize(term) when is_list(term) do
    Enum.map(term, &denormalize/1)
  end

  defp denormalize(term), do: term

  @doc """
  Create a bytes wrapper for explicit byte string encoding.

  In AT Protocol data model, bytes are encoded as `{"$bytes": "base64..."}` in JSON
  but as raw byte strings in CBOR.
  """
  @spec bytes(binary()) :: %{__struct__: :bytes, data: binary()}
  def bytes(data) when is_binary(data) do
    %{__struct__: :bytes, data: data}
  end
end
