package migrations_test

import (
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
)

// An upgrade drops the field and its column and keeps the networks. A new
// install never has it, so the old shape is put back first.
func TestUpgradeDropsTheNetworkActiveFlag(t *testing.T) {
	app := testutil.SetupApp(t)
	networks := func() *core.Collection {
		t.Helper()
		col, err := app.FindCollectionByNameOrId("nebula_networks")
		if err != nil {
			t.Fatal(err)
		}
		return col
	}

	if networks().Fields.GetByName("active") != nil {
		t.Fatal("a new install still has nebula_networks.active")
	}
	col := networks()
	col.Fields.Add(&core.BoolField{Id: "bool1260321794", Name: "active"})
	if err := app.Save(col); err != nil {
		t.Fatal(err)
	}
	net := core.NewRecord(networks())
	net.Set("name", "kept")
	net.Set("active", true)
	if err := app.SaveNoValidate(net); err != nil {
		t.Fatal(err)
	}

	const file = "7_nebula_network_active.go"
	if _, err := app.DB().Delete("_migrations", dbx.HashExp{"file": file}).Execute(); err != nil {
		t.Fatal(err)
	}
	if err := app.RunAppMigrations(); err != nil {
		t.Fatal(err)
	}

	if networks().Fields.GetByName("active") != nil || tableHasColumn(t, app, "nebula_networks", "active") {
		t.Error("the upgrade left nebula_networks.active in place")
	}
	if _, err := app.FindRecordById("nebula_networks", net.Id); err != nil {
		t.Errorf("the network did not survive the upgrade: %v", err)
	}
}
