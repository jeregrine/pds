defmodule Pds.Sync.SequenceTest do
  use ExUnit.Case, async: true

  alias Pds.Sync.Sequence

  defp start_sequence(_context) do
    {:ok, seq} = Sequence.start_link(name: nil)

    on_exit(fn ->
      if Process.alive?(seq), do: Sequence.stop(seq)
    end)

    %{seq: seq}
  end

  describe "start_link/1" do
    test "starts with default initial value of 0" do
      {:ok, seq} = Sequence.start_link(name: nil)
      assert Sequence.current(seq) == 0
      Sequence.stop(seq)
    end

    test "starts with custom initial value" do
      {:ok, seq} = Sequence.start_link(name: nil, initial: 100)
      assert Sequence.current(seq) == 100
      Sequence.stop(seq)
    end

    test "can register with a custom name" do
      {:ok, _seq} = Sequence.start_link(name: :test_sequence)
      assert Process.whereis(:test_sequence) != nil
      Sequence.stop(:test_sequence)
    end
  end

  describe "current/1" do
    setup [:start_sequence]

    test "returns current sequence without incrementing", %{seq: seq} do
      assert Sequence.current(seq) == 0
      assert Sequence.current(seq) == 0
      assert Sequence.current(seq) == 0
    end
  end

  describe "next/1" do
    setup [:start_sequence]

    test "returns incremented sequence", %{seq: seq} do
      assert Sequence.next(seq) == 1
      assert Sequence.next(seq) == 2
      assert Sequence.next(seq) == 3
    end

    test "updates current value", %{seq: seq} do
      Sequence.next(seq)
      Sequence.next(seq)
      assert Sequence.current(seq) == 2
    end
  end

  describe "reserve/2" do
    setup [:start_sequence]

    test "reserves a range of sequence numbers", %{seq: seq} do
      assert {1, 5} = Sequence.reserve(seq, 5)
      assert Sequence.current(seq) == 5
    end

    test "subsequent calls continue from reserved range", %{seq: seq} do
      {1, 5} = Sequence.reserve(seq, 5)
      assert Sequence.next(seq) == 6
    end

    test "reserving 1 is equivalent to next", %{seq: seq} do
      {start_seq, end_seq} = Sequence.reserve(seq, 1)
      assert start_seq == end_seq
      assert start_seq == 1
    end

    test "multiple reserves work correctly", %{seq: seq} do
      assert {1, 10} = Sequence.reserve(seq, 10)
      assert {11, 20} = Sequence.reserve(seq, 10)
      assert Sequence.current(seq) == 20
    end
  end

  describe "reset/2" do
    setup [:start_sequence]

    test "resets sequence to specified value", %{seq: seq} do
      Sequence.next(seq)
      Sequence.next(seq)
      assert Sequence.current(seq) == 2

      :ok = Sequence.reset(seq, 100)
      assert Sequence.current(seq) == 100
    end

    test "can reset to 0", %{seq: seq} do
      Sequence.next(seq)
      Sequence.next(seq)

      :ok = Sequence.reset(seq, 0)
      assert Sequence.current(seq) == 0
    end

    test "next continues from reset value", %{seq: seq} do
      :ok = Sequence.reset(seq, 50)
      assert Sequence.next(seq) == 51
    end
  end

  describe "concurrency" do
    setup [:start_sequence]

    test "handles concurrent next calls", %{seq: seq} do
      tasks =
        for _ <- 1..100 do
          Task.async(fn -> Sequence.next(seq) end)
        end

      results = Task.await_many(tasks)

      # All results should be unique
      assert length(Enum.uniq(results)) == 100

      # Final value should be 100
      assert Sequence.current(seq) == 100
    end
  end

  describe "persistence" do
    @tag :tmp_dir
    test "persists sequence across restarts", %{tmp_dir: tmp_dir} do
      dets_path = Path.join(tmp_dir, "test_sequence.dets") |> String.to_charlist()

      # Start, increment, and stop
      {:ok, seq1} = Sequence.start_link(name: nil, persist: true, dets_path: dets_path)
      Sequence.next(seq1)
      Sequence.next(seq1)
      Sequence.next(seq1)
      assert Sequence.current(seq1) == 3
      Sequence.stop(seq1)

      # Start again and verify persistence
      {:ok, seq2} = Sequence.start_link(name: nil, persist: true, dets_path: dets_path)
      assert Sequence.current(seq2) == 3
      assert Sequence.next(seq2) == 4
      Sequence.stop(seq2)
    end

    @tag :tmp_dir
    test "uses max of initial and persisted value", %{tmp_dir: tmp_dir} do
      dets_path = Path.join(tmp_dir, "test_sequence2.dets") |> String.to_charlist()

      # Start with initial 0, increment to 5
      {:ok, seq1} = Sequence.start_link(name: nil, persist: true, dets_path: dets_path)
      Sequence.reserve(seq1, 5)
      Sequence.stop(seq1)

      # Start with higher initial value
      {:ok, seq2} =
        Sequence.start_link(name: nil, persist: true, dets_path: dets_path, initial: 100)

      assert Sequence.current(seq2) == 100
      Sequence.stop(seq2)

      # Start with lower initial value - should use persisted
      {:ok, seq3} =
        Sequence.start_link(name: nil, persist: true, dets_path: dets_path, initial: 0)

      assert Sequence.current(seq3) == 100
      Sequence.stop(seq3)
    end
  end
end
