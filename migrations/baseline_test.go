package migrations_test

import (
	"encoding/json"
	"errors"
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
	"platform/migrations"
)

const baseline = "0_baseline.go"

// asExisting makes a new database look like one that came up through the old
// migrations: the baseline's row goes, and the given legacy rows appear.
func asExisting(t *testing.T, app core.App, legacy ...string) {
	t.Helper()
	if _, err := app.DB().Delete(core.DefaultMigrationsTable, dbx.HashExp{"file": baseline}).Execute(); err != nil {
		t.Fatal(err)
	}
	for _, f := range legacy {
		if _, err := app.DB().Insert(core.DefaultMigrationsTable, dbx.Params{"file": f, "applied": 1}).Execute(); err != nil {
			t.Fatal(err)
		}
	}
}

func hasRow(t *testing.T, app core.App, file string) bool {
	t.Helper()
	var n int
	if err := app.DB().Select("count(*)").From(core.DefaultMigrationsTable).
		Where(dbx.HashExp{"file": file}).Row(&n); err != nil {
		t.Fatal(err)
	}
	return n > 0
}

func schemaDump(t *testing.T, app core.App) string {
	t.Helper()
	cols, err := app.FindAllCollections()
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(cols)
	if err != nil {
		t.Fatal(err)
	}
	return string(raw)
}

// A new database gets every collection in schema.json from the baseline.
func TestBaselineImportsANewDatabase(t *testing.T) {
	app := testutil.SetupApp(t)

	if !hasRow(t, app, baseline) {
		t.Fatal("the baseline did not record itself on a new database")
	}
	var want []struct {
		Name string `json:"name"`
	}
	if err := json.Unmarshal(migrations.SchemaJSON, &want); err != nil {
		t.Fatal(err)
	}
	if len(want) == 0 {
		t.Fatal("schema.json lists no collections")
	}
	for _, c := range want {
		if _, err := app.FindCollectionByNameOrId(c.Name); err != nil {
			t.Errorf("collection %s from schema.json is missing", c.Name)
		}
	}
}

// A database that ran v0.21.0 or later is current. The baseline records
// itself and changes nothing, so a rule an operator changed survives.
func TestBaselineLeavesACurrentDatabaseAlone(t *testing.T) {
	app := testutil.SetupApp(t)
	asExisting(t, app, "initial_schema.go", "schema_update_device_keys.go")

	col, err := app.FindCollectionByNameOrId("things")
	if err != nil {
		t.Fatal(err)
	}
	changed := "@request.auth.id != '' && id = 'operator-edited'"
	col.ListRule = &changed
	if err := app.Save(col); err != nil {
		t.Fatal(err)
	}
	before := schemaDump(t, app)

	if _, err := core.NewMigrationsRunner(app, core.AppMigrations).Up(); err != nil {
		t.Fatalf("migrate up on a current database: %v", err)
	}
	if !hasRow(t, app, baseline) {
		t.Error("the baseline did not record itself")
	}
	if after := schemaDump(t, app); after != before {
		t.Error("the baseline changed the schema of a current database")
	}
}

// A database older than v0.21.0 is refused, and nothing is recorded, so the
// same error comes back on every start until it is upgraded the right way.
func TestBaselineRefusesADatabaseBelowTheFloor(t *testing.T) {
	for name, legacy := range map[string][]string{
		"some migrations, not the last":     {"initial_schema.go", "schema_update_stage2.go"},
		"only the first, before any update": {"initial_schema.go"},
	} {
		t.Run(name, func(t *testing.T) {
			app := testutil.SetupApp(t)
			asExisting(t, app, legacy...)

			_, err := core.NewMigrationsRunner(app, core.AppMigrations).Up()
			if !errors.Is(err, migrations.ErrBelowFloor) {
				t.Fatalf("want ErrBelowFloor, got %v", err)
			}
			if hasRow(t, app, baseline) {
				t.Error("a refused baseline was recorded as applied")
			}
		})
	}
}
