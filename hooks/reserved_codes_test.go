package hooks_test

import (
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
	"platform/migrations"
)

// ADR 0011 rule 4: a channel name is never the code of an organization, a
// Thing or a Location, whatever its case. A managed application tells
// `{app}.{channel}.…` from `{app}.{org}.…` by where the channel sits.
func TestChannelNamesAreRefusedAsCodes(t *testing.T) {
	app := testutil.SetupApp(t)

	newRecord := func(collection string) *core.Record {
		col, err := app.FindCollectionByNameOrId(collection)
		if err != nil {
			t.Fatalf("%s collection: %v", collection, err)
		}
		return core.NewRecord(col)
	}
	owner := newRecord("users")
	owner.Set("email", "reserved-owner@example.test")
	owner.Set("password", "owner-password-123")
	if err := app.Save(owner); err != nil {
		t.Fatal(err)
	}
	newOrg := func(name, code string) *core.Record {
		rec := newRecord("organizations")
		rec.Set("name", name)
		rec.Set("code", code)
		rec.Set("active", true)
		rec.Set("owner", owner.Id)
		return rec
	}
	refused := func(t *testing.T, what string, rec *core.Record) {
		t.Helper()
		err := app.Save(rec)
		if err == nil {
			t.Fatalf("saved %s with code %q", what, rec.GetString("code"))
		}
		if !strings.Contains(err.Error(), "channel names") {
			t.Errorf("%s: error %q does not say why", what, err)
		}
	}

	t.Run("an organization named for a channel", func(t *testing.T) {
		refused(t, "an organization", newOrg("Telemetry", ""))
	})
	t.Run("an organization given a channel as its code", func(t *testing.T) {
		refused(t, "an organization", newOrg("Event Systems", "evt"))
	})

	org := newOrg("Reserved Alpha", "")
	if err := app.Save(org); err != nil {
		t.Fatal(err)
	}

	for _, code := range []string{"cmd", "CMD", "Heartbeat", " evt "} {
		t.Run("location "+code, func(t *testing.T) {
			loc := newRecord("locations")
			loc.Set("name", "Somewhere")
			loc.Set("code", code)
			loc.Set("organization", org.Id)
			refused(t, "a location", loc)
		})
	}

	t.Run("thing telemetry", func(t *testing.T) {
		thing := newRecord("things")
		thing.Set("organization", org.Id)
		thing.Set("name", "Probe")
		thing.Set("code", "Telemetry")
		thing.Set("email", "telemetry@reserved-alpha.thing.local")
		thing.Set("password", "thing-password-123")
		refused(t, "a thing", thing)
	})

	t.Run("a code that only contains a channel name is fine", func(t *testing.T) {
		loc := newRecord("locations")
		loc.Set("name", "Command post")
		loc.Set("code", "cmd-1")
		loc.Set("organization", org.Id)
		if err := app.Save(loc); err != nil {
			t.Fatalf("refused cmd-1: %v", err)
		}
	})
}

// Codes stored before the hooks refused them are reported, not changed: a
// frozen organization code cannot be repaired, so the migration only warns.
// The rows are written with raw SQL, past the hooks, as an old database holds
// them.
func TestReservedCodeRowsFindsStoredChannelNames(t *testing.T) {
	app := testutil.SetupApp(t)

	col, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	owner := core.NewRecord(col)
	owner.Set("email", "sweep-owner@example.test")
	owner.Set("password", "owner-password-123")
	if err := app.Save(owner); err != nil {
		t.Fatal(err)
	}
	orgCol, _ := app.FindCollectionByNameOrId("organizations")
	org := core.NewRecord(orgCol)
	org.Set("name", "Sweep Alpha")
	org.Set("active", true)
	org.Set("owner", owner.Id)
	if err := app.Save(org); err != nil {
		t.Fatal(err)
	}
	locCol, _ := app.FindCollectionByNameOrId("locations")
	for _, code := range []string{"was-fine", "also-fine"} {
		loc := core.NewRecord(locCol)
		loc.Set("name", code)
		loc.Set("code", code)
		loc.Set("organization", org.Id)
		if err := app.Save(loc); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := app.DB().NewQuery("UPDATE locations SET code = 'EVT' WHERE code = 'was-fine'").Execute(); err != nil {
		t.Fatal(err)
	}

	hits := migrations.ReservedCodeRows(app)
	if len(hits) != 1 || !strings.Contains(hits[0], "Location") || !strings.Contains(hits[0], "(EVT)") {
		t.Fatalf("ReservedCodeRows = %v, want one Location (EVT)", hits)
	}
}
