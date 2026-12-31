package migrations

import (
	"log"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// 8_identity_sign_in makes the email of a NATS user and a Nebula host optional.
//
// Nothing signs in as either: password sign-in is off on both collections, and
// a device signs in as its Thing. PocketBase does not let an auth collection
// become a base one, so the columns stay, and hooks/identity_password.go fills
// in the password that PocketBase always requires.
//
// The two fields are edited in place. An import of schema.json would also
// rewrite every other collection.
func init() {
	m.Register(func(app core.App) error {
		for _, name := range []string{"nats_users", "nebula_hosts"} {
			col, err := app.FindCollectionByNameOrId(name)
			if err != nil {
				return err
			}
			if f, ok := col.Fields.GetByName(core.FieldNameEmail).(*core.EmailField); ok {
				f.Required = false
			}
			// Required on a bool means "must be true".
			if f, ok := col.Fields.GetByName(core.FieldNameEmailVisibility).(*core.BoolField); ok {
				f.Required = false
			}
			if err := app.Save(col); err != nil {
				return err
			}
		}
		log.Println("✅ NATS users and Nebula hosts no longer need an email")
		return nil
	}, nil)
}
