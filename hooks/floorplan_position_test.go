package hooks_test

import (
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
)

// TestFloorplanPositionFollowsLocation: a position is pixels on one location's
// plan, so a move clears it unless the same save sets a new one.
func TestFloorplanPositionFollowsLocation(t *testing.T) {
	app := testutil.SetupApp(t)

	create := func(collection string, fields map[string]any) *core.Record {
		t.Helper()
		col, err := app.FindCollectionByNameOrId(collection)
		if err != nil {
			t.Fatalf("%s collection: %v", collection, err)
		}
		rec := core.NewRecord(col)
		rec.Load(fields)
		if err := app.Save(rec); err != nil {
			t.Fatalf("create %s: %v", collection, err)
		}
		return rec
	}
	owner := create("users", map[string]any{"email": "plan-owner@example.test", "password": "owner-password-123"})
	org := create("organizations", map[string]any{"name": "Plan Org", "active": true, "owner": owner.Id})
	first := create("locations", map[string]any{"organization": org.Id, "name": "First"})
	second := create("locations", map[string]any{"organization": org.Id, "name": "Second"})

	at := func(x, y float64) map[string]any { return map[string]any{"x": x, "y": y} }
	thing := create("things", map[string]any{
		"organization": org.Id, "name": "Camera", "location": first.Id,
		"floorplan_position": at(10, 20),
		"email":              "camera@plan.thing.local", "emailVisibility": true, "password": "thing-password-123",
	})
	// Reloaded every time: the hook is edge-keyed on Original().
	reload := func() *core.Record {
		t.Helper()
		rec, err := app.FindRecordById("things", thing.Id)
		if err != nil {
			t.Fatalf("reload: %v", err)
		}
		return rec
	}
	update := func(fields map[string]any) {
		t.Helper()
		rec := reload()
		rec.Load(fields)
		if err := app.Save(rec); err != nil {
			t.Fatalf("update %v: %v", fields, err)
		}
	}
	want := func(what string, pos map[string]any) {
		t.Helper()
		var got map[string]any
		_ = reload().UnmarshalJSONField("floorplan_position", &got)
		if len(got) != len(pos) || got["x"] != pos["x"] || got["y"] != pos["y"] {
			t.Errorf("%s: position = %v, want %v", what, got, pos)
		}
	}

	update(map[string]any{"name": "Dock camera"})
	want("an edit that moves nothing", at(10, 20))

	update(map[string]any{"location": second.Id})
	want("a move", nil)

	update(map[string]any{"location": first.Id, "floorplan_position": at(3, 4)})
	want("a move that sets a new position", at(3, 4))

	// PocketBase unsets the relation through the update hook.
	if err := app.Delete(first); err != nil {
		t.Fatalf("delete the location: %v", err)
	}
	if got := reload().GetString("location"); got != "" {
		t.Fatalf("location = %q after its delete, want blank", got)
	}
	want("the location was deleted", nil)
}
