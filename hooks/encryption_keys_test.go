package hooks_test

import (
	"strings"
	"testing"

	"ganigeorgiev.com/pocketbase/pocketbase/tools/security"

	"platform/hooks"
	"platform/internal/testutil"
)

func TestEncryptionKeyMustOpenTheDatabase(t *testing.T) {
	app := testutil.SetupApp(t)
	const right, wrong = "0123456789abcdef0123456789abcdef", "fedcba9876543210fedcba9876543210"

	check := func(key string) error {
		return hooks.CheckEncryptionKey(app, hooks.EncryptionKeyCheck{
			Setting: "nats.encryption_key", Key: key,
			Columns: []hooks.EncryptedColumn{{"not_created_yet", "seed"}, {"nats_system_operator", "seed"}, {"nats_accounts", "seed"}},
		})
	}
	store := func(collection, key string) {
		t.Helper()
		v, err := security.Encrypt([]byte("a seed"), key)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := app.DB().NewQuery("UPDATE {{" + collection + "}} SET [[seed]] = {:v}").
			Bind(map[string]any{"v": "enc::" + v}).Execute(); err != nil {
			t.Fatal(err)
		}
	}

	// Plaintext rows, which is also a database that turned encryption on later.
	for _, key := range []string{"", right} {
		if err := check(key); err != nil {
			t.Errorf("plaintext database, key %q: %v", key, err)
		}
	}

	store("nats_system_operator", right)
	if err := check(right); err != nil {
		t.Errorf("the right key was refused: %v", err)
	}
	for key, want := range map[string]string{"": "is not set", wrong: "does not open them"} {
		err := check(key)
		if err == nil || !strings.Contains(err.Error(), want) || !strings.Contains(err.Error(), "STONE_AGE_NATS_ENCRYPTION_KEY") {
			t.Errorf("key %q: error = %v, want %q and the variable to set", key, err, want)
		}
	}

	// A key that was changed at some point: rows under both still start.
	store("nats_accounts", wrong)
	for _, key := range []string{right, wrong} {
		if err := check(key); err != nil {
			t.Errorf("mixed database, key %q: %v", key, err)
		}
	}
}
