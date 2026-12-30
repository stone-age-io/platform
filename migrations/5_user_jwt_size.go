package migrations

import (
	"log"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// 5_user_jwt_size widens nats_users.jwt and nats_users.creds_file.
//
// A user JWT over 5,000 characters could not be saved, and pb-nats only logged
// it: the user kept the credentials from before the role was edited. pb-nats
// v0.9.0 also refuses a role that large, and widens both columns itself at
// start. They are declared here so that this import does not narrow them again.
//
// There is no backfill. A user left with old credentials gets new ones when the
// role is next saved, and re-signing every user on upgrade would make every
// device fetch its credentials again for a case few installs can have.
func init() {
	m.Register(func(app core.App) error {
		if len(SchemaJSON) == 0 {
			return errNoSchema
		}
		if err := app.ImportCollectionsByMarshaledJSON(SchemaJSON, false); err != nil {
			return err
		}
		log.Println("✅ A NATS user's credentials have room for larger roles")
		return nil
	}, nil)
}
