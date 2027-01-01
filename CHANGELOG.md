<!--
SPDX-FileCopyrightText: 2026 Luke Galea

SPDX-License-Identifier: MIT
-->

# Change Log

## Unreleased

- Lock ash 3.43.2 and mint 1.12.2 for this repository's own builds, past their published advisories. The
  requirements in `mix.exs` are unchanged: a host takes the fixes in its own lock.
- Require ash 3.39.1 and update ash_sql, db_connection and yaml_elixir, which clears EEF-CVE-2026-126333, EEF-CVE-2026-135701, EEF-CVE-2026-137159, EEF-CVE-2026-140867, EEF-CVE-2026-128360, EEF-CVE-2026-133555 and EEF-CVE-2026-140436.

### Bug Fixes

- `AshEvents.Chain.Retention.archive/2`: a chain whose verification raises is recorded
  as a `:failed` run with the error as its reason, and every other chain is still
  archived. Before, the exception stopped the whole call.
- `AshEvents.Chain.verify_all/2` with `on_error: :return` verifies every chain even when
  one raises, returning that chain's result with `error:` set. `clean?/1` is false for
  such a result. The default, `:raise`, is unchanged.

### Features

- `scope_locks_to_test_case?` (test config only): `AshEvents.Chain.LockKeyGenerator` scopes
  its key to the calling test's root process, so async tests in a database sandbox stop
  waiting on each other's chain locks; `LockKeyGenerator.scope/1,2`. Off by default, and
  read at run time, so a tier that commits for real turns it off.
- Retention drains a backlog within a bound: `:max_batches` (default 1, as before) and
  `:deadline_ms`. The last step of each chain carries what is still eligible as `backlog`
  in its run's metadata (`Retention.backlog/1`), a verified run that leaves a backlog
  says so in its `reason`, and each chain emits a
  `[:ash_events_chain, :retention, :chain]` telemetry event. `RetentionWorker.run/2`
  returns the backlog.
- `AshEvents.Chain.verify_isolated/3`, verifying one chain and returning a raised
  verification as `{:error, message}`.

- `AshEvents.Chain.Resources` macros a host puts on its own resources:
  `{:chained_log, opts}` on an `AshEvents.EventLog` resource, `{:archive, opts}` for
  the archive table and `{:archive_run, opts}` for the run ledger.
- A per-partition hash chain kept by a Postgres trigger, and an immutability
  trigger that refuses `UPDATE` and `DELETE` except retention's verified move.
- `digest_columns:`, the column list the hash covers, for a host whose existing
  rows were hashed over a different list.
- `AshEvents.Chain.verify/2` and `verify_all/1`, reading the hot table and the
  archive as one chain and continuing across a purge.
- `AshEvents.Chain.Retention`: archive past a hot window (at least 90 days) with a
  verified copy, purge past a configured age (at least 400 days), each step
  recorded in the run ledger.
- `AshEvents.Chain.RetentionWorker`, an Oban worker a host defines and schedules.
- `AshEvents.Chain.LockKeyGenerator`, keying AshEvents' advisory lock on the chain.
