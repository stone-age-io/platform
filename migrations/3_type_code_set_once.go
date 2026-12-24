package migrations

import (
	"log"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// 3_type_code_set_once lets a blank thing_types.code or location_types.code be
// set once. Both update rules froze the code even while it was blank, so a type
// saved without one could never get one, and the default subject
// ({thing_type_code}.{thing}) of its Things never resolved.
//
// Rules only: no column changes, so there is nothing to backfill.
func init() {
	m.Register(func(app core.App) error {
		if len(SchemaJSON) == 0 {
			return errNoSchema
		}
		if err := app.ImportCollectionsByMarshaledJSON(SchemaJSON, false); err != nil {
			return err
		}
		log.Println("✅ A blank Thing Type or Location Type code can be set once")
		return nil
	}, nil)
}
