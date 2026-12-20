package health

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/nats-io/jwt/v2"
	"github.com/nats-io/nkeys"
)

const gib = int64(1) << 30

// jsWorld is an operator, its $SYS account and user, and tenant accounts with
// JetStream limits, as pb-nats signs them.
type jsWorld struct {
	opJWT, sysPub, sysJWT, sysCreds string
	accounts                        map[string]string // public key -> account JWT
	userCreds                       []string          // one user per tenant account
}

func mintJetStreamWorld(t *testing.T, limits ...jwt.JetStreamLimits) *jsWorld {
	t.Helper()
	okp, _ := nkeys.CreateOperator()
	opub, _ := okp.PublicKey()

	userIn := func(akp nkeys.KeyPair) string {
		ukp, _ := nkeys.CreateUser()
		upub, _ := ukp.PublicKey()
		uc := jwt.NewUserClaims(upub)
		userJWT, err := uc.Encode(akp)
		if err != nil {
			t.Fatalf("encode user: %v", err)
		}
		seed, _ := ukp.Seed()
		raw, err := jwt.FormatUserConfig(userJWT, seed)
		if err != nil {
			t.Fatalf("FormatUserConfig: %v", err)
		}
		return string(raw)
	}

	w := &jsWorld{accounts: map[string]string{}}
	sysKP, _ := nkeys.CreateAccount()
	w.sysPub, _ = sysKP.PublicKey()
	var err error
	if w.sysJWT, err = jwt.NewAccountClaims(w.sysPub).Encode(okp); err != nil {
		t.Fatalf("encode system account: %v", err)
	}
	w.sysCreds = userIn(sysKP)

	oc := jwt.NewOperatorClaims(opub)
	oc.SystemAccount = w.sysPub
	if w.opJWT, err = oc.Encode(okp); err != nil {
		t.Fatalf("encode operator: %v", err)
	}

	for i, l := range limits {
		akp, _ := nkeys.CreateAccount()
		apub, _ := akp.PublicKey()
		ac := jwt.NewAccountClaims(apub)
		ac.Name = fmt.Sprintf("org-%d", i)
		ac.Limits.JetStreamLimits = l
		token, err := ac.Encode(okp)
		if err != nil {
			t.Fatalf("encode account: %v", err)
		}
		w.accounts[apub] = token
		w.userCreds = append(w.userCreds, userIn(akp))
	}
	return w
}

func (w *jsWorld) accountJWTs() []string {
	var out []string
	for _, token := range w.accounts {
		out = append(out, token)
	}
	return out
}

// start runs a standalone operator-mode nats-server with JetStream capped at
// maxStore, and connects one client into every tenant account, which is when
// the server reserves the account's limits.
func (w *jsWorld) start(t *testing.T, maxStore int64) string {
	t.Helper()
	dir := t.TempDir()
	conf := "operator: \"" + w.opJWT + "\"\n" +
		"system_account: " + w.sysPub + "\n" +
		"resolver: MEMORY\n" +
		"resolver_preload: {\n  " + w.sysPub + ": \"" + w.sysJWT + "\"\n"
	for pub, token := range w.accounts {
		conf += "  " + pub + ": \"" + token + "\"\n"
	}
	conf += "}\n" +
		fmt.Sprintf("jetstream: { store_dir: %q, max_file_store: %d, max_memory_store: %d }\n",
			filepath.ToSlash(filepath.Join(dir, "js")), maxStore, 64<<20)

	path := filepath.Join(dir, "nats.conf")
	if err := os.WriteFile(path, []byte(conf), 0o644); err != nil {
		t.Fatalf("write conf: %v", err)
	}
	ns := startOperatorNATSFromConf(t, path)

	for _, creds := range w.userCreds {
		nc, err := connectCreds(ns.ClientURL(), creds, 5*time.Second)
		if err != nil {
			t.Fatalf("connect a tenant user: %v", err)
		}
		t.Cleanup(nc.Close)
	}
	return ns.ClientURL()
}

// enabledAccounts asks the server, as $SYS, how many accounts have JetStream.
func enabledAccounts(t *testing.T, url, sysCreds string) int {
	t.Helper()
	nc, err := connectCreds(url, sysCreds, 5*time.Second)
	if err != nil {
		t.Fatalf("connect as $SYS: %v", err)
	}
	defer nc.Close()
	msg, err := nc.Request("$SYS.REQ.SERVER.PING.JSZ", []byte(`{"accounts":true}`), 5*time.Second)
	if err != nil {
		t.Fatalf("JSZ: %v", err)
	}
	var resp struct {
		Data struct {
			Accounts []json.RawMessage `json:"account_details"`
		} `json:"data"`
	}
	if err := json.Unmarshal(msg.Data, &resp); err != nil {
		t.Fatalf("parse JSZ: %v", err)
	}
	return len(resp.Data.Accounts)
}

// The behaviour nats_jetstream_reservations predicts, against a real server:
// three 1 GiB accounts on a 2.5 GiB server, and the third is refused JetStream.
// If a nats-server release stops reserving account limits, this fails, and the
// check is warning about nothing.
func TestServerRefusesTheAccountThatDoesNotFit(t *testing.T) {
	w := mintJetStreamWorld(t,
		jwt.JetStreamLimits{DiskStorage: gib, MemoryStorage: 1 << 20},
		jwt.JetStreamLimits{DiskStorage: gib, MemoryStorage: 1 << 20},
		jwt.JetStreamLimits{DiskStorage: gib, MemoryStorage: 1 << 20},
	)
	url := w.start(t, gib*5/2)

	if got := enabledAccounts(t, url, w.sysCreds); got != 2 {
		t.Fatalf("the server enabled JetStream for %d accounts, want 2 of 3", got)
	}

	ceiling, err := ServerJetStream(context.Background(), url, w.sysCreds, 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	r := ReserveJetStream(w.accountJWTs(), time.Now())
	if r.Store <= ceiling.MaxStore {
		t.Fatalf("reserved %d, server maximum %d: the prediction must say this does not fit", r.Store, ceiling.MaxStore)
	}
}

// The paired "can", at the boundary: reservations that exactly fill the
// maximum are all enabled, and the prediction agrees.
func TestServerEnablesAccountsThatExactlyFit(t *testing.T) {
	w := mintJetStreamWorld(t,
		jwt.JetStreamLimits{DiskStorage: gib, MemoryStorage: 1 << 20},
		jwt.JetStreamLimits{DiskStorage: gib, MemoryStorage: 1 << 20},
		jwt.JetStreamLimits{DiskStorage: -1, MemoryStorage: -1}, // unlimited reserves nothing
	)
	url := w.start(t, 2*gib)

	if got := enabledAccounts(t, url, w.sysCreds); got != 3 {
		t.Fatalf("the server enabled JetStream for %d accounts, want all 3", got)
	}

	ceiling, err := ServerJetStream(context.Background(), url, w.sysCreds, 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	if ceiling.MaxStore != 2*gib || ceiling.MaxMemory != 64<<20 || ceiling.Disabled || ceiling.Clustered {
		t.Fatalf("ServerJetStream = %+v, want the configured 2 GiB / 64 MiB, standalone", ceiling)
	}
	r := ReserveJetStream(w.accountJWTs(), time.Now())
	if r.Store != ceiling.MaxStore || r.Accounts != 2 {
		t.Fatalf("ReserveJetStream = %+v, want 2 accounts reserving exactly %d", r, ceiling.MaxStore)
	}
}

func TestReserveJetStreamCountsAsTheServerDoes(t *testing.T) {
	okp, _ := nkeys.CreateOperator()
	account := func(edit func(*jwt.AccountClaims)) string {
		akp, _ := nkeys.CreateAccount()
		apub, _ := akp.PublicKey()
		ac := jwt.NewAccountClaims(apub)
		edit(ac)
		token, err := ac.Encode(okp)
		if err != nil {
			t.Fatal(err)
		}
		return token
	}
	now := time.Now()

	got := ReserveJetStream([]string{
		account(func(ac *jwt.AccountClaims) {
			ac.Limits.JetStreamLimits = jwt.JetStreamLimits{DiskStorage: 5 * gib, MemoryStorage: 64 << 20}
		}),
		// Every tier counts. A JWT holds tiers or a global limit, never both.
		account(func(ac *jwt.AccountClaims) {
			ac.Limits.JetStreamTieredLimits = jwt.JetStreamTieredLimits{
				"R1": {DiskStorage: gib, MemoryStorage: -1},
				"R3": {DiskStorage: 2 * gib},
			}
		}),
		// Nothing: JetStream off, unlimited, expired, and not a JWT.
		account(func(ac *jwt.AccountClaims) {}),
		account(func(ac *jwt.AccountClaims) {
			ac.Limits.JetStreamLimits = jwt.JetStreamLimits{DiskStorage: -1, MemoryStorage: -1}
		}),
		account(func(ac *jwt.AccountClaims) {
			ac.Limits.JetStreamLimits = jwt.JetStreamLimits{DiskStorage: gib}
			ac.Expires = now.Add(-time.Hour).Unix()
		}),
		"",
	}, now)

	want := JetStreamReservation{Accounts: 2, Store: 5*gib + 3*gib, Memory: 64 << 20}
	if got != want {
		t.Fatalf("ReserveJetStream = %+v, want %+v", got, want)
	}
}
