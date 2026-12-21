# SPDX-FileCopyrightText: 2026 Luke Galea
#
# SPDX-License-Identifier: MIT

defmodule AshEvents.Chain.LockKeyGenerator do
  @moduledoc """
  The advisory-lock key AshEvents takes before it inserts an event, keyed on the chain
  the event will join.

      event_log do
        advisory_lock_key_generator AshEvents.Chain.LockKeyGenerator
      end

  AshEvents takes `pg_advisory_xact_lock` with this key before it inserts the event,
  in the same transaction. A second writer to the same chain therefore waits until
  the first commits, so the chain trigger always reads the true tail and the chain
  stays linear. Writers to other chains do not wait.

  ## Why not the default key

  `AshEvents.AdvisoryLockKeyGenerator.Default` keys on the tenant of the resource
  being written. The chain is partitioned by the log's partition column, which the
  trigger may take from the event's metadata (`:partition_metadata_key`). The two
  disagree for a resource without attribute multitenancy whose events carry a
  partition value in their metadata: the default key is then the shared default
  integer, and two such writes race the tail of a chain that a tenant-scoped write
  holds a different lock for.

  This generator reads the partition the trigger will use: the metadata key when the
  log has one, otherwise the changeset's tenant.

  ## The key

  The key is the one the default generator gives for the same value, so code that
  holds the default key for a tenant (a migration, a backfill) still serializes with
  the log:

    * a UUID is `[hi, lo]`, the first 32 bits of each half, as the default does;
    * an integer is itself;
    * `nil` (the chain with no partition value) is the log's
      `advisory_lock_key_default`;
    * any other string is `[namespace, :erlang.phash2(value)]`.

  `key_for/2` is public, so a host with its own generator can build on it.

  ## Tests in a database sandbox

  In an Ecto SQL sandbox every test writes in one transaction that is rolled back at its
  end, so a `pg_advisory_xact_lock` it takes is held for the whole test. Every other test
  that writes to the same chain waits for it: above all the chain with no partition value,
  which any write outside a tenant joins. Async tests then run one at a time, or time out.

  With `config :ash_events_chain, scope_locks_to_test_case?: true` (test config only), the
  key is scoped to the test's root process (`scope/1`). Inside one test nothing changes:
  its statements share one sandbox connection, advisory locks are re-entrant per session,
  and the processes it starts through `Task` or `$callers` resolve to the same root, so
  they still share a key. Only the waiting between tests goes away; a sandboxed test never
  commits, so no other test could see its rows anyway.

  The setting is read at run time, so a tier that commits for real (tests of the lock
  itself, of commit order or of crash recovery) turns it off and gets the real key. Never
  set it outside tests: two transactions on one chain would no longer wait for each other.
  """

  use AshEvents.AdvisoryLockKeyGenerator

  import Bitwise

  @namespace 1_394_836_219

  @impl true
  def generate_key!(changeset, default_integer) do
    log = AshEvents.Events.Info.events_event_log!(changeset.resource)

    key =
      log
      |> AshEvents.Chain.Info.spec!()
      |> partition_value(changeset)
      |> key_for(default_integer)

    if Application.get_env(:ash_events_chain, :scope_locks_to_test_case?, false),
      do: scope(key),
      else: key
  end

  @doc """
  Scopes `key` (one integer or two) to the calling test's root process: the last process
  of its `$callers` chain, or the caller itself. See "Tests in a database sandbox".
  """
  @spec scope(integer() | [integer()]) :: [integer()]
  def scope(key) do
    root = List.last(Process.get(:"$callers") || []) || self()
    <<owner::signed-32>> = <<:erlang.phash2(root, 4_294_967_296)::32>>
    scope(key, owner)
  end

  @doc """
  Scopes `key` to `owner`, a signed 32-bit integer: `[owner, folded]`, where `folded` is
  `key` folded to a signed 32-bit integer (an integer xor its two 32-bit halves, `[a, b]` as
  `a xor b`). The same owner and key always give the same result; different owners give
  different ones.
  """
  @spec scope(integer() | [integer()], integer()) :: [integer()]
  def scope(key, owner), do: [owner, fold(key)]

  defp fold([a, b]), do: bxor(a, b)

  defp fold(key) when is_integer(key) do
    <<hi::signed-32, lo::signed-32>> = <<key::signed-64>>
    bxor(hi, lo)
  end

  @doc """
  The partition value the chain trigger will set for an event of `changeset`.
  """
  @spec partition_value(map(), Ash.Changeset.t()) :: term()
  def partition_value(%{partition_metadata_key: nil}, changeset), do: changeset.tenant

  def partition_value(%{partition_metadata_key: key}, changeset) do
    metadata = Map.get(changeset.context, :ash_events_metadata, %{})

    value =
      case Map.fetch(metadata, key) do
        {:ok, value} -> value
        :error -> Enum.find_value(metadata, fn {k, v} -> if to_string(k) == key, do: v end)
      end

    if value == "", do: nil, else: value
  end

  @doc "The advisory key for a partition value. See the moduledoc."
  @spec key_for(term(), integer() | [integer()]) :: integer() | [integer()]
  def key_for(nil, default), do: default
  def key_for(value, _default) when is_integer(value), do: value

  def key_for(value, _default) when is_binary(value) do
    case Ecto.UUID.dump(value) do
      {:ok, <<hi::signed-32, _::binary-size(4), lo::signed-32, _::binary-size(4)>>} -> [hi, lo]
      :error -> [@namespace, :erlang.phash2(value, 2_147_483_647)]
    end
  end

  def key_for(value, default), do: key_for(to_string(value), default)
end
