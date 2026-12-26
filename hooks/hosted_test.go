package hooks_test

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"github.com/nats-io/nkeys"
	pbnats "github.com/skeeeon/pb-nats"

	"platform/hooks"
	"platform/internal/health"
	"platform/internal/testutil"
)

// fakeSynadia answers the calls that creating an account makes. pb-nats tests
// the backend itself against a real nats-server (its fakecloud_test.go), so this
// only has to let the platform's own hooks run.
type fakeSynadia struct {
	planFull atomic.Bool
	created  atomic.Int32
	delay    atomic.Int64 // of an account create
}

func startFakeSynadia(t *testing.T) (*fakeSynadia, pbnats.SynadiaOptions) {
	t.Helper()
	f := &fakeSynadia{}
	reply := func(w http.ResponseWriter, code int, body map[string]any) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(code)
		_ = json.NewEncoder(w).Encode(body)
	}
	newKey := func() (pub, seed string) {
		kp, err := nkeys.CreateAccount()
		if err != nil {
			panic(err)
		}
		pub, _ = kp.PublicKey()
		s, _ := kp.Seed()
		return pub, string(s)
	}

	mux := http.NewServeMux()
	const api = "/api/core/beta"
	mux.HandleFunc("GET "+api+"/systems/{id}", func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer test-token" {
			http.Error(w, "no token", http.StatusUnauthorized)
			return
		}
		reply(w, 200, map[string]any{"id": r.PathValue("id")})
	})
	mux.HandleFunc("POST "+api+"/systems/{id}/accounts", func(w http.ResponseWriter, _ *http.Request) {
		time.Sleep(time.Duration(f.delay.Load()))
		if f.planFull.Load() {
			http.Error(w, "the plan allows no more accounts", http.StatusForbidden)
			return
		}
		pub, _ := newKey()
		reply(w, 201, map[string]any{"id": fmt.Sprintf("acc%d", f.created.Add(1)), "name": "n", "account_public_key": pub, "jwt": ""})
	})
	mux.HandleFunc("POST "+api+"/accounts/{id}/account-sk-groups", func(w http.ResponseWriter, r *http.Request) {
		_, seed := newKey()
		reply(w, 201, map[string]any{"id": "sk-" + r.PathValue("id"), "seed": seed, "disabled": false})
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected call to Synadia: %s %s", r.Method, r.URL.Path)
		http.NotFound(w, r)
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	return f, pbnats.SynadiaOptions{SystemID: "sys1", APIToken: "test-token", BaseURL: srv.URL}
}

func TestHostedOrganizations(t *testing.T) {
	cloud, synadia := startFakeSynadia(t)
	app := testutil.SetupHostedApp(t, synadia)

	account := func(t *testing.T, org *core.Record) *core.Record {
		t.Helper()
		rec, _ := app.FindFirstRecordByFilter("nats_accounts", "organization = {:o}", dbx.Params{"o": org.Id})
		return rec
	}

	acme := newFlagOrg(t, app, "acme", "Acme", nil)
	if a := account(t, acme); a == nil || a.GetString("synadia_account_id") != "acc1" {
		t.Fatalf("a new organization should get an account at Synadia, got %v", a)
	}

	t.Run("two saves at once make one account", func(t *testing.T) {
		cloud.planFull.Store(true)
		org := core.NewRecord(acme.Collection())
		org.Set("name", "Twice")
		org.Set("active", true)
		org.Set("owner", acme.GetString("owner"))
		_ = app.Save(org) // saved, without an account
		cloud.planFull.Store(false)
		cloud.delay.Store(int64(300 * time.Millisecond))
		defer cloud.delay.Store(0)

		errs := make(chan error, 2)
		for range 2 {
			rec, err := app.FindRecordById("organizations", org.Id)
			if err != nil {
				t.Fatal(err)
			}
			go func() { errs <- app.Save(rec) }()
		}
		for range 2 {
			if err := <-errs; err != nil {
				t.Error(err)
			}
		}
		rows, err := app.FindRecordsByFilter("nats_accounts", "organization = {:o}", "", 0, 0, dbx.Params{"o": org.Id})
		if err != nil || len(rows) != 1 {
			t.Errorf("%d accounts (%v), want 1", len(rows), err)
		}
	})

	t.Run("a full plan is reported, and saving again retries", func(t *testing.T) {
		cloud.planFull.Store(true)
		org := core.NewRecord(acme.Collection())
		org.Set("name", "Too Many")
		org.Set("active", true)
		org.Set("owner", acme.GetString("owner"))
		err := app.Save(org)
		if err == nil || !strings.Contains(err.Error(), "the plan allows no more accounts") {
			t.Fatalf("want Synadia's own message, got: %v", err)
		}
		if !strings.Contains(err.Error(), "save it again") {
			t.Errorf("the error should say the organization exists and how to retry, got: %v", err)
		}
		if account(t, org) != nil {
			t.Fatal("an account row was stored without an account at Synadia")
		}

		cloud.planFull.Store(false)
		if err := app.Save(reloadRecord(t, app, "organizations", org.Id)); err != nil {
			t.Fatalf("saving again: %v", err)
		}
		if a := account(t, org); a == nil || a.GetString("synadia_account_id") == "" {
			t.Error("saving again should create the account")
		}
	})

	t.Run("managed is refused", func(t *testing.T) {
		org := reloadRecord(t, app, "organizations", acme.Id)
		org.Set("managed", true)
		if err := app.Save(org); err == nil || !strings.Contains(err.Error(), "own NATS servers") {
			t.Errorf("want a refusal that says why, got: %v", err)
		}
		if reloadRecord(t, app, "organizations", acme.Id).GetBool("managed") {
			t.Error("the flag was stored")
		}

		org = reloadRecord(t, app, "organizations", acme.Id)
		org.Set("description", "an ordinary edit")
		if err := app.Save(org); err != nil {
			t.Errorf("an ordinary edit of the same organization: %v", err)
		}
	})
}

// The checks that use $SYS can only fail with hosted NATS, so Synadia's API is
// asked instead. A bad token is a warning: existing devices keep working.
func TestHostedReadinessChecks(t *testing.T) {
	_, synadia := startFakeSynadia(t)
	app := testutil.SetupHostedApp(t, synadia)

	run := func(synadia pbnats.SynadiaOptions) map[string]health.State {
		var reg health.Registry
		hooks.RegisterPlatformChecks(app, &reg, hooks.ObservabilityOptions{
			OrgCollection: "organizations", MembershipCollection: "memberships",
			NatsAccountCollection: "nats_accounts", NatsUserCollection: "nats_users",
			NebulaHostCollection: "nebula_hosts", NebulaCACollection: "nebula_ca",
			NatsServerURL: "nats://127.0.0.1:1", // nothing listens there
			Synadia:       synadia,
		})
		states := map[string]health.State{}
		for _, c := range reg.Run(context.Background(), "test", 0).Checks {
			states[c.Name] = c.State
		}
		return states
	}

	hosted := run(synadia)
	if hosted["nats_synadia_api"] != health.StateOK {
		t.Errorf("nats_synadia_api = %q, want ok", hosted["nats_synadia_api"])
	}
	if hosted["nats_reachable"] != health.StateWarn {
		t.Errorf("nats_reachable = %q, want a warning", hosted["nats_reachable"])
	}
	for _, name := range []string{"nats_trust", "nats_jetstream_reservations"} {
		if s, ok := hosted[name]; ok {
			t.Errorf("%s ran with hosted NATS (%q)", name, s)
		}
	}

	synadia.APIToken = "revoked"
	if s := run(synadia)["nats_synadia_api"]; s != health.StateWarn {
		t.Errorf("with a revoked token nats_synadia_api = %q, want a warning", s)
	}

	own := run(pbnats.SynadiaOptions{})
	if _, ok := own["nats_synadia_api"]; ok {
		t.Error("nats_synadia_api ran on a self-operated install")
	}
	if _, ok := own["nats_trust"]; !ok || own["nats_reachable"] != health.StateFail {
		t.Errorf("self-operated: want nats_trust, and nats_reachable to fail; got %v", own)
	}
}
