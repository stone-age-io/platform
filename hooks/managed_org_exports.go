package hooks

import (
	"encoding/json"
	"fmt"
	"log"
	"strconv"
	"strings"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/router"
)

// ManagedOrgExportsOptions captures the collections and subject space used to
// wire a managed organization's NATS account to the operator hub account.
type ManagedOrgExportsOptions struct {
	OrgCollection     string
	AccountCollection string
	ExportCollection  string
	ImportCollection  string

	// ExportSubject is the app-token subject subtree exported from every
	// managed org's account (must end in ".>", e.g. "helpdesk.>").
	ExportSubject string

	// NatsHosted refuses managed organizations: pb-nats has no account exports
	// at Synadia Cloud.
	NatsHosted bool
}

const managedExportName = "helpdesk-events"

// RegisterManagedOrgExports attaches hooks that keep a managed organization's
// cross-account wiring in sync with its `managed` flag:
//
//   - managed = true  → a stream export of ExportSubject on the org's account,
//     plus an import of it on the operator hub account remapped to an
//     org-prefixed local subject ("helpdesk.>" → "helpdesk.{orgCode}.>").
//     The prefix lives in the hub's signed account JWT, so the org identity
//     on the subject cannot be forged by the publisher.
//   - managed = false (or org deleted) → the pair is removed.
//
// pb-nats owns the rest: its export/import record hooks regenerate and
// republish the affected account JWTs.
func RegisterManagedOrgExports(app *pocketbase.PocketBase, opts ManagedOrgExportsOptions) {
	if opts.NatsHosted {
		// Refused, because the flag would otherwise be stored and do nothing.
		refuse := func(e *core.RecordEvent) error {
			if e.Record.GetBool("managed") {
				return router.NewBadRequestError("Managed organizations need your own NATS servers. They are not available with Synadia Cloud.", nil)
			}
			return e.Next()
		}
		app.OnRecordCreate(opts.OrgCollection).BindFunc(refuse)
		app.OnRecordUpdate(opts.OrgCollection).BindFunc(refuse)
		return
	}

	syncManaged := func(e *core.RecordEvent) error {
		org := e.Record
		// The system org never carries app traffic; the operator org IS the hub.
		if org.GetBool("is_system_org") || org.GetBool("is_operator_org") || org.GetString("name") == "System" {
			return e.Next()
		}
		if org.GetBool("managed") {
			if err := ensureManagedExports(e.App, opts, org); err != nil {
				log.Printf("❌ Failed to provision managed exports for '%s': %v", org.GetString("name"), err)
			}
		} else {
			removeManagedExports(e.App, opts, org)
		}
		return e.Next()
	}

	app.OnRecordAfterCreateSuccess(opts.OrgCollection).BindFunc(syncManaged)
	app.OnRecordAfterUpdateSuccess(opts.OrgCollection).BindFunc(syncManaged)

	// The org's own export cascade-deletes with its account, but the hub-side
	// import would otherwise be orphaned.
	app.OnRecordAfterDeleteSuccess(opts.OrgCollection).BindFunc(func(e *core.RecordEvent) error {
		removeManagedExports(e.App, opts, e.Record)
		return e.Next()
	})
}

// field is one desired value on a managed export/import record. A slice rather
// than a map so a reconcile logs its changed fields in a stable order. The value
// is a string, a bool or a []string (a JSON list such as allowed_importers).
type field struct {
	name  string
	value any
}

// reconcile applies desired values to rec and returns the names of the fields it
// changed. It saves nothing: an empty result lets the caller skip the write, so
// a no-op org update does not churn the account JWT that pb-nats republishes
// whenever an export or import record is saved.
func reconcile(rec *core.Record, desired []field) []string {
	var changed []string
	for _, f := range desired {
		if rec.GetString(f.name) != storedForm(f.value) {
			rec.Set(f.name, f.value)
			changed = append(changed, f.name)
		}
	}
	return changed
}

// storedForm is how a desired value reads back through Record.GetString: a bool
// as "true"/"false", a JSON list as its compact JSON.
func storedForm(v any) string {
	switch v := v.(type) {
	case string:
		return v
	case bool:
		return strconv.FormatBool(v)
	default:
		b, _ := json.Marshal(v)
		return string(b)
	}
}

// privateTo is the desired state that makes an export private to one importer:
// token_req, and the importer's account key in allowed_importers. pb-nats then
// signs the activation token for that one account (pb-nats v0.3.3). A public
// export is readable by every tenant, since an owner may create an import
// naming any account key.
func privateTo(importerPublicKey string) []field {
	return []field{
		{"token_req", true},
		{"allowed_importers", []string{importerPublicKey}},
	}
}

// ensureManagedExports brings the export/import pair for a managed org to its
// desired state: it creates the pair when absent and reconciles it when it has
// drifted. Errors are logged, never fatal; an operator retries by re-saving the
// org once the missing piece (account, hub, key) exists.
//
// Reconcile rather than create-if-missing, because every value in the pair can
// change: the export subject comes from config, the imported account key can
// rotate, and the descriptions embed a renameable org name. A stale
// local_subject is a silent outage: a consumer's helpdesk.*.cmd.tickets.> filter
// keeps matching a subject that no longer carries traffic.
//
// Reconciliation only runs when this hook fires, so a change to the token shape
// must re-save every managed org, in a migration.
func ensureManagedExports(app core.App, opts ManagedOrgExportsOptions, org *core.Record) error {
	account, err := findOrgOwned(app, opts.AccountCollection, org.Id)
	if err != nil {
		return fmt.Errorf("find NATS account: %w", err)
	}
	if account == nil {
		return fmt.Errorf("no NATS account for organization yet")
	}
	publicKey := account.GetString("public_key")
	if publicKey == "" {
		return fmt.Errorf("NATS account has no public key yet")
	}

	operatorOrg, err := findFirst(app, opts.OrgCollection, "is_operator_org = true")
	if err != nil {
		return fmt.Errorf("find operator organization: %w", err)
	}
	if operatorOrg == nil {
		return fmt.Errorf("no operator organization exists (re-run bootstrap with --operator-org)")
	}
	hubAccount, err := findOrgOwned(app, opts.AccountCollection, operatorOrg.Id)
	if err != nil {
		return fmt.Errorf("find operator NATS account: %w", err)
	}
	if hubAccount == nil {
		return fmt.Errorf("operator organization has no NATS account")
	}

	exportCol, err := app.FindCollectionByNameOrId(opts.ExportCollection)
	if err != nil {
		return fmt.Errorf("find export collection: %w", err)
	}
	importCol, err := app.FindCollectionByNameOrId(opts.ImportCollection)
	if err != nil {
		return fmt.Errorf("find import collection: %w", err)
	}

	// account_id and name are the lookup keys, so they are create-only.
	// Everything else is desired state, including `organization`, which the
	// tenant-scoped list rule needs; its reconcile backfills older records.
	hubKey := hubAccount.GetString("public_key")
	if hubKey == "" {
		return fmt.Errorf("operator NATS account has no public key yet")
	}
	exportFields := append([]field{
		{"organization", org.Id},
		{"subject", opts.ExportSubject},
		{"type", "stream"},
		{"description", "Service events exported to the operator hub account"},
	}, privateTo(hubKey)...)

	existingExport, err := findFirst(app, exportCol.Id, "account_id = {:acct} && name = {:name}", dbx.Params{
		"acct": account.Id,
		"name": managedExportName,
	})
	if err != nil {
		return fmt.Errorf("find export: %w", err)
	}
	if existingExport == nil {
		rec := core.NewRecord(exportCol)
		rec.Set("account_id", account.Id)
		rec.Set("name", managedExportName)
		reconcile(rec, exportFields)
		if err := app.Save(rec); err != nil {
			return fmt.Errorf("create export: %w", err)
		}
		log.Printf("✅ Exported '%s' from org '%s'", opts.ExportSubject, org.GetString("name"))
	} else if changed := reconcile(existingExport, exportFields); len(changed) > 0 {
		if err := app.Save(existingExport); err != nil {
			return fmt.Errorf("reconcile export: %w", err)
		}
		log.Printf("✅ Reconciled export for org '%s' (%s)", org.GetString("name"), strings.Join(changed, ", "))
	}

	// The org token on the subject is the organization CODE, not its id (ADR
	// 0002): globally unique, frozen and legible. Provenance comes from this
	// rewrite being operator-signed, never from what the token contains.
	//
	// The record stays NAMED by org.Id. Record identity on the immutable id and
	// the code on the subject is what makes a token change a reconcile rather
	// than a delete-and-recreate: the lookup below still finds imports created
	// under the old token.
	orgCode := org.GetString("code")
	if orgCode == "" {
		return fmt.Errorf("organization has no code yet (run `migrate up`)")
	}

	importName := hubImportName(org.Id)
	localSubject := strings.TrimSuffix(opts.ExportSubject, ".>") + "." + orgCode + ".>"
	importFields := []field{
		{"organization", operatorOrg.Id},
		{"subject", opts.ExportSubject},
		{"account", publicKey},
		{"local_subject", localSubject},
		{"type", "stream"},
		{"description", fmt.Sprintf("Service events from managed org '%s'", org.GetString("name"))},
	}

	existingImport, err := findFirst(app, importCol.Id, "account_id = {:acct} && name = {:name}", dbx.Params{
		"acct": hubAccount.Id,
		"name": importName,
	})
	if err != nil {
		return fmt.Errorf("find hub import: %w", err)
	}
	if existingImport == nil {
		rec := core.NewRecord(importCol)
		rec.Set("account_id", hubAccount.Id)
		rec.Set("name", importName)
		reconcile(rec, importFields)
		if err := app.Save(rec); err != nil {
			return fmt.Errorf("create hub import: %w", err)
		}
		log.Printf("✅ Imported org '%s' events into hub as '%s'", org.GetString("name"), localSubject)
	} else if changed := reconcile(existingImport, importFields); len(changed) > 0 {
		if err := app.Save(existingImport); err != nil {
			return fmt.Errorf("reconcile hub import: %w", err)
		}
		log.Printf("✅ Reconciled hub import for org '%s' (%s)", org.GetString("name"), strings.Join(changed, ", "))
	}

	return nil
}

// removeManagedExports tears down the export/import pair for an org that is
// no longer managed (or was deleted). Missing pieces are silently fine; a
// lookup that fails is logged, since it may leave a piece behind.
func removeManagedExports(app core.App, opts ManagedOrgExportsOptions, org *core.Record) {
	account, err := findOrgOwned(app, opts.AccountCollection, org.Id)
	if err != nil {
		log.Printf("❌ Failed to look up the NATS account of '%s', its export may remain: %v", org.GetString("name"), err)
	}
	if account != nil {
		rec, err := findFirst(app, opts.ExportCollection, "account_id = {:acct} && name = {:name}", dbx.Params{
			"acct": account.Id,
			"name": managedExportName,
		})
		if err != nil {
			log.Printf("❌ Failed to look up the export of '%s', it may remain: %v", org.GetString("name"), err)
		}
		if rec != nil {
			if err := app.Delete(rec); err != nil {
				log.Printf("❌ Failed to delete export for '%s': %v", org.GetString("name"), err)
			} else {
				log.Printf("🗑️ Removed '%s' export from org '%s'", opts.ExportSubject, org.GetString("name"))
			}
		}
	}

	// The import name embeds the org id, so it's findable without the hub account.
	rec, err := findFirst(app, opts.ImportCollection, "name = {:name}", dbx.Params{"name": hubImportName(org.Id)})
	if err != nil {
		log.Printf("❌ Failed to look up the hub import of '%s', it may remain: %v", org.GetString("name"), err)
	}
	if rec != nil {
		if err := app.Delete(rec); err != nil {
			log.Printf("❌ Failed to delete hub import for '%s': %v", org.GetString("name"), err)
		} else {
			log.Printf("🗑️ Removed hub import for org '%s'", org.GetString("name"))
		}
	}
}

func hubImportName(orgID string) string {
	return managedExportName + "-" + orgID
}
