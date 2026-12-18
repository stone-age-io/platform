package hooks

import (
	"net/http"
	"sort"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/apis"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// InventoryRoutesOptions names the caller's collection and the organization
// collection, as the other route options do. The locations and type
// collections are the constants in codes.go.
type InventoryRoutesOptions struct {
	ThingCollection string
	OrgCollection   string
}

// RegisterInventoryRoutes serves GET /api/me/inventory: the caller's whole
// organization inventory, as codes, names, types and paths (ADR 0010 in
// platform-docs). The history service calls it once a minute and serves the
// answer for the organization's VictoriaMetrics to scrape.
//
// Thing sessions only, and only a Thing an owner or admin marked
// reads_inventory. leaf-config gates on nothing because everything it serves
// is public trust material or the caller's own credential; the inventory is
// neither. No Thing could read it before this route (a Thing's read rules name
// its own record only), and a sensor keeps its password in plain text in its
// flash, so the grant sits on the one record that uses it, where an owner can
// see it and take it away. things.createRule and updateRule refuse the field
// from a member.
//
// The organization's own active flag is not checked. Suspension withdraws the
// NATS account and nothing else (hooks/CLAUDE.md, 15d): a suspended tenant
// still reads its own inventory in the console, so refusing it here would
// protect nothing.
//
// The answer is a fixed list of fields, built by name. It never carries a
// record id, metadata, a serial, or anything from nats_* or nebula_*, and it
// has no paging. A record with no code is left out, since nothing can address
// it by code. A path is served as stored: under a location made before codes
// (ADR 0003) it carries that location's id as a segment (location_path.go),
// and leaving the path out would empty every path query on the subtree. The
// field names are a cross-repo contract with the history service
// (TestInventoryFieldNames).
func RegisterInventoryRoutes(app *pocketbase.PocketBase, opts InventoryRoutesOptions) {
	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		se.Router.GET("/api/me/inventory", func(re *core.RequestEvent) error {
			if err := requireThing(re, opts.ThingCollection); err != nil {
				return err
			}
			thing := re.Auth // no id parameter to aim elsewhere
			if !thing.GetBool("reads_inventory") {
				return re.ForbiddenError("this thing may not read the inventory: an owner or admin sets reads_inventory on it", nil)
			}
			// The authRule and the tokenKey refresh already end a deactivated
			// Thing's session. Checked again because the flag is cheap to read.
			if !thing.GetBool("active") {
				return re.ForbiddenError("this thing is deactivated", nil)
			}
			// Blank equals blank, so a blank organization must never scope a read.
			orgID := thing.GetString("organization")
			if orgID == "" {
				return re.ForbiddenError("this thing belongs to no organization", nil)
			}
			org, err := re.App.FindRecordById(opts.OrgCollection, orgID)
			if err != nil {
				return re.NotFoundError("organization not found", nil)
			}

			inv, err := readInventory(re.App, opts.ThingCollection, orgID)
			if err != nil {
				return re.Error(http.StatusInternalServerError, "could not read the inventory", err)
			}
			inv.Organization = org.GetString("code")
			return re.JSON(http.StatusOK, inv)
		}).Bind(apis.RequireAuth(opts.ThingCollection))

		return se.Next()
	})
}

// inventory is the answer of GET /api/me/inventory. An empty optional field is
// left out.
type inventory struct {
	Organization string              `json:"organization"`
	Things       []inventoryThing    `json:"things"`
	Locations    []inventoryLocation `json:"locations"`
}

type inventoryThing struct {
	Code         string `json:"code"`
	Name         string `json:"name,omitempty"`
	Type         string `json:"type,omitempty"`
	Location     string `json:"location,omitempty"`
	LocationPath string `json:"location_path,omitempty"`
}

type inventoryLocation struct {
	Code string `json:"code"`
	Name string `json:"name,omitempty"`
	Type string `json:"type,omitempty"`
	Path string `json:"path,omitempty"`
}

// readInventory reads one organization's things, locations and both type
// tables, and resolves each relation to a code. Every query filters by the
// organization, so a relation that points elsewhere resolves to nothing.
func readInventory(app core.App, thingCollection, orgID string) (inventory, error) {
	inOrg := dbx.HashExp{"organization": orgID}

	codes := func(collection string) (map[string]string, error) {
		recs, err := app.FindAllRecords(collection, inOrg)
		if err != nil {
			return nil, err
		}
		m := make(map[string]string, len(recs))
		for _, r := range recs {
			m[r.Id] = r.GetString("code")
		}
		return m, nil
	}
	thingTypes, err := codes(thingTypesCollection)
	if err != nil {
		return inventory{}, err
	}
	locationTypes, err := codes(locationTypesCollection)
	if err != nil {
		return inventory{}, err
	}

	locRecs, err := app.FindAllRecords(locationsCollection, inOrg)
	if err != nil {
		return inventory{}, err
	}
	locByID := make(map[string]*core.Record, len(locRecs))
	inv := inventory{Things: []inventoryThing{}, Locations: []inventoryLocation{}}
	for _, l := range locRecs {
		locByID[l.Id] = l
		if l.GetString("code") == "" {
			continue
		}
		inv.Locations = append(inv.Locations, inventoryLocation{
			Code: l.GetString("code"),
			Name: l.GetString("name"),
			Type: locationTypes[l.GetString("type")],
			Path: l.GetString("path"),
		})
	}

	thingRecs, err := app.FindAllRecords(thingCollection, inOrg)
	if err != nil {
		return inventory{}, err
	}
	for _, t := range thingRecs {
		if t.GetString("code") == "" {
			continue
		}
		it := inventoryThing{
			Code: t.GetString("code"),
			Name: t.GetString("name"),
			Type: thingTypes[t.GetString("type")],
		}
		if l := locByID[t.GetString("location")]; l != nil && l.GetString("code") != "" {
			it.Location = l.GetString("code")
			it.LocationPath = l.GetString("path")
		}
		inv.Things = append(inv.Things, it)
	}

	sort.Slice(inv.Things, func(i, j int) bool { return inv.Things[i].Code < inv.Things[j].Code })
	sort.Slice(inv.Locations, func(i, j int) bool { return inv.Locations[i].Code < inv.Locations[j].Code })
	return inv, nil
}
