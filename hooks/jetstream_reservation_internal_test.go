package hooks

import (
	"strings"
	"testing"

	"platform/internal/health"
)

// The demo box's numbers: four organizations at the 5 GiB default on a server
// that has 16.5 GiB. Whether the server really refuses the fourth is pinned
// against a real nats-server in internal/health (TestServerRefusesTheAccountThatDoesNotFit).
func TestJetStreamReservationWarnsWhenAccountsDoNotFit(t *testing.T) {
	const gib = int64(1) << 30
	ceiling := &health.JetStreamCeiling{MaxStore: gib * 33 / 2, MaxMemory: gib}

	got := jetStreamReservationResult(health.JetStreamReservation{Accounts: 4, Store: 20 * gib, Memory: 256 << 20}, ceiling)
	if got.State != health.StateWarn {
		t.Fatalf("20 GiB reserved on a 16.5 GiB server: state %q, want warn", got.State)
	}
	for _, want := range []string{"4 accounts", "20.0 GiB reserved", "16.5 GiB", "no responders"} {
		if !strings.Contains(got.Detail, want) {
			t.Errorf("detail %q does not say %q", got.Detail, want)
		}
	}
	if !strings.Contains(got.Fix, "10047") {
		t.Errorf("the fix should name the log line to look for: %q", got.Fix)
	}

	// Memory is reserved the same way.
	if got := jetStreamReservationResult(health.JetStreamReservation{Accounts: 2, Store: gib, Memory: 2 * gib}, ceiling); got.State != health.StateWarn {
		t.Fatalf("2 GiB of memory reserved on a server with 1 GiB: state %q, want warn", got.State)
	}

	// The paired "can": exactly full fits, as it does on the server.
	got = jetStreamReservationResult(health.JetStreamReservation{Accounts: 3, Store: ceiling.MaxStore, Memory: gib}, ceiling)
	if got.State != health.StateOK {
		t.Fatalf("reservations that exactly fill the server: state %q (%s), want ok", got.State, got.Detail)
	}
}

// A cluster reserves nothing up front, so there is nothing to predict there.
func TestJetStreamReservationSkipsWhereNothingIsReserved(t *testing.T) {
	over := health.JetStreamReservation{Accounts: 9, Store: 1 << 40}
	for name, c := range map[string]*health.JetStreamCeiling{
		"clustered": {MaxStore: 1, Clustered: true},
		"disabled":  {Disabled: true},
	} {
		if got := jetStreamReservationResult(over, c); got.State != health.StateSkipped {
			t.Errorf("%s: state %q, want skipped", name, got.State)
		}
	}
}
