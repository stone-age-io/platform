package hooks

import (
	"context"
	"fmt"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"platform/internal/health"
)

// jetStreamReservationCheck warns when the organizations' NATS accounts reserve
// more JetStream storage than the server has.
//
// A standalone nats-server reserves each account's whole JetStream limit out of
// its own maximum when it loads the account, and refuses JetStream to the
// account that does not fit. The refusal is in the server's log only. That account's clients get "no
// responders" for every KV and stream request, so its twins and its helpdesk
// stop with nothing in the console to say why. The maximum, when nats.conf sets
// none, is 75% of the free disk, so a small disk runs out after a few
// organizations: at 5 GiB each, 22 GB free has room for three.
//
// First-hand: the limits are the account JWTs in this database, the ones this
// platform signs and pushes, and the maximum is the server's own JSZ answer to
// the $SYS credential that nats_trust uses. It counts every active account,
// loaded or not, so it warns before the account that does not fit is loaded.
//
// Which organization is refused depends on load order, so the detail gives
// totals, not names. With no max_file_store, the server enforces no maximum
// while it recovers stored streams at startup, so an account with streams on
// disk is enabled then and keeps its limits. An account loaded later, when its
// first client connects, is the one refused: on the demo box, a new
// organization with no streams yet.
func jetStreamReservationCheck(app core.App, opts ObservabilityOptions) health.Func {
	return func(ctx context.Context) health.Result {
		creds, why := systemUserCreds(app, opts.NatsAccountCollection, opts.NatsUserCollection)
		if creds == "" {
			return health.Skip("cannot test: " + why)
		}
		ceiling, err := health.ServerJetStream(ctx, opts.NatsServerURL, creds, dialTimeout)
		if err != nil {
			// nats_reachable and nats_trust say what is wrong with the server.
			return health.Skip(fmt.Sprintf("cannot ask the NATS server: %v", err))
		}

		accounts, err := app.FindAllRecords(opts.NatsAccountCollection, dbx.HashExp{"active": true})
		if err != nil {
			return health.Skip(fmt.Sprintf("could not read the NATS accounts: %v", err))
		}
		jwts := make([]string, 0, len(accounts))
		for _, a := range accounts {
			jwts = append(jwts, a.GetString("jwt"))
		}
		return jetStreamReservationResult(health.ReserveJetStream(jwts, time.Now()), ceiling)
	}
}

// jetStreamReservationResult compares what the accounts reserve with the
// server's maximum.
func jetStreamReservationResult(r health.JetStreamReservation, c *health.JetStreamCeiling) health.Result {
	switch {
	case c.Disabled:
		return health.Skip("the NATS server runs without JetStream (nats_reachable)")
	case c.Clustered:
		return health.Skip("the NATS server is clustered, and a cluster reserves no account limits up front")
	}

	var over []string
	if r.Store > c.MaxStore {
		over = append(over, fmt.Sprintf("file storage: %s reserved, the server has %s", formatBytes(r.Store), formatBytes(c.MaxStore)))
	}
	if r.Memory > c.MaxMemory {
		over = append(over, fmt.Sprintf("memory: %s reserved, the server has %s", formatBytes(r.Memory), formatBytes(c.MaxMemory)))
	}
	if len(over) > 0 {
		detail := fmt.Sprintf("%d accounts reserve more JetStream than the server has (%s). "+
			"The server refuses JetStream to an account it cannot fit when it loads it, "+
			"and that organization's KV and stream requests answer \"no responders\"",
			r.Accounts, joinPhrases(over))
		return health.Warn(detail,
			"Lower max_jetstream_disk_storage and max_jetstream_memory_storage on the organizations' NATS accounts "+
				"(nats.default_limits sets them for new organizations), or set them to -1, which reserves nothing. "+
				"Or give the server more: max_file_store and max_memory_store in the jetstream block of nats.conf. "+
				"Then restart the NATS server: a refused account tries again only then, or when its own claim is pushed. "+
				"The server log names each refused account: \"insufficient storage resources available (10047)\".")
	}
	return health.OK(fmt.Sprintf("%d accounts reserve %s of %s file storage and %s of %s memory",
		r.Accounts, formatBytes(r.Store), formatBytes(c.MaxStore), formatBytes(r.Memory), formatBytes(c.MaxMemory)))
}

func joinPhrases(p []string) string {
	if len(p) == 2 {
		return p[0] + "; " + p[1]
	}
	return p[0]
}

// formatBytes writes a byte count in binary units, as nats.conf and
// nats.default_limits are usually set.
func formatBytes(n int64) string {
	switch {
	case n >= 1<<30:
		return fmt.Sprintf("%.1f GiB", float64(n)/(1<<30))
	case n >= 1<<20:
		return fmt.Sprintf("%.1f MiB", float64(n)/(1<<20))
	default:
		return fmt.Sprintf("%d B", n)
	}
}
