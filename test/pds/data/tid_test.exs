defmodule Pds.Data.TidTest do
  use ExUnit.Case, async: true
  doctest Pds.Data.Tid

  alias Pds.Data.Tid

  describe "new/0" do
    test "generates 13-character TID" do
      tid = Tid.new()
      assert String.length(tid) == 13
    end

    test "generates valid TIDs" do
      tid = Tid.new()
      assert Tid.valid?(tid)
    end

    test "generates unique TIDs" do
      tids = for _ <- 1..100, do: Tid.new()
      assert length(Enum.uniq(tids)) == 100
    end

    test "generates roughly sortable TIDs" do
      tid1 = Tid.new()
      Process.sleep(1)
      tid2 = Tid.new()
      # Later TID should be lexicographically greater
      assert tid2 > tid1
    end
  end

  describe "from_timestamp/1" do
    test "creates TID from microsecond timestamp" do
      tid = Tid.from_timestamp(1_700_000_000_000_000)
      assert String.length(tid) == 13
      assert Tid.valid?(tid)
    end

    test "same timestamp produces different TIDs (random clock_id)" do
      tids = for _ <- 1..10, do: Tid.from_timestamp(1_700_000_000_000_000)
      # Most should be different due to random clock_id
      assert length(Enum.uniq(tids)) > 1
    end
  end

  describe "from_timestamp/2" do
    test "creates deterministic TID with fixed clock_id" do
      tid1 = Tid.from_timestamp(1_700_000_000_000_000, 0)
      tid2 = Tid.from_timestamp(1_700_000_000_000_000, 0)
      assert tid1 == tid2
    end

    test "different clock_ids produce different TIDs" do
      tid1 = Tid.from_timestamp(1_700_000_000_000_000, 0)
      tid2 = Tid.from_timestamp(1_700_000_000_000_000, 1)
      assert tid1 != tid2
    end
  end

  describe "parse/1" do
    test "extracts timestamp and clock_id" do
      original_ts = 1_700_000_000_000_000
      original_clock = 42
      tid = Tid.from_timestamp(original_ts, original_clock)

      {:ok, parsed_ts, parsed_clock} = Tid.parse(tid)
      assert parsed_ts == original_ts
      assert parsed_clock == original_clock
    end

    test "returns error for invalid TID" do
      assert {:error, :invalid_tid_length} = Tid.parse("short")
      assert {:error, :invalid_tid_length} = Tid.parse("waytoolongfortid")
      assert {:error, :invalid_tid} = Tid.parse("0000000000000")
    end
  end

  describe "to_datetime/1" do
    test "converts TID to DateTime" do
      # Known timestamp: 2023-11-14 22:13:20 UTC
      tid = Tid.from_timestamp(1_700_000_000_000_000, 0)
      {:ok, dt} = Tid.to_datetime(tid)

      assert dt.year == 2023
      assert dt.month == 11
      assert dt.day == 14
    end

    test "returns error for invalid TID" do
      assert {:error, _} = Tid.to_datetime("invalid")
    end
  end

  describe "valid?/1" do
    test "returns true for valid TIDs" do
      assert Tid.valid?(Tid.new())
      assert Tid.valid?(Tid.from_timestamp(0, 0))
    end

    test "returns false for invalid TIDs" do
      refute Tid.valid?("short")
      refute Tid.valid?("waytoolongstring")
      refute Tid.valid?("000000000000!")
      refute Tid.valid?(nil)
      refute Tid.valid?(123)
    end
  end

  describe "lexicographic ordering" do
    test "TIDs from increasing timestamps are sorted" do
      timestamps = [
        1_600_000_000_000_000,
        1_650_000_000_000_000,
        1_700_000_000_000_000,
        1_750_000_000_000_000
      ]

      tids = Enum.map(timestamps, &Tid.from_timestamp(&1, 0))
      sorted_tids = Enum.sort(tids)

      assert tids == sorted_tids
    end
  end

  describe "roundtrip" do
    test "timestamp survives encode/decode" do
      for _ <- 1..20 do
        original_ts = :rand.uniform(2_000_000_000_000_000)
        original_clock = :rand.uniform(1024) - 1

        tid = Tid.from_timestamp(original_ts, original_clock)
        {:ok, parsed_ts, parsed_clock} = Tid.parse(tid)

        assert parsed_ts == original_ts
        assert parsed_clock == original_clock
      end
    end
  end
end
