# Plan: squash the migrations before 1.0

Status: **in progress.** One PR, released as v0.24.0, the last minor before
1.0. No schema change and no API rule change.

## The problem

`migrations/` holds 52 migrations (`initial_schema.go` and 51
`schema_update_*.go`), plus tests and fixtures for them. Each one was needed
when it shipped. Now they are history: a new database runs all 52 to reach
the shape that `schema.json` already describes, and each test pins a step
that no supported database will take again. Before 1.0 is the only time that
removing them is cheap.

## What was checked

- **`schema.json` alone gives the same database as all 52 migrations.** A
  throwaway test (2026-11-30, v0.23.0) built two new databases with
  `internal/testutil.NewApp`, one with every migration and one with only
  `initial_schema.go`, and compared all 28 collections as JSON (fields,
  rules, indexes, options). 0 differed. No migration creates records.
- **PocketBase runs every pending migration in one pass**, in file-name
  order, and ignores `_migrations` rows for files that no longer exist
  (`core/migrations_runner.go`, v0.41.1).
- **The last migration shipped in v0.21.0** (`schema_update_device_keys.go`).
  Because every pass runs all pending migrations, a database with that row
  has run all 52.

## The design

Delete all 52 files. Add `migrations/0_baseline.go`, which reads two rows in
`_migrations`:

| Rows in `_migrations` | The database | What the baseline does |
| :--- | :--- | :--- |
| `schema_update_device_keys.go` | Existing, v0.21.0 or later | Nothing. The schema is already current. |
| `initial_schema.go`, but not the row above | Existing, older than v0.21.0 | Stops with an error: upgrade to v0.23.x and start it once first. |
| Neither | New | Imports `schema.json`, after the `errNoSchema` check. |

An upgrade from v0.21.0 or later changes one `_migrations` row and nothing
else. The baseline does not re-import `schema.json` on an existing database,
because that would undo any rule an operator changed in the admin UI.

A new migration's file name must sort after `0_baseline.go`.

## Tests

- Delete the tests that rebuild an old shape and run one migration, with
  `testdata/`.
- Keep the tests that check the schema of a new database.
- `baseline_test.go`: a new database, a database at the floor (unchanged),
  and a database older than the floor (refused, and the baseline is not
  recorded).

## Not doing

- **No `migrate history-sync`.** The old rows do no harm.
- **No down migrations.** There were none. Restore from a backup.
- **The guard stays for all of 1.x.** 2.0 can raise the floor.

## Before release

`go test ./...`, `scripts/test-authz.sh`, and `migrate up` on a copy of a
real `pb_data`: the schema must be the same before and after.
