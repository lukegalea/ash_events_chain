<!--
SPDX-FileCopyrightText: 2026 Luke Galea

SPDX-License-Identifier: MIT
-->

# Archive and retention

The chained log itself is set up as in the [README](../../README.md).

## Archive and run ledger

```elixir
defmodule MyApp.Audit.ArchivedEvent do
  use Ash.Resource,
    domain: MyApp.Audit,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  use AshEvents.Chain.Resources,
      {:archive, log: MyApp.Audit.EventLog, table: "audit_event_archive", repo: MyApp.Repo}

  policies do
    # your read grant
  end
end

defmodule MyApp.Audit.ArchiveRun do
  use MyApp.Platform.Resource, domain: MyApp.Audit

  use AshEvents.Chain.Resources,
      {:archive_run,
       log: MyApp.Audit.EventLog,
       table: "audit_archive_runs",
       repo: MyApp.Repo,
       chain_attribute: :chain_organization_id}

  policies do
    # who may record a retention step, and who may read them
  end
end
```

The archive has the log's columns with the log's types, plus `archived_at`, and no
write actions. Its trigger refuses every `UPDATE`, and a `DELETE` of a row younger
than 400 days. The hot table's trigger allows one `DELETE`: a row older than 90
days with an identical copy already in the archive.

## Retention

```elixir
AshEvents.Chain.Retention.archive(MyApp.Audit.EventLog, actor: system_actor)
AshEvents.Chain.Retention.purge(MyApp.Audit.EventLog, purge_after_days: 2555, actor: system_actor)
```

Or define a worker and put it on your Oban cron:

```elixir
defmodule MyApp.Audit.RetentionWorker do
  use AshEvents.Chain.RetentionWorker,
    log: MyApp.Audit.EventLog,
    otp_app: :my_app,
    actor: {MyApp.SystemActor, :retention, []}
end
```

`:hot_days` cannot be under 90 and `:purge_after_days` cannot be under 400. Purge
never runs unless `:purge_after_days` is set.
