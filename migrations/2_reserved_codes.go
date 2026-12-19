package migrations

import (
	"log"
	"strings"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	m "ganigeorgiev.com/pocketbase/pocketbase/migrations"
	"github.com/stone-age-io/kit/subjects"
)

// 2_reserved_codes reports any organization, Thing or Location whose code is a
// channel name (ADR 0011 rule 4 in platform-docs). The create hooks refuse such
// codes from now on (hooks/codes.go, hooks/org_code.go); this looks at what is
// already stored.
//
// It warns and carries on, unlike ADR 0002's code backfill, which refused to
// run. A code is frozen once set, and an organization's code can never change,
// so refusing would stop a deployment that nobody could repair. A stored one
// matters only to a managed application, which could misread its subjects.
// A Thing or Location can be recreated with another code (ADR 0003 rule 4).
func init() {
	m.Register(func(app core.App) error {
		for _, hit := range ReservedCodeRows(app) {
			log.Printf("⚠️ %s — its code is a channel name, which a managed application can misread (ADR 0011 rule 4). Recreate it with another code if it is a Thing or Location.", hit)
		}
		return nil
	}, nil)
}

// ReservedCodeRows lists every organization, Thing and Location whose code is
// one of ADR 0008 rule 2's channel names, ignoring case and surrounding space.
// A collection that cannot be read is skipped, so a fresh or partial database
// is not an error here.
func ReservedCodeRows(app core.App) []string {
	words := []any{subjects.Cmd, subjects.Evt, subjects.Heartbeat, subjects.Telemetry}
	var hits []string
	for _, c := range []struct{ collection, label string }{
		{"organizations", "organization"},
		{"things", "Thing"},
		{"locations", "Location"},
	} {
		recs, err := app.FindAllRecords(c.collection,
			dbx.In("LOWER(TRIM([[code]]))", words...))
		if err != nil {
			continue
		}
		for _, r := range recs {
			hits = append(hits, c.label+" "+r.Id+" ("+strings.TrimSpace(r.GetString("code"))+")")
		}
	}
	return hits
}
