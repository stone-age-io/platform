package hooks_test

import (
	"encoding/json"
	"net/http"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/hooks"
	"platform/internal/testutil"
)

// TestInventoryRoute drives GET /api/me/inventory through the real router. The
// rule half (only an owner or admin sets reads_inventory) is in
// scripts/test-authz.sh section 30, against a live server.
//
// Every "cannot" is paired with a "can" from the same organization.
func TestInventoryRoute(t *testing.T) {
	app := testutil.SetupApp(t)
	acme := newFlagOrg(t, app, "inv-acme", "Acme", map[string]any{"code": "acme"})
	other := newFlagOrg(t, app, "inv-other", "Other", map[string]any{"code": "other"})

	save := func(org *core.Record, collection string, fields map[string]any) *core.Record {
		t.Helper()
		col, err := app.FindCollectionByNameOrId(collection)
		if err != nil {
			t.Fatalf("%s collection: %v", collection, err)
		}
		rec := core.NewRecord(col)
		rec.Set("organization", org.Id)
		for k, v := range fields {
			rec.Set(k, v)
		}
		if err := app.Save(rec); err != nil {
			t.Fatalf("create %s: %v", collection, err)
		}
		return reloadRecord(t, app, collection, rec.Id)
	}
	thing := func(org *core.Record, code string, fields map[string]any) *core.Record {
		t.Helper()
		f := map[string]any{
			"name": "Thing " + code, "code": code, "email": strings.ToLower(code) + "@things.inv.test",
			"emailVisibility": true, "password": "probe-password-123", "active": true,
		}
		for k, v := range fields {
			f[k] = v
		}
		return save(org, "things", f)
	}

	probeType := save(acme, "thing_types", map[string]any{"name": "Temperature probe", "code": "temp-probe"})
	building := save(acme, "location_types", map[string]any{"name": "Building", "code": "building"})
	zone := save(acme, "location_types", map[string]any{"name": "Zone", "code": "zone"})
	bd := save(acme, "locations", map[string]any{"name": "Building 1", "code": "BD-1", "type": building.Id})
	rm := save(acme, "locations", map[string]any{"name": `Room "1"`, "code": "RM-1", "type": zone.Id, "parent": bd.Id})
	probe := thing(acme, "TP-001", map[string]any{
		"type": probeType.Id, "location": rm.Id, "metadata": map[string]any{"serial": "SECRET-SERIAL"},
	})
	reader := thing(acme, "HIST-1", map[string]any{"reads_inventory": true})

	otherLoc := save(other, "locations", map[string]any{"name": "Elsewhere", "code": "OT-L"})
	otherReader := thing(other, "OT-1", map[string]any{"reads_inventory": true, "location": otherLoc.Id})

	owner, err := app.FindFirstRecordByFilter("users", "email = {:e}", map[string]any{"e": "inv-acme-owner@example.test"})
	if err != nil {
		t.Fatalf("acme owner: %v", err)
	}

	api := inventoryRouteAPI(t, app)
	get := func(t *testing.T, as *core.Record) (int, apiResponse, string) {
		t.Helper()
		token := ""
		if as != nil {
			token = authToken(t, reloadRecord(t, app, as.Collection().Name, as.Id))
		}
		code, resp := api.json(t, http.MethodGet, "/api/me/inventory", token, nil)
		raw, _ := json.Marshal(resp)
		return code, resp, string(raw)
	}

	t.Run("a thing with reads_inventory gets its organization", func(t *testing.T) {
		code, resp, raw := get(t, reader)
		if code != http.StatusOK {
			t.Fatalf("GET as the reader: %d %v", code, resp)
		}
		want := map[string]any{
			"organization": "acme",
			"things": []any{
				map[string]any{"code": "HIST-1", "name": "Thing HIST-1"},
				map[string]any{"code": "TP-001", "name": "Thing TP-001", "type": "temp-probe",
					"location": "RM-1", "location_path": "/BD-1/RM-1/"},
			},
			"locations": []any{
				map[string]any{"code": "BD-1", "name": "Building 1", "type": "building", "path": "/BD-1/"},
				map[string]any{"code": "RM-1", "name": `Room "1"`, "type": "zone", "path": "/BD-1/RM-1/"},
			},
		}
		wantRaw, _ := json.Marshal(want)
		if raw != string(wantRaw) {
			t.Errorf("inventory\n got %s\nwant %s", raw, wantRaw)
		}
		for what, s := range map[string]string{
			"a record id": probe.Id, "the location id": rm.Id, "the organization id": acme.Id,
			"metadata": "SECRET-SERIAL", "another organization": "OT-",
		} {
			if strings.Contains(raw, s) {
				t.Errorf("the answer carries %s (%q)", what, s)
			}
		}
	})

	t.Run("another organization gets only its own", func(t *testing.T) {
		code, resp, raw := get(t, otherReader)
		if code != http.StatusOK {
			t.Fatalf("GET as the other reader: %d %v", code, resp)
		}
		if resp["organization"] != "other" || strings.Contains(raw, "acme") || strings.Contains(raw, "TP-001") {
			t.Errorf("the other organization got %s", raw)
		}
	})

	t.Run("a thing without the flag cannot", func(t *testing.T) {
		if code, resp, _ := get(t, probe); code != http.StatusForbidden {
			t.Errorf("GET as a thing without reads_inventory: %d %v, want 403", code, resp)
		}
	})

	t.Run("a console user cannot, even the owner", func(t *testing.T) {
		if code, resp, _ := get(t, owner); code != http.StatusUnauthorized && code != http.StatusForbidden {
			t.Errorf("GET as the owner: %d %v, want 401 or 403", code, resp)
		}
	})

	t.Run("anonymous cannot", func(t *testing.T) {
		if code, resp, _ := get(t, nil); code != http.StatusUnauthorized {
			t.Errorf("anonymous GET: %d %v, want 401", code, resp)
		}
	})

	t.Run("clearing the flag refuses the next call", func(t *testing.T) {
		rec := reloadRecord(t, app, "things", reader.Id)
		rec.Set("reads_inventory", false)
		if err := app.Save(rec); err != nil {
			t.Fatal(err)
		}
		if code, resp, _ := get(t, reader); code != http.StatusForbidden {
			t.Errorf("GET after the flag was cleared: %d %v, want 403", code, resp)
		}
		rec = reloadRecord(t, app, "things", reader.Id)
		rec.Set("reads_inventory", true)
		if err := app.Save(rec); err != nil {
			t.Fatal(err)
		}
		if code, resp, _ := get(t, reader); code != http.StatusOK {
			t.Errorf("GET after the flag was set again: %d %v, want 200", code, resp)
		}
	})

	t.Run("a deactivated thing cannot", func(t *testing.T) {
		rec := reloadRecord(t, app, "things", otherReader.Id)
		rec.Set("active", false)
		if err := app.Save(rec); err != nil {
			t.Fatal(err)
		}
		if code, resp, _ := get(t, otherReader); code != http.StatusForbidden {
			t.Errorf("GET as a deactivated thing: %d %v, want 403", code, resp)
		}
	})
}

func inventoryRouteAPI(t *testing.T, app *pocketbase.PocketBase) *recordAPI {
	t.Helper()
	hooks.RegisterInventoryRoutes(app, hooks.InventoryRoutesOptions{
		ThingCollection: "things",
		OrgCollection:   "organizations",
	})
	r, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("build router: %v", err)
	}
	se := &core.ServeEvent{App: app, Router: r}
	if err := app.OnServe().Trigger(se, func(e *core.ServeEvent) error { return nil }); err != nil {
		t.Fatalf("bind routes: %v", err)
	}
	mux, err := r.BuildMux()
	if err != nil {
		t.Fatalf("build mux: %v", err)
	}
	return &recordAPI{mux: mux}
}
