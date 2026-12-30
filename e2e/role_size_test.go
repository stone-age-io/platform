//go:build e2e

package e2e

import (
	"fmt"
	"strings"
	"testing"
)

func manySubjects(prefix string, n int) []string {
	s := make([]string, n)
	for i := range s {
		s[i] = fmt.Sprintf("%s.site-%03d.sensor.*.temperature", prefix, i)
	}
	return s
}

// A role edit that is too large is refused, and changes nothing. Before pb-nats
// v0.9.0 it answered 200 and its users kept their old permissions, so a grant
// removed in the same edit went on working.
func TestOversizedRoleIsRefused(t *testing.T) {
	tn := newTenant(t)
	roleID := tn.role(t, []string{"secret.>"}, []string{"_INBOX.>"})

	status, raw, err := platform.request("PATCH", "/collections/nats_roles/records/"+roleID, platform.SUToken,
		map[string]any{"publish_permissions": manySubjects("probe", 120)}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if status != 400 || !strings.Contains(string(raw), "too large") {
		t.Fatalf("got %d %s, want a 400 that says the role is too large", status, raw)
	}

	var role struct {
		Publish []string `json:"publish_permissions"`
	}
	platform.mustRequest(t, 200, "GET", "/collections/nats_roles/records/"+roleID, platform.SUToken, nil, &role)
	if len(role.Publish) != 1 || role.Publish[0] != "secret.>" {
		t.Errorf("the refused edit changed the role: %v", role.Publish)
	}
}

// A user's own permissions add to its role's, so its JWT can pass both the old
// 5,000-character column and the 4,096-byte control line. It must save, and the
// server must accept it.
func TestLargeUserJWTConnects(t *testing.T) {
	tn := newTenant(t)
	roleID := tn.role(t, manySubjects("role", 50), []string{"_INBOX.>"})

	name := uniq("nu")
	var u struct {
		ID  string `json:"id"`
		JWT string `json:"jwt"`
	}
	platform.mustRequest(t, 200, "POST", "/collections/nats_users/records", platform.SUToken, map[string]any{
		"email": name + "@nats.e2e.test", "password": testPassword, "passwordConfirm": testPassword,
		"nats_username": name, "account_id": tn.AccountID, "role_id": roleID,
		"organization": tn.OrgID, "active": true,
		"publish_permissions": manySubjects("own", 90),
	}, &u)
	if len(u.JWT) <= 5000 {
		t.Fatalf("the user JWT is %d bytes; the test needs one over 5,000", len(u.JWT))
	}

	nc := connect(t, writeCreds(t, u.ID))
	if err := nc.Publish("own.site-089.sensor.a.temperature", nil); err != nil {
		t.Fatal(err)
	}
	if err := nc.Flush(); err != nil {
		t.Fatal(err)
	}
	if err := nc.LastError(); err != nil {
		t.Errorf("the last of the user's own grants is missing: %v", err)
	}
}
