defmodule Pds.Data.Base32Test do
  use ExUnit.Case, async: true
  doctest Pds.Data.Base32

  alias Pds.Data.Base32

  describe "encode/1" do
    test "encodes empty binary" do
      assert Base32.encode(<<>>) == ""
    end

    test "encodes single byte" do
      assert Base32.encode(<<0>>) == "aa"
      assert Base32.encode(<<255>>) == "74"
    end

    test "encodes multiple bytes" do
      assert Base32.encode(<<0, 1, 2>>) == "aaaqe"
      assert Base32.encode("hello") == "nbswy3dp"
      assert Base32.encode("test") == "orsxg5a"
    end

    test "encodes 5-byte aligned data" do
      # 5 bytes = 40 bits = 8 base32 chars
      assert Base32.encode(<<1, 2, 3, 4, 5>>) == "aebagbaf"
    end

    test "produces lowercase output" do
      result = Base32.encode("HELLO")
      assert result == String.downcase(result)
    end
  end

  describe "decode/1" do
    test "decodes empty string" do
      assert Base32.decode("") == {:ok, <<>>}
    end

    test "decodes single byte" do
      assert Base32.decode("aa") == {:ok, <<0>>}
      assert Base32.decode("74") == {:ok, <<255>>}
    end

    test "decodes multiple bytes" do
      assert Base32.decode("aaaqe") == {:ok, <<0, 1, 2>>}
      assert Base32.decode("nbswy3dp") == {:ok, "hello"}
      assert Base32.decode("orsxg5a") == {:ok, "test"}
    end

    test "handles uppercase input" do
      assert Base32.decode("NBSWY3DP") == {:ok, "hello"}
      assert Base32.decode("NbSwY3Dp") == {:ok, "hello"}
    end

    test "returns error for invalid characters" do
      assert Base32.decode("invalid!") == :error
      assert Base32.decode("hello world") == :error
      assert Base32.decode("abc01") == :error
    end
  end

  describe "roundtrip" do
    test "encode then decode returns original" do
      for data <- [<<>>, <<0>>, <<255>>, "hello", "test", <<1, 2, 3, 4, 5>>] do
        encoded = Base32.encode(data)
        {:ok, decoded} = Base32.decode(encoded)
        assert decoded == data, "Failed for #{inspect(data)}"
      end
    end

    test "handles random binary data" do
      for _ <- 1..20 do
        size = :rand.uniform(100)
        data = :crypto.strong_rand_bytes(size)
        encoded = Base32.encode(data)
        {:ok, decoded} = Base32.decode(encoded)
        assert decoded == data
      end
    end
  end
end
