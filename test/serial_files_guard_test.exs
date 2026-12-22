# SPDX-FileCopyrightText: 2026 Luke Galea
#
# SPDX-License-Identifier: MIT

defmodule AshEvents.Chain.SerialFilesGuardTest do
  # The checks are ScopedEnv.Guard.Case's (plain file reads, no database). Every list only
  # shrinks: make a file async, or move its write to ScopedEnv.Test, then delete its line.
  use ScopedEnv.Guard.Case,
    # Serial test files when the guard went in.
    serial_seed: ~w(
      test/ash_events/chain/chain_test.exs
      test/ash_events/chain/concurrency_test.exs
      test/ash_events/chain/digest_columns_test.exs
      test/ash_events/chain/lock_key_scope_test.exs
      test/ash_events/chain/retention_test.exs
    )
end
