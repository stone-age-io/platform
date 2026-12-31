package hooks

import (
	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
)

// RegisterIdentityPassword gives a new NATS user or Nebula host a random
// password when the request has none.
//
// Nothing signs in as either one: password sign-in is off on both collections.
// They are auth collections because pb-nats and pb-nebula made them so, and
// PocketBase requires a password on every auth record and does not let the
// collection change type. So the caller does not have to invent one, and nobody
// learns the one set here. A password the caller does send is kept.
func RegisterIdentityPassword(app *pocketbase.PocketBase, collections ...string) {
	app.OnRecordCreateRequest(collections...).BindFunc(func(e *core.RecordRequestEvent) error {
		if v, ok := e.Record.GetRaw(core.FieldNamePassword).(*core.PasswordFieldValue); ok && v != nil && v.Plain != "" {
			return e.Next()
		}
		pw, err := randomSecret(32)
		if err != nil {
			return e.InternalServerError("failed to generate credential", err)
		}
		// Set on the record, so PocketBase skips its passwordConfirm check
		// (forms/record_upsert.go, syncPasswordFields).
		e.Record.SetPassword(pw)
		return e.Next()
	})
}
