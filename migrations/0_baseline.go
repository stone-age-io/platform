package migrations

import (
	"errors"
	"log"
	"strings"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// SchemaJSON holds the embedded schema.json bytes, set from main.go before app.Start().
var SchemaJSON []byte

// errNoSchema stops a migration that finds SchemaJSON empty. Skipping instead
// would record the migration as applied having done nothing, and it would
// never run again.
var errNoSchema = errors.New("migrations.SchemaJSON is empty: set it from the embedded schema.json before the migrations run")

// ErrBelowFloor stops a database that is older than v0.21.0. The migrations
// that would bring it up to date were squashed into this baseline in v0.24.0.
var ErrBelowFloor = errors.New("this database is older than v0.21.0: upgrade to v0.23.x and start it once, then upgrade to this release")

// The squash (plans/migration-squash.md). Up to v0.23.x the schema came from
// 52 migrations. They are gone, and this one file replaces them:
//
//   - lastLegacy applied: the database ran v0.21.0 or later, which shipped the
//     last of the 52. PocketBase runs every pending migration in one pass, so
//     that row means all 52 ran. The schema is current; do nothing. No
//     re-import either: it would undo rules an operator changed by hand.
//   - firstLegacy applied, lastLegacy not: an existing database older than
//     v0.21.0. Refuse, so it never starts on a schema that only looks right.
//   - neither: a new database. Import schema.json.
//
// A new migration's file name must sort after this one, and must not start
// with schema_update_ (see Legacy).
const (
	firstLegacy = "initial_schema.go"
	lastLegacy  = "schema_update_device_keys.go"
)

func init() {
	m.Register(func(app core.App) error {
		hasLast, err := applied(app, lastLegacy)
		if err != nil {
			return err
		}
		if hasLast {
			log.Println("✅ Baseline: existing database, schema already current")
			return nil
		}

		hasFirst, err := applied(app, firstLegacy)
		if err != nil {
			return err
		}
		if hasFirst {
			return ErrBelowFloor
		}

		if len(SchemaJSON) == 0 {
			return errNoSchema
		}
		if err := app.ImportCollectionsByMarshaledJSON(SchemaJSON, false); err != nil {
			return err
		}
		log.Println("✅ Baseline: schema imported from embedded schema.json")
		return nil
	}, nil)
}

// Legacy reports whether file is one of the 52 migrations squashed into the
// baseline. Their rows stay in _migrations: deleting them would let a v0.23
// binary, restored by mistake, run all 52 again on a current database. So
// anything that compares _migrations with the registered list (the
// schema_version readiness check) must treat these as known.
func Legacy(file string) bool {
	return file == firstLegacy || strings.HasPrefix(file, "schema_update_")
}

// applied reports whether _migrations has a row for file.
func applied(app core.App, file string) (bool, error) {
	var n int
	err := app.DB().Select("count(*)").From(core.DefaultMigrationsTable).
		Where(dbx.HashExp{"file": file}).Row(&n)
	return n > 0, err
}
