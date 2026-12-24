package hooks

import (
	"reflect"

	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

const floorplanPositionField = "floorplan_position"

// RegisterFloorplanPosition clears things.floorplan_position when a Thing's
// location changes. The position is pixels on one location's floor plan, so on
// the next location's plan it is a marker in a place nobody chose.
//
// A save that moves the Thing and sets a new position keeps it. A location
// delete unsets the relation through this same hook, so it clears too.
//
// A hook, not the Thing form: stone and the API move Things as well.
// Edge-keyed on Original(), so a record saved twice in memory must be reloaded
// first (hooks/CLAUDE.md).
func RegisterFloorplanPosition(app *pocketbase.PocketBase) {
	app.OnRecordUpdate(thingsCollection).BindFunc(func(e *core.RecordEvent) error {
		orig := e.Record.Original()
		if orig.GetString("location") != e.Record.GetString("location") &&
			reflect.DeepEqual(floorplanPosition(orig), floorplanPosition(e.Record)) {
			e.Record.Set(floorplanPositionField, nil)
		}
		return e.Next()
	})
}

// floorplanPosition decodes the position, so two spellings of one JSON value
// compare equal. Anything unreadable is nil.
func floorplanPosition(rec *core.Record) any {
	var v any
	if err := rec.UnmarshalJSONField(floorplanPositionField, &v); err != nil {
		return nil
	}
	return v
}
