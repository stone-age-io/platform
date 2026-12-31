package hooks_test

import (
	"net/http"
	"testing"

	"ganigeorgiev.com/pocketbase/dbx"

	"platform/hooks"
	"platform/internal/testutil"
)

// An owner creates a NATS user and a Nebula host through the record API with no
// email and no password, twice each: a blank email must not collide on its
// unique index. The identity still gets its credential.
func TestIdentityNeedsNoEmailOrPassword(t *testing.T) {
	app := testutil.SetupApp(t)
	hooks.RegisterIdentityPassword(app, "nats_users", "nebula_hosts")
	org, account := newOrgWithAccount(t, app, "nopass", "No Pass Co", nil)
	owner := reloadRecord(t, app, "users", org.GetString("owner"))
	owner.Set("current_organization", org.Id)
	if err := app.Save(owner); err != nil {
		t.Fatal(err)
	}
	owner = reloadRecord(t, app, "users", owner.Id)
	ca, err := app.FindFirstRecordByFilter("nebula_ca", "organization = {:o}", dbx.Params{"o": org.Id})
	if err != nil {
		t.Fatal(err)
	}

	api := keyRouteAPI(t, app)
	create := func(collection string, body map[string]any) (int, apiResponse) {
		t.Helper()
		body["organization"] = org.Id
		return api.json(t, http.MethodPost, "/api/collections/"+collection+"/records", authToken(t, owner), body)
	}
	must := func(collection string, body map[string]any) string {
		t.Helper()
		code, resp := create(collection, body)
		id, _ := resp["id"].(string)
		if code != http.StatusOK || id == "" {
			t.Fatalf("create %s: %d %v", collection, code, resp)
		}
		return id
	}

	role := must("nats_roles", map[string]any{"name": "device", "publish_permissions": []string{">"}})
	network := must("nebula_networks", map[string]any{"name": "net", "cidr_range": "10.46.0.0/16", "ca_id": ca.Id})

	for i, name := range []string{"one", "two"} {
		user := reloadRecord(t, app, "nats_users", must("nats_users", map[string]any{
			"nats_username": name, "account_id": account.Id, "role_id": role, "active": true,
		}))
		if user.GetString("creds_file") == "" || user.GetString("password:hash") == "" {
			t.Errorf("nats user %s has no credential or no password", name)
		}
		host := reloadRecord(t, app, "nebula_hosts", must("nebula_hosts", map[string]any{
			"hostname": name, "network_id": network, "overlay_ip": []string{"10.46.0.2", "10.46.0.3"}[i], "active": true,
		}))
		if host.GetString("certificate") == "" || host.GetString("password:hash") == "" {
			t.Errorf("nebula host %s has no certificate or no password", name)
		}
	}

	// A script that sends both, as before, still works and keeps what it sent.
	id := must("nats_users", map[string]any{
		"nats_username": "old-script", "account_id": account.Id, "role_id": role, "active": true,
		"email": "old@nopass.nats.local", "password": "sent-by-the-caller", "passwordConfirm": "sent-by-the-caller",
	})
	if rec := reloadRecord(t, app, "nats_users", id); !rec.ValidatePassword("sent-by-the-caller") || rec.Email() != "old@nopass.nats.local" {
		t.Error("the email or password that the caller sent was replaced")
	}
	if code, _ := create("nats_users", map[string]any{
		"nats_username": "mismatch", "account_id": account.Id, "role_id": role,
		"password": "sent-by-the-caller", "passwordConfirm": "something-else",
	}); code != http.StatusBadRequest {
		t.Errorf("a password that does not match its confirmation: %d, want 400", code)
	}
}
