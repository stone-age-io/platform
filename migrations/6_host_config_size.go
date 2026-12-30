package migrations

import (
	"log"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// 6_host_config_size widens nebula_hosts.config_yaml.
//
// A host config lists every revoked certificate under its CA. One that outgrew
// 50,000 characters could not be saved, and pb-nebula only logged it: the host
// kept its old config and went on accepting the host that was deactivated.
// pb-nebula v0.10.0 widens the column itself at start. It is declared here so
// that this import does not narrow it again.
func init() {
	m.Register(func(app core.App) error {
		if len(SchemaJSON) == 0 {
			return errNoSchema
		}
		if err := app.ImportCollectionsByMarshaledJSON(SchemaJSON, false); err != nil {
			return err
		}
		log.Println("✅ A Nebula host's config has room for a longer blocklist")
		return nil
	}, nil)
}
