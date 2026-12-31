package migrations

import (
	"log"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
)

// 7_nebula_network_active drops nebula_networks.active.
//
// The console offered it as "Enable or disable this network overlay", and
// nothing ever read it: an inactive network's hosts kept working. To stop a
// host, deactivate the host.
//
// There is no import here, because an import cannot remove a field. pb-nebula
// must not declare it either (v0.11.0), or it adds the field back at start.
func init() {
	m.Register(func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("nebula_networks")
		if err != nil {
			return err
		}
		f := col.Fields.GetByName("active")
		if f == nil {
			return nil // a new install: schema.json no longer has it
		}
		col.Fields.RemoveById(f.GetId())
		if err := app.Save(col); err != nil {
			return err
		}
		log.Println("✅ Nebula networks no longer have an active flag that did nothing")
		return nil
	}, nil)
}
