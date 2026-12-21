# SPDX-FileCopyrightText: 2026 Luke Galea
#
# SPDX-License-Identifier: MIT

defmodule AshEvents.Chain.LockKeyScopeTest do
  @moduledoc """
  `scope_locks_to_test_case?`: in a database sandbox, a test's chain lock is its own, so
  two tests writing to one chain at once do not wait for each other, while the processes a
  test starts still share its key.
  """

  # Serial: these tests switch `:scope_locks_to_test_case?`, the library's own app env,
  # which every writer in the VM reads.
  use ExUnit.Case, async: false

  import Bitwise

  alias AshEvents.Chain.LockKeyGenerator
  alias AshEvents.Chain.Test.Setting
  alias AshEvents.Chain.TestRepo
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    on_exit(fn -> Application.delete_env(:ash_events_chain, :scope_locks_to_test_case?) end)
  end

  defp scoped!, do: Application.put_env(:ash_events_chain, :scope_locks_to_test_case?, true)

  defp untenanted, do: Ash.Changeset.for_create(Setting, :create, %{key: "k"})

  # A process with no `$callers`, as an async test's own process is: the key it gets.
  defp key_of_another_root do
    parent = self()
    spawn(fn -> send(parent, {:key, LockKeyGenerator.generate_key!(untenanted(), 7)}) end)
    assert_receive {:key, key}, 5_000
    key
  end

  test "scope/2 is the same for one owner and different for another" do
    assert LockKeyGenerator.scope(7, 1) == [1, 7]
    assert LockKeyGenerator.scope(7, 1) != LockKeyGenerator.scope(7, 2)
    assert LockKeyGenerator.scope([3, 5], 1) == [1, bxor(3, 5)]
    assert LockKeyGenerator.scope(1 <<< 32 ||| 6, 9) == [9, 7]
  end

  test "off by default: the key is the chain's" do
    assert LockKeyGenerator.generate_key!(untenanted(), 7) == 7
  end

  test "on: a test and the processes it starts share a key, and another test's root does not" do
    scoped!()
    key = LockKeyGenerator.generate_key!(untenanted(), 7)

    assert key == LockKeyGenerator.scope(7)

    assert Task.await(Task.async(fn -> LockKeyGenerator.generate_key!(untenanted(), 7) end)) ==
             key

    assert key_of_another_root() != key
  end

  test "off: a second sandboxed test waits for the first's chain lock" do
    {first, second} = two_writers()

    assert {:ok, _} = first
    assert {:error, error} = second
    assert inspect(error) =~ "lock timeout"
  end

  test "on: two sandboxed tests write to the chain with no partition at once" do
    scoped!()
    assert {{:ok, _}, {:ok, _}} = two_writers()
  end

  defp two_writers do
    parent = self()

    # Each process stands for one async test: its own root and its own sandbox
    # transaction, which holds the chain lock it took until the test ends.
    writer = fn name ->
      spawn(fn ->
        owner = Sandbox.start_owner!(TestRepo, shared: false)
        TestRepo.query!("SET LOCAL lock_timeout = '1s'")

        # A lock timeout raises out of the event write rather than coming back as an error.
        result =
          try do
            Ash.create(Ash.Changeset.for_create(Setting, :create, %{key: name}))
          rescue
            error -> {:error, error}
          end

        send(parent, {name, result})

        receive do
          :release -> Sandbox.stop_owner(owner)
        end
      end)
    end

    first = writer.("first")
    assert_receive {"first", first_result}, 5_000

    second = writer.("second")
    assert_receive {"second", second_result}, 5_000

    for pid <- [first, second], do: send(pid, :release)
    {first_result, second_result}
  end
end
