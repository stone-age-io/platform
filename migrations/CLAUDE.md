# migrations/CLAUDE.md - schema changes and migrations

Claude Code loads this file when it touches anything under `migrations/`. If
the change touches an API rule, also read `AUTHORIZATION.md` and run
`./scripts/test-authz.sh`.

- **`0_baseline.go` replaces the 52 migrations up to v0.23.x**
  (`plans/migration-squash.md`). A new database imports `schema.json`. A
  database that ran v0.21.0 or later is left as it is. An older one is
  refused with `ErrBelowFloor`. The old migrations, and the worked examples
  named below, are in git: `git show v0.23.0:migrations/<file>`.
- **A new migration's file name must sort after `0_baseline.go` and must not
  start with `schema_update_`.** PocketBase runs migrations in file-name
  order, not by date. The old rows stay in `_migrations`, and
  `migrations.Legacy` tells the `schema_version` readiness check that they are
  known, by that prefix. A new file with the prefix would hide a real
  downgrade from that check.
- **A migration that re-imports `schema.json` opens with
  `if len(SchemaJSON) == 0 { return errNoSchema }`.** Never log and return
  nil: the runner records a nil return as applied, so the import would never
  run again. `TestMigrateUpFailsWithoutSchema`.
- **A schema change needs a new migration.** Editing `schema.json` alone
  reaches new databases only. **A new non-null column with a live rule over it
  needs a backfill in the same migration**: PocketBase bools have no schema
  default, so existing rows land as `false`. Importing
  `authRule: "active = true"` without an `UPDATE` would lock every
  already-provisioned device out of the API on deploy
  (`schema_update_device_active_flag.go`).
- **A backfill of anything pb-nats signs must save through `app.Save`, not
  `UPDATE`.** The row is not the defect; the credentials signed from it are. A
  role update makes pb-nats re-sign every active user holding the role, and a
  plain `UPDATE` fixes the row while every JWT minted from it stays as it was.
  Test it through the real migrations runner, not by calling the body: the
  runner wraps migrations in a transaction, and the re-sign is an
  after-success hook deferred to the commit
  (`schema_update_nats_role_limits.go` and its test). Where a save would only
  fire a hook with nothing to do, `UPDATE` is the right call.
- **`nats_roles` fields come from two places, and `schema.json` must list
  every one pb-nats uses.** pb-nats creates the collection before
  `schema.json` is imported, so a new database gets the library's fields
  regardless; a database older than one of the library's field additions does
  not, and PocketBase silently drops writes to it. Declare a library's field
  with PocketBase's deterministic id (see the last bullet);
  `role_response_fields_test.go` shows how to test it, since a new app passes
  whether or not the field is declared.
- **A re-import cannot REMOVE a field.** `ImportCollectionsByMarshaledJSON`
  with `deleteMissing=false` walks the live collection and re-adds every field
  the import did not carry by id (`core/collection_import.go`). So deleting a
  field from `schema.json` and re-importing logs its ✅ and changes nothing.
  Removal needs an explicit `Fields.RemoveById` + `Save`, keyed on the id.
  `field_removal_test.go` pins both halves against the real importer. Do not
  re-import after the removals in the same migration: the import would
  resurrect them. PocketBase refuses to delete a collection that still has
  relations pointing at it, so a relation INTO a doomed collection goes first
  (`schema_update_drop_message_schemas.go`).
- **A removal migration cannot be tested by `migrate up`.** A new database
  imports the already-thinned `schema.json`, so the migration finds nothing to
  remove and passes. Restore the old shape first through the real importer,
  from a fixture (`drop_contract_layer_test.go` and its `testdata/`).
- **A re-import silently keeps the LIVE field when a name matches and the id
  does not.** `core.ImportCollections` re-adds each existing field the import
  did not carry by id, and `FieldsList.add` then replaces the imported
  definition with the existing one, so the migration logs ✅ and changes
  nothing. **Use PocketBase's deterministic id (`<type>` + crc32 of the field
  name) for anything a library also creates, and diff a real install before
  trusting that a re-import migration did what it says.** Only field
  definitions freeze this way; collection rules are applied normally.
  Changing an id is safe: PocketBase reuses the existing field object rather
  than recreating the column.
