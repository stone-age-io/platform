package migrations

import (
	"log"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// 1_things_reads_inventory adds things.reads_inventory and the member-branch
// terms that keep it owner/admin only (ADR 0010 in platform-docs). The flag
// lets a Thing read its organization's inventory through GET /api/me/inventory
// (hooks/inventory_routes.go).
//
// No backfill. A new bool column lands as false, and false is right for every
// Thing that exists: no Thing could read the inventory before this.
func init() {
	m.Register(func(app core.App) error {
		if len(SchemaJSON) == 0 {
			return errNoSchema
		}
		if err := app.ImportCollectionsByMarshaledJSON(SchemaJSON, false); err != nil {
			return err
		}
		log.Println("✅ things.reads_inventory added (owner/admin only)")
		return nil
	}, nil)
}
