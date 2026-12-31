package migrations_test

import (
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
)

// A new install and an upgraded one both end with an optional email, and an
// upgrade keeps the emails that existing identities have.
func TestIdentityEmailIsOptional(t *testing.T) {
	app := testutil.SetupApp(t)
	names := []string{"nats_users", "nebula_hosts"}
	setRequired := func(name string, required bool) {
		t.Helper()
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			t.Fatal(err)
		}
		col.Fields.GetByName("email").(*core.EmailField).Required = required
		col.Fields.GetByName("emailVisibility").(*core.BoolField).Required = required
		if err := app.Save(col); err != nil {
			t.Fatal(err)
		}
	}
	check := func(when string) {
		t.Helper()
		for _, name := range names {
			col, err := app.FindCollectionByNameOrId(name)
			if err != nil {
				t.Fatal(err)
			}
			if col.Fields.GetByName("email").(*core.EmailField).Required ||
				col.Fields.GetByName("emailVisibility").(*core.BoolField).Required {
				t.Errorf("%s: %s still requires an email", when, name)
			}
		}
	}

	check("new install")
	for _, name := range names {
		setRequired(name, true)
	}
	col, err := app.FindCollectionByNameOrId("nats_users")
	if err != nil {
		t.Fatal(err)
	}
	rec := core.NewRecord(col)
	rec.Id = "keptidentity001" // no hooks below, so nothing generates one
	rec.Set("email", "kept@acme.nats.local")
	rec.SetPassword("probe-password-123")
	if err := app.UnsafeWithoutHooks().SaveNoValidate(rec); err != nil {
		t.Fatal(err)
	}

	const file = "8_identity_sign_in.go"
	if _, err := app.DB().Delete("_migrations", dbx.HashExp{"file": file}).Execute(); err != nil {
		t.Fatal(err)
	}
	if err := app.RunAppMigrations(); err != nil {
		t.Fatal(err)
	}
	check("upgrade")
	if got, err := app.FindRecordById("nats_users", rec.Id); err != nil || got.Email() != "kept@acme.nats.local" {
		t.Errorf("the existing email did not survive the upgrade: %v", err)
	}
}
