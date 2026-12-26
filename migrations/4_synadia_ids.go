package migrations

import (
	"log"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// 4_synadia_ids adds the fields pb-nats uses when Synadia Cloud runs the NATS
// servers: synadia_account_id and synadia_key_group_id on nats_accounts (hidden),
// and synadia_account_id on nats_publish_queue.
//
// pb-nats adds them itself at start, with the same ids. They are declared here so
// that schema.json lists every field in use. Empty on a self-operated install, so
// there is nothing to backfill, and no API rule changes.
func init() {
	m.Register(func(app core.App) error {
		if len(SchemaJSON) == 0 {
			return errNoSchema
		}
		if err := app.ImportCollectionsByMarshaledJSON(SchemaJSON, false); err != nil {
			return err
		}
		log.Println("✅ NATS accounts can name an account at Synadia Cloud")
		return nil
	}, nil)
}
