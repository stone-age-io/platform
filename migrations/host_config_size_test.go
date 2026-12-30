package migrations_test

import (
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
	"platform/migrations"
)

// The same trap as TestImportWidensUserJWTFields: pb-nebula widens config_yaml
// at start, and a schema.json with a smaller size narrows it again.
func TestImportWidensHostConfig(t *testing.T) {
	app := testutil.SetupApp(t)
	hosts := func() *core.Collection {
		t.Helper()
		col, err := app.FindCollectionByNameOrId("nebula_hosts")
		if err != nil {
			t.Fatal(err)
		}
		return col
	}
	size := func(col *core.Collection) int { return col.Fields.GetByName("config_yaml").(*core.TextField).Max }

	want := size(hosts())
	if want < 200000 {
		t.Fatalf("a new install has config_yaml %d", want)
	}
	col := hosts()
	col.Fields.GetByName("config_yaml").(*core.TextField).Max = 50000
	if err := app.Save(col); err != nil {
		t.Fatal(err)
	}
	if err := app.ImportCollectionsByMarshaledJSON(migrations.SchemaJSON, false); err != nil {
		t.Fatal(err)
	}
	if got := size(hosts()); got != want {
		t.Errorf("after the import config_yaml is %d, want %d", got, want)
	}
}
