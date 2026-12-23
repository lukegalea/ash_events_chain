<!--
SPDX-FileCopyrightText: 2026 Luke Galea

SPDX-License-Identifier: MIT
-->

# How the chain works

- **The chain.** A `BEFORE INSERT` trigger links every event to the one before it
  in its chain (one chain per tenant, or per whatever column you choose) by storing
  the previous row's hash and the SHA-256 of its own columns. A second trigger
  refuses `UPDATE` and `DELETE` on the table. The one exception is the delete that
  retention makes after archiving a row.
- **The verifier.** `AshEvents.Chain.verify/2` recomputes every hash in SQL and
  reports rows that were altered, removed or inserted with the trigger disabled.
- **Retention.** `AshEvents.Chain.Retention` moves events past a hot window to an
  archive table: verify the chain, copy, compare the copy with the hot rows, then
  delete. Each step is recorded in a run ledger. The verifier reads the hot table
  and the archive as one chain, and continues across a purge from the hash the
  purge recorded.
- **Linear under concurrency.** AshEvents takes an advisory lock before each
  insert. `AshEvents.Chain.LockKeyGenerator` keys that lock on the chain, so writes
  to one chain are serialized and writes to different chains are not.

## What the extension adds

The extension adds `sequence`, the partition column, `previous_hash` and `hash`
(unless you declare them), an index on `[partition, sequence]`, and four custom
statements: the chain function and trigger, and the immutability function and
trigger. Run `mix ash.codegen` to generate the migration.

With `partition_metadata_key:`, the trigger takes the partition from the event's
metadata, so set it there on every audited write, for example in a global change
that puts the tenant into `ash_events_metadata` context.
