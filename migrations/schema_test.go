package migrations_test

// Checks on the schema a new database gets from schema.json. Each one guards
// a decision that a later edit to schema.json could undo without an error.

import (
	"sort"
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/testutil"
)

// TestCodeValidatorIsEnforcedOnSave proves PocketBase refuses the write, not
// just that the pattern is declared. A code is a NATS subject token and a DNS
// label, so the rejected values are the ones with consequences.
func TestCodeValidatorIsEnforcedOnSave(t *testing.T) {
	app := testutil.SetupApp(t)

	col, err := app.FindCollectionByNameOrId("thing_types")
	if err != nil {
		t.Fatalf("find thing_types: %v", err)
	}

	rejected := map[string]string{
		"a dot splits the subject token": "cam.042",
		"the NATS one-token wildcard":    "*",
		"a wildcard inside a code":       "cam-*",
		"the NATS tail wildcard":         "cam>",
		"a space breaks the domain name": "cam 042",
		"a leading hyphen":               "-cam042",
		"longer than the RFC 1123 label": strings.Repeat("c", 64),
		"a slash, which MQTT would fold": "cam/042",
		"a dollar, reserved by NATS":     "$JS",
	}
	for why, code := range rejected {
		r := core.NewRecord(col)
		r.Set("name", "probe")
		r.Set("code", code)
		if err := app.Save(r); err == nil {
			t.Errorf("thing_types accepted code %q (%s)", code, why)
		}
	}

	accepted := map[string]string{
		"the stencilled uppercase form": "KC-DC1",
		"the slug form":                 "access-door",
		"an underscore":                 "edge_gateway",
		"digits throughout":             "816",
		"exactly the length limit":      strings.Repeat("c", 63),
	}
	for why, code := range accepted {
		r := core.NewRecord(col)
		r.Set("name", "probe")
		r.Set("code", code)
		if err := app.Save(r); err != nil {
			t.Errorf("thing_types rejected code %q (%s): %v", code, why, err)
		}
	}

	// Blank stays legal: `code` is optional and the unique index is partial
	// (ADR 0002).
	r := core.NewRecord(col)
	r.Set("name", "probe")
	r.Set("code", "")
	if err := app.Save(r); err != nil {
		t.Errorf("thing_types rejected a blank code: %v", err)
	}
}

// The four (organization, code) indexes fold case, so HQ and hq cannot both
// exist in one organization: they would be one subject token to a human and
// one DNS label to Nebula.
func TestCodeIndexesFoldCase(t *testing.T) {
	app := testutil.SetupApp(t)

	for table, name := range map[string]string{
		"things":         "idx_things_org_code",
		"locations":      "idx_locations_org_code",
		"thing_types":    "idx_thing_types_org_code",
		"location_types": "idx_location_types_org_code",
	} {
		var sql string
		if err := app.DB().
			NewQuery("SELECT sql FROM sqlite_master WHERE type = 'index' AND name = {:name}").
			Bind(map[string]any{"name": name}).
			Row(&sql); err != nil {
			t.Fatalf("read index %s on %s: %v", name, table, err)
		}
		if !strings.Contains(sql, "COLLATE NOCASE") {
			t.Errorf("%s is case-sensitive: %s", name, sql)
		}
	}
}

var photoCollections = []string{"things", "locations"}

func photoField(t *testing.T, app *pocketbase.PocketBase, collection string) *core.FileField {
	t.Helper()

	col, err := app.FindCollectionByNameOrId(collection)
	if err != nil {
		t.Fatalf("find %s: %v", collection, err)
	}
	f, ok := col.Fields.GetByName("photo").(*core.FileField)
	if !ok {
		t.Fatalf("%s.photo is missing or is not a file field", collection)
	}
	return f
}

// TestPhotoIsNotSvg pins the mime list: this field is camera output, and SVG
// would re-open the decoder surface that the floor plan field closed.
func TestPhotoIsNotSvg(t *testing.T) {
	app := testutil.SetupApp(t)

	for _, c := range photoCollections {
		for _, mt := range photoField(t, app, c).MimeTypes {
			if mt == "image/svg+xml" {
				t.Errorf("%s.photo accepts SVG; it is a photograph field, not a drawing one", c)
			}
		}
		if len(photoField(t, app, c).MimeTypes) == 0 {
			t.Errorf("%s.photo has an empty mime list, which accepts ANY file", c)
		}
	}
}

// TestPhotoThumbsAreDeclared guards a silent regression: a request for an
// undeclared thumb size quietly serves the full-size original.
func TestPhotoThumbsAreDeclared(t *testing.T) {
	app := testutil.SetupApp(t)

	for _, c := range photoCollections {
		var found bool
		for _, th := range photoField(t, app, c).Thumbs {
			if th == "400x400" {
				found = true
			}
		}
		if !found {
			t.Errorf("%s.photo does not declare the 400x400 thumb the detail views request; "+
				"PocketBase will serve the full-size original instead, with no error", c)
		}
	}
}

// TestEveryFileFieldInTheSchemaIsProtected walks the live schema and fails on
// any unprotected file field, so a new upload field that forgets the flag is a
// red test. If a public upload field is ever wanted, state that decision here.
func TestEveryFileFieldInTheSchemaIsProtected(t *testing.T) {
	app := testutil.SetupApp(t)

	collections, err := app.FindAllCollections()
	if err != nil {
		t.Fatalf("find all collections: %v", err)
	}

	var unprotected []string
	var found int
	for _, col := range collections {
		if col.System {
			continue // PocketBase internals
		}
		for _, field := range col.Fields {
			f, ok := field.(*core.FileField)
			if !ok {
				continue
			}
			found++
			if !f.Protected {
				unprotected = append(unprotected, col.Name+"."+f.Name)
			}
		}
	}

	if found == 0 {
		t.Fatal("found no file fields at all; this test would pass vacuously")
	}
	if len(unprotected) > 0 {
		sort.Strings(unprotected)
		t.Errorf("unprotected file field(s): %v\n"+
			"An unprotected file is served by /api/files to anyone with the URL, with no\n"+
			"auth and no expiry. Set \"protected\": true on it in schema.json.",
			unprotected)
	}
}

// TestReadIndexes checks the live tables, not the collection JSON: an index
// listed in schema.json that never reached SQLite is the failure worth catching.
func TestReadIndexes(t *testing.T) {
	app := testutil.SetupApp(t)

	tableIndexes := func(table string) map[string]bool {
		var rows []struct {
			Name string `db:"name"`
		}
		if err := app.DB().
			NewQuery("SELECT name FROM pragma_index_list({:table})").
			Bind(map[string]any{"table": table}).
			All(&rows); err != nil {
			t.Fatalf("pragma_index_list(%s): %v", table, err)
		}
		out := map[string]bool{}
		for _, r := range rows {
			out[r.Name] = true
		}
		return out
	}

	for table, names := range map[string][]string{
		"things":      {"idx_things_org", "idx_things_location"},
		"locations":   {"idx_locations_org"},
		"nats_users":  {"idx_nats_users_role"},
		"memberships": {"idx_memberships_user_org"},
	} {
		live := tableIndexes(table)
		for _, n := range names {
			if !live[n] {
				t.Errorf("%s: index %s missing", table, n)
			}
		}
	}
}

// TestOrgScopedThingReadUsesAnIndex: the partial UNIQUE (organization, code)
// index, over non-blank codes, cannot serve this query, so without
// idx_things_org it is a full scan.
func TestOrgScopedThingReadUsesAnIndex(t *testing.T) {
	app := testutil.SetupApp(t)

	var plan []struct {
		Detail string `db:"detail"`
	}
	err := app.DB().
		NewQuery("EXPLAIN QUERY PLAN SELECT * FROM things WHERE organization = {:o} ORDER BY created DESC LIMIT 30").
		Bind(map[string]any{"o": "x"}).
		All(&plan)
	if err != nil {
		t.Fatalf("explain: %v", err)
	}

	for _, p := range plan {
		if strings.Contains(p.Detail, "INDEX idx_things_org ") {
			return
		}
	}
	t.Errorf("org-scoped things read does not use idx_things_org; plan: %+v", plan)
}
