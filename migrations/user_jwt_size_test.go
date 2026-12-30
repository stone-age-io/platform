package migrations_test

import (
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
	"platform/migrations"
)

// pb-nats widens these two columns at start, before the migrations run. So
// schema.json must carry the same sizes, under the ids of the live fields, or
// the next re-import narrows them again and large credentials stop saving.
func TestImportWidensUserJWTFields(t *testing.T) {
	app := testutil.SetupApp(t)
	sizes := func() (jwt, creds int) {
		t.Helper()
		col, err := app.FindCollectionByNameOrId("nats_users")
		if err != nil {
			t.Fatalf("find nats_users: %v", err)
		}
		return col.Fields.GetByName("jwt").(*core.TextField).Max, col.Fields.GetByName("creds_file").(*core.TextField).Max
	}

	wantJWT, wantCreds := sizes()
	if wantJWT < 60000 || wantCreds < 62000 {
		t.Fatalf("a new install has jwt %d and creds_file %d", wantJWT, wantCreds)
	}

	// The shape of an install from before the change.
	col, err := app.FindCollectionByNameOrId("nats_users")
	if err != nil {
		t.Fatalf("find nats_users: %v", err)
	}
	col.Fields.GetByName("jwt").(*core.TextField).Max = 5000
	col.Fields.GetByName("creds_file").(*core.TextField).Max = 10000
	if err := app.Save(col); err != nil {
		t.Fatalf("narrow the fields: %v", err)
	}

	if err := app.ImportCollectionsByMarshaledJSON(migrations.SchemaJSON, false); err != nil {
		t.Fatalf("import schema.json: %v", err)
	}
	if j, c := sizes(); j != wantJWT || c != wantCreds {
		t.Errorf("after the import jwt is %d and creds_file %d, want %d and %d", j, c, wantJWT, wantCreds)
	}
}
