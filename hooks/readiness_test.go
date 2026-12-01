package hooks_test

import (
	"slices"
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/hooks"
	"platform/internal/testutil"
)

// A database upgraded across the squash keeps the rows of the 52 old
// migrations. They are not a downgrade; a migration from a newer build is.
func TestUnknownMigrationsKnowsTheSquashedRows(t *testing.T) {
	app := testutil.SetupApp(t)

	for _, f := range []string{"initial_schema.go", "schema_update_device_keys.go", "schema_update_stage2.go", "9_from_a_newer_build.go"} {
		if _, err := app.DB().Insert(core.DefaultMigrationsTable, dbx.Params{"file": f, "applied": 1}).Execute(); err != nil {
			t.Fatal(err)
		}
	}

	unknown, err := hooks.UnknownMigrations(app)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(unknown, []string{"9_from_a_newer_build.go"}) {
		t.Fatalf("unknown = %v, want only the newer build's migration", unknown)
	}
}
