package hooks_test

import (
	"regexp"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
)

var bareGenerated = regexp.MustCompile(`^[3-9A-HJ-NP-Y]{3}-[3-9A-HJ-NP-Y]{3}$`)

// TestCodes covers ADR 0003 against a real PocketBase: generated codes, the
// type prefix, the separate prefix sets, and case-insensitive uniqueness. The
// type freeze is an API rule, which app.Save bypasses, so it lives in
// scripts/test-authz.sh instead.
func TestCodes(t *testing.T) {
	app := testutil.SetupApp(t)

	newRecord := func(collection string) *core.Record {
		col, err := app.FindCollectionByNameOrId(collection)
		if err != nil {
			t.Fatalf("%s collection: %v", collection, err)
		}
		return core.NewRecord(col)
	}
	mustSave := func(t *testing.T, what string, rec *core.Record) *core.Record {
		t.Helper()
		if err := app.Save(rec); err != nil {
			t.Fatalf("create %s: %v", what, err)
		}
		return rec
	}

	owner := newRecord("users")
	owner.Set("email", "codes-owner@example.test")
	owner.Set("password", "owner-password-123")
	mustSave(t, "owner", owner)

	newOrg := func(name string) *core.Record {
		rec := newRecord("organizations")
		rec.Set("name", name)
		rec.Set("active", true)
		rec.Set("owner", owner.Id)
		return mustSave(t, "org "+name, rec)
	}
	org := newOrg("Codes Alpha")
	other := newOrg("Codes Beta")

	newType := func(collection, name, code, prefix string, orgRec *core.Record) *core.Record {
		rec := newRecord(collection)
		rec.Set("name", name)
		rec.Set("code", code)
		rec.Set("prefix", prefix)
		rec.Set("organization", orgRec.Id)
		return rec
	}
	newLocation := func(name, code, typeID string, orgRec *core.Record) *core.Record {
		rec := newRecord("locations")
		rec.Set("name", name)
		rec.Set("code", code)
		rec.Set("type", typeID)
		rec.Set("organization", orgRec.Id)
		return rec
	}

	building := mustSave(t, "location type", newType("location_types", "Building", "building", "BLD", org))
	camera := mustSave(t, "thing type", newType("thing_types", "Camera", "ip_camera", "CA", org))
	otherBuilding := mustSave(t, "other org's type", newType("location_types", "Building", "building", "BLD", other))

	t.Run("a blank location code is generated under the type prefix", func(t *testing.T) {
		loc := mustSave(t, "location", newLocation("Warehouse", "", building.Id, org))
		code := loc.GetString("code")
		if !strings.HasPrefix(code, "BLD-") || !bareGenerated.MatchString(strings.TrimPrefix(code, "BLD-")) {
			t.Fatalf("generated code = %q, want BLD-XXX-XXX", code)
		}
	})

	t.Run("an untyped record gets a bare code", func(t *testing.T) {
		loc := mustSave(t, "location", newLocation("Yard", "", "", org))
		if code := loc.GetString("code"); !bareGenerated.MatchString(code) {
			t.Fatalf("generated code = %q, want XXX-XXX", code)
		}
	})

	t.Run("a supplied code is kept exactly as typed", func(t *testing.T) {
		loc := mustSave(t, "location", newLocation("Room", "rm-204", building.Id, org))
		if got := loc.GetString("code"); got != "rm-204" {
			t.Fatalf("code = %q, want the installer's rm-204 untouched", got)
		}
	})

	t.Run("a blank thing code is generated under the type prefix", func(t *testing.T) {
		thing := newRecord("things")
		thing.Set("organization", org.Id)
		thing.Set("name", "Dock Camera")
		thing.Set("type", camera.Id)
		thing.Set("email", "dock-camera@codes.thing.local")
		thing.Set("emailVisibility", true)
		thing.Set("password", "thing-password-123")
		mustSave(t, "thing", thing)
		if code := thing.GetString("code"); !strings.HasPrefix(code, "CA-") {
			t.Fatalf("generated code = %q, want CA-XXX-XXX", code)
		}
	})

	t.Run("a type from another organization is refused, not treated as untyped", func(t *testing.T) {
		loc := newLocation("Borrowed", "", otherBuilding.Id, org)
		if err := app.Save(loc); err == nil {
			t.Fatalf("saved a location typed with another organization's type; code %q", loc.GetString("code"))
		}
	})

	t.Run("codes that differ only by case cannot coexist", func(t *testing.T) {
		mustSave(t, "location", newLocation("HQ lower", "hq", "", org))
		if err := app.Save(newLocation("HQ upper", "HQ", "", org)); err == nil {
			t.Fatal("saved HQ beside hq in the same organization")
		}
		// The scoping is per organization.
		mustSave(t, "other org location", newLocation("HQ elsewhere", "HQ", "", other))
	})

	t.Run("a thing prefix cannot repeat a location prefix", func(t *testing.T) {
		if err := app.Save(newType("thing_types", "Beacon", "beacon", "BLD", org)); err == nil {
			t.Fatal("saved thing type prefix BLD while a location type holds it")
		}
		if err := app.Save(newType("location_types", "Cabinet", "cabinet", "CA", org)); err == nil {
			t.Fatal("saved location type prefix CA while a thing type holds it")
		}
		// Paired: another org's location type holds BLD too, and a new prefix is fine.
		mustSave(t, "fresh prefix", newType("thing_types", "Sensor", "sensor", "SN", org))
	})

	t.Run("an update cannot move a prefix into the other set", func(t *testing.T) {
		camera.Set("prefix", "BLD")
		if err := app.Save(camera); err == nil {
			t.Fatal("updated a thing type prefix to one a location type holds")
		}
		camera.Set("prefix", "CAM")
		mustSave(t, "prefix change", camera)
	})

	t.Run("a prefix outside ^[A-Z]{1,4}$ is refused by the field", func(t *testing.T) {
		for _, bad := range []string{"ca", "C4", "CAMER"} {
			if err := app.Save(newType("thing_types", "Bad "+bad, "bad_"+strings.ToLower(bad), bad, org)); err == nil {
				t.Errorf("saved prefix %q", bad)
			}
		}
	})

	// Reloaded before every update: the guard is edge-keyed on Original(),
	// which a record saved twice in memory does not refresh (hooks/CLAUDE.md).
	t.Run("a thing type in use keeps its subject prefix", func(t *testing.T) {
		gate := mustSave(t, "gate type", newType("thing_types", "Gate", "gate", "GT", org))
		reload := func() *core.Record {
			t.Helper()
			rec, err := app.FindRecordById("thing_types", gate.Id)
			if err != nil {
				t.Fatalf("reload gate type: %v", err)
			}
			return rec
		}

		unused := reload()
		unused.Set("subject_prefix", "gate.{thing}")
		mustSave(t, "a prefix on a type no Thing uses", unused)

		thing := newRecord("things")
		thing.Set("organization", org.Id)
		thing.Set("name", "North Gate")
		thing.Set("type", gate.Id)
		thing.Set("email", "north-gate@codes.thing.local")
		thing.Set("emailVisibility", true)
		thing.Set("password", "thing-password-123")
		mustSave(t, "thing of the gate type", thing)

		used := reload()
		used.Set("subject_prefix", "door.{thing}")
		if err := app.Save(used); err == nil {
			t.Fatal("changed the subject prefix of a type a Thing uses: every subject of that Thing moved")
		}
		cleared := reload()
		cleared.Set("subject_prefix", "")
		if err := app.Save(cleared); err == nil {
			t.Fatal("cleared the subject prefix of a type a Thing uses: its subjects moved to the default")
		}

		// Paired: the same record still takes an edit that moves no subject.
		renamed := reload()
		renamed.Set("name", "Gate (north side)")
		mustSave(t, "a rename of a type in use", renamed)
		if got := reload().GetString("subject_prefix"); got != "gate.{thing}" {
			t.Errorf("subject_prefix = %q after the refusals, want gate.{thing}", got)
		}
	})

	find := func(t *testing.T, collection, id string) *core.Record {
		t.Helper()
		rec, err := app.FindRecordById(collection, id)
		if err != nil {
			t.Fatalf("reload %s: %v", collection, err)
		}
		return rec
	}
	newThing := func(name, email, typeID string) *core.Record {
		rec := newRecord("things")
		rec.Set("organization", org.Id)
		rec.Set("name", name)
		rec.Set("type", typeID)
		rec.Set("email", email+"@codes.thing.local")
		rec.Set("emailVisibility", true)
		rec.Set("password", "thing-password-123")
		return rec
	}

	// A delete would blank the frozen relation, and a blank type may be set again.
	t.Run("a type in use is not deleted", func(t *testing.T) {
		pump := mustSave(t, "pump type", newType("thing_types", "Pump", "pump", "PU", org))
		thing := mustSave(t, "pump", newThing("Pump 1", "pump-1", pump.Id))
		if err := app.Delete(find(t, "thing_types", pump.Id)); err == nil {
			t.Fatal("deleted a thing type a Thing uses")
		}
		if got := find(t, "things", thing.Id).GetString("type"); got != pump.Id {
			t.Fatalf("the Thing's type = %q after the refusal, want %q", got, pump.Id)
		}

		floor := mustSave(t, "floor type", newType("location_types", "Floor", "floor", "FL", org))
		loc := mustSave(t, "floor", newLocation("Floor 1", "", floor.Id, org))
		if err := app.Delete(find(t, "location_types", floor.Id)); err == nil {
			t.Fatal("deleted a location type a Location uses")
		}

		// Paired: the same two types go once nothing uses them.
		for _, rec := range []*core.Record{thing, loc, pump, floor} {
			if err := app.Delete(rec); err != nil {
				t.Errorf("delete %s %q once unused: %v", rec.Collection().Name, rec.GetString("name"), err)
			}
		}
	})

	t.Run("an operation in use keeps its suffix, and is not deleted while linked", func(t *testing.T) {
		newOp := func(name string) *core.Record {
			rec := newRecord("thing_type_operations")
			rec.Set("organization", org.Id)
			rec.Set("name", name)
			rec.Set("capability", "publish")
			rec.Set("subject_suffix", "evt."+name)
			return mustSave(t, "operation "+name, rec)
		}
		op, spare := newOp("opened"), newOp("closed")
		reload := func() *core.Record { return find(t, "thing_type_operations", op.Id) }

		// Linked second, so the lookup must match any link and not the first.
		hatch := newType("thing_types", "Hatch", "hatch", "HT", org)
		hatch.Set("operations", []string{spare.Id, op.Id})
		mustSave(t, "hatch type", hatch)

		early := reload()
		early.Set("subject_suffix", "evt.open")
		mustSave(t, "a suffix no Thing uses yet", early)

		thing := mustSave(t, "hatch", newThing("Hatch 1", "hatch-1", hatch.Id))

		moved := reload()
		moved.Set("subject_suffix", "evt.moved")
		if err := app.Save(moved); err == nil {
			t.Fatal("changed the suffix of an operation a Thing uses: that subject moved")
		}
		described := reload()
		described.Set("description", "The hatch opened.")
		mustSave(t, "an edit that moves no subject", described)

		if err := app.Delete(thing); err != nil {
			t.Fatalf("delete the hatch: %v", err)
		}
		if err := app.Delete(reload()); err == nil {
			t.Fatal("deleted an operation a Thing Type links")
		}
		unlinked := find(t, "thing_types", hatch.Id)
		unlinked.Set("operations", []string{spare.Id})
		mustSave(t, "the type without the operation", unlinked)
		if err := app.Delete(reload()); err != nil {
			t.Errorf("delete the operation once unlinked: %v", err)
		}
	})
}
