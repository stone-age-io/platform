package hooks

import (
	"encoding/json"
	"sort"
	"testing"
)

// The field names GET /api/me/inventory puts on the wire are a cross-repo
// contract: the history service decodes them by name and serves them as the
// labels of stone_thing_info and stone_location_info. A rename would compile
// here and empty every location panel there.
func TestInventoryFieldNames(t *testing.T) {
	full := inventory{
		Organization: "acme",
		Things:       []inventoryThing{{Code: "TP-001", Name: "Probe", Type: "temp-probe", Location: "RM-1", LocationPath: "/BD-1/RM-1/"}},
		Locations:    []inventoryLocation{{Code: "RM-1", Name: "Room 1", Type: "zone", Path: "/BD-1/RM-1/"}},
	}
	var got map[string]any
	raw, _ := json.Marshal(full)
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatal(err)
	}

	assertKeys(t, "top level", got, "locations", "organization", "things")
	assertKeys(t, "a thing", got["things"].([]any)[0].(map[string]any),
		"code", "location", "location_path", "name", "type")
	assertKeys(t, "a location", got["locations"].([]any)[0].(map[string]any),
		"code", "name", "path", "type")
}

// An empty optional field is left out, and a code never is. Empty lists are
// lists, not null, so a reader can range over them without a nil check.
func TestInventoryLeavesOutEmptyFields(t *testing.T) {
	raw, _ := json.Marshal(inventory{
		Organization: "acme",
		Things:       []inventoryThing{{Code: "GW-1"}},
		Locations:    []inventoryLocation{},
	})
	var got map[string]any
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatal(err)
	}
	assertKeys(t, "a bare thing", got["things"].([]any)[0].(map[string]any), "code")
	if locs, ok := got["locations"].([]any); !ok || len(locs) != 0 {
		t.Errorf("locations = %v, want an empty list", got["locations"])
	}
}

func assertKeys(t *testing.T, what string, m map[string]any, want ...string) {
	t.Helper()
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	if len(keys) != len(want) {
		t.Fatalf("%s has fields %v, want %v", what, keys, want)
	}
	for i := range keys {
		if keys[i] != want[i] {
			t.Fatalf("%s has fields %v, want %v", what, keys, want)
		}
	}
}
