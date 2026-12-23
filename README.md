<!--
SPDX-FileCopyrightText: 2026 Luke Galea

SPDX-License-Identifier: MIT
-->

# AshEvents.Chain

<!-- package-card:overview:start -->

Detect edits to an AshEvents log in Postgres: a hash chain on every event, a verifier, and retention that moves old events to an archive without breaking the chain.

- **Status:** early. 0.1.0, git only. ash_enterprise chains its audit log with it.
- **On the [spectrum](https://github.com/lukegalea/ash_enterprise/blob/main/docs/manifesto/08-models-observe-declarations-decide.md#the-spectrum):** underneath it: every rung uses this. It keeps the record that other layers write to honest. It decides nothing.
- **Where it fits:** [the domain map](https://github.com/lukegalea/ash_enterprise/blob/main/docs/DOMAIN-MAP.md).

<!-- package-card:overview:end -->

## The idea in thirty seconds

Add `AshEvents.Chain.Extension` to your event log and `use` the `:chained_log`
macro. Keep your own `postgres` block.

```elixir
defmodule MyApp.Audit.EventLog do
  use Ash.Resource,
    domain: MyApp.Audit,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshEvents.EventLog, AshEvents.Chain.Extension]

  use AshEvents.Chain.Resources,
      {:chained_log,
       partition: :organization_id,
       partition_metadata_key: "organization_id",
       archive_table: "audit_event_archive",
       archive_run: MyApp.Audit.ArchiveRun}

  postgres do
    table "audit_events"
    repo MyApp.Repo
  end

  event_log do
    persist_actor_primary_key :user_id, MyApp.Accounts.User
    advisory_lock_key_generator AshEvents.Chain.LockKeyGenerator
  end

  policies do
    # your read grant
  end
end
```

`archive_table` and `archive_run` name the archive and the run ledger, two more resources that
[Archive and retention](documentation/topics/archive-and-retention.md) defines. The verifier reads both, so leave the
two options out until you add them.

Run `mix ash.codegen` to generate the migration. Then ask whether the log is still what was written:

```elixir
AshEvents.Chain.verify(MyApp.Audit.EventLog, organization_id)
#=> %{partition: "…", anchored_after: nil, checked: 1204,
#     skipped_unchained_prefix: 0, findings: []}

MyApp.Audit.EventLog |> AshEvents.Chain.verify_all() |> AshEvents.Chain.clean?()
#=> true
```

A finding is `%{sequence:, id:, occurred_at:, problem:}`, where `problem` is
`:altered`, `:broken_link` or `:unchained`.

## Installation

Not yet on Hex. As a git dependency:

```elixir
def deps do
  [
    {:ash_events_chain, github: "lukegalea/ash_events_chain"}
  ]
end
```

It needs Elixir `~> 1.20`, ash `~> 3.39`, ash_postgres `~> 2.14`, ash_events `~> 0.8` and Postgres 14 or later
(`CREATE OR REPLACE TRIGGER`); CI tests on Postgres 16. `AshEvents.Chain.RetentionWorker` also needs `oban` in your
application.

## Works with

<!-- package-card:works-with:start -->

| With | You get | How it arrives | Where they join |
|---|---|---|---|
| `ash_events` | The event log that is chained. Appends to one chain take turns, appends to different chains do not. | required dependency | [code](lib/ash_events/chain/extension.ex) |
| `oban` | A retention worker for your cron. | optional dependency | [code](lib/ash_events/chain/retention_worker.ex) |

<!-- package-card:works-with:end -->

## What it adds

<!-- package-card:surfaces:start -->

| Surface | Kind |
|---|---|
| [`AshEvents.Chain.Extension`](lib/ash_events/chain/extension.ex) | extension for the event log |
| [`AshEvents.Chain.Resources`](lib/ash_events/chain/resources.ex) | macros: chained log, archive, run ledger |
| [`AshEvents.Chain.verify/2`, `verify_all`](lib/ash_events/chain.ex) | recompute the hashes and report findings |
| [`AshEvents.Chain.Retention`](lib/ash_events/chain/retention.ex) | archive and purge, with a telemetry event per chain |
| [`AshEvents.Chain.LockKeyGenerator`](lib/ash_events/chain/lock_key_generator.ex) | one advisory lock per chain |

<!-- package-card:surfaces:end -->

## See it working

<!-- package-card:journeys:start -->

- [Approve a waiting task](https://github.com/lukegalea/ash_enterprise/blob/main/docs/journeys/en/approve_a_waiting_task.md)

A worked example that CI runs: [`test/ash_events/chain/chain_test.exs`](test/ash_events/chain/chain_test.exs).

<!-- package-card:journeys:end -->

## What it does not do

<!-- package-card:limits:start -->

- The chain is kept inside your database. Someone who can disable triggers and recompute hashes, or cut rows off the end of a chain, can do so without a finding.
- Purged rows are gone. The verifier continues from the hash the purge recorded.
- It writes no policies. The verifier reads with raw SQL and no actor, so your code decides who sees a report.
- Postgres only. The chain and the immutability rules are database triggers.
- Retention runs only when you call it or schedule the worker, and purge only when you set `:purge_after_days`.

<!-- package-card:limits:end -->

## Guides

- [How the chain works](documentation/topics/how-the-chain-works.md): the triggers, the lock and what the extension adds.
- [Archive and retention](documentation/topics/archive-and-retention.md): the archive, the run ledger, floors and the
  Oban worker.
- [Adopting an existing chain](documentation/topics/adopting-an-existing-chain.md): take over a chain without rehashing.
- [DSL reference](documentation/dsls/DSL-AshEvents.Chain.Extension.md).
- [Usage rules](usage-rules.md): rules for coding agents and hosts.

## Development

`mix test` needs a running Postgres. CI is in [`.github/workflows`](.github/workflows).

## Licence

MIT. See the `LICENSE` file.
