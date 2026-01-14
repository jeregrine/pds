defmodule Pds.Sync.FirehoseTest do
  use ExUnit.Case

  alias Pds.Sync.{Event, Firehose}

  @test_did "did:plc:testuser123"

  setup do
    # Start the firehose for each test
    start_supervised!(Firehose)
    :ok
  end

  describe "subscribe/0 and unsubscribe/0" do
    test "can subscribe to firehose" do
      assert :ok = Firehose.subscribe()
      assert Firehose.subscriber_count() == 1
    end

    test "can unsubscribe from firehose" do
      Firehose.subscribe()
      assert Firehose.subscriber_count() == 1

      Firehose.unsubscribe()
      assert Firehose.subscriber_count() == 0
    end

    test "multiple processes can subscribe" do
      Firehose.subscribe()

      task =
        Task.async(fn ->
          Firehose.subscribe()
          Process.sleep(100)
        end)

      Process.sleep(10)
      assert Firehose.subscriber_count() == 2

      Task.await(task)
    end
  end

  describe "publish/2" do
    test "publishes identity event to subscribers" do
      Firehose.subscribe()

      event = Event.identity(0, @test_did, handle: "alice.example.com")
      assert {:ok, seq} = Firehose.publish(:identity, event)
      assert seq > 0

      assert_receive {:firehose_event, :identity, received_event, encoded}
      assert received_event.did == @test_did
      assert is_binary(encoded)
    end

    test "publishes account event to subscribers" do
      Firehose.subscribe()

      event = Event.account(0, @test_did, true)
      assert {:ok, seq} = Firehose.publish(:account, event)

      assert_receive {:firehose_event, :account, received_event, _encoded}
      assert received_event.did == @test_did
      assert received_event.active == true
      assert received_event.seq == seq
    end

    test "assigns incrementing sequence numbers" do
      Firehose.subscribe()

      event1 = Event.identity(0, @test_did)
      event2 = Event.identity(0, @test_did)
      event3 = Event.identity(0, @test_did)

      {:ok, seq1} = Firehose.publish(:identity, event1)
      {:ok, seq2} = Firehose.publish(:identity, event2)
      {:ok, seq3} = Firehose.publish(:identity, event3)

      assert seq2 == seq1 + 1
      assert seq3 == seq2 + 1
    end

    test "broadcasts to multiple subscribers" do
      Firehose.subscribe()

      task =
        Task.async(fn ->
          Firehose.subscribe()

          receive do
            {:firehose_event, :identity, event, _} ->
              event.did
          after
            1000 -> nil
          end
        end)

      Process.sleep(10)

      event = Event.identity(0, @test_did)
      Firehose.publish(:identity, event)

      # Both processes should receive the event
      assert_receive {:firehose_event, :identity, _, _}
      assert Task.await(task) == @test_did
    end
  end

  describe "current_seq/0" do
    test "returns current sequence number" do
      initial = Firehose.current_seq()
      assert is_integer(initial)
      assert initial >= 0
    end

    test "sequence increments after publish" do
      before_seq = Firehose.current_seq()

      event = Event.identity(0, @test_did)
      {:ok, published_seq} = Firehose.publish(:identity, event)

      after_seq = Firehose.current_seq()

      assert after_seq == published_seq
      assert after_seq > before_seq
    end
  end

  describe "subscriber_count/0" do
    test "returns 0 when no subscribers" do
      assert Firehose.subscriber_count() == 0
    end

    test "increments with each subscriber" do
      Firehose.subscribe()
      assert Firehose.subscriber_count() == 1

      task1 = Task.async(fn ->
        Firehose.subscribe()
        Process.sleep(100)
      end)

      task2 = Task.async(fn ->
        Firehose.subscribe()
        Process.sleep(100)
      end)

      Process.sleep(10)
      assert Firehose.subscriber_count() == 3

      Task.await(task1)
      Task.await(task2)
    end
  end

  describe "publish_encoded/3" do
    test "broadcasts pre-encoded event" do
      Firehose.subscribe()

      event = Event.identity(42, @test_did)
      {:ok, encoded} = Event.encode(:identity, event)

      :ok = Firehose.publish_encoded(:identity, event, encoded)

      assert_receive {:firehose_event, :identity, received_event, received_encoded}
      assert received_event.seq == 42
      assert received_encoded == encoded
    end
  end
end
