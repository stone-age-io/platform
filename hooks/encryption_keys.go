package hooks

import (
	"fmt"
	"strings"

	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/security"
)

// encryptedPrefix marks a value pb-nats or pb-nebula encrypted. Both use it.
const encryptedPrefix = "enc::"

// EncryptionKeyCheck is one at-rest key and the columns it encrypts.
type EncryptionKeyCheck struct {
	Setting string // the config key, such as nats.encryption_key
	Key     string
	Columns []EncryptedColumn
}

// EncryptedColumn names one column of private keys.
type EncryptedColumn struct{ Collection, Field string }

// RegisterEncryptionKeyCheck refuses to start when an encryption key cannot
// open the private keys in the database, which is how a restore with the wrong
// environment looks. Without this the process started and reported ready, while
// nothing could be signed: saves answered 200 and issued no credential.
//
// Call it after pb-nats and pb-nebula are set up. The last bootstrap handler
// is the innermost, so it runs once the database is open and before either
// library uses a key. It covers every command, since `demo-seed` and
// `bootstrap` write keys too.
func RegisterEncryptionKeyCheck(app core.App, checks ...EncryptionKeyCheck) {
	app.OnBootstrap().BindFunc(func(e *core.BootstrapEvent) error {
		if err := e.Next(); err != nil {
			return err
		}
		for _, c := range checks {
			if err := CheckEncryptionKey(e.App, c); err != nil {
				return err
			}
		}
		return nil
	})
}

// CheckEncryptionKey returns an error when the database has values encrypted
// for this setting and the key opens none of them.
//
// One that opens is enough. An installation whose key was changed at some point
// has rows under both, and it must still start after an upgrade.
func CheckEncryptionKey(app core.App, c EncryptionKeyCheck) error {
	found := false
	for _, col := range c.Columns {
		if !app.HasTable(col.Collection) {
			continue // the first start: the libraries have not made it yet
		}
		var values []string
		err := app.DB().
			NewQuery(fmt.Sprintf("SELECT [[%s]] FROM {{%s}} WHERE [[%s]] LIKE '%s%%'", col.Field, col.Collection, col.Field, encryptedPrefix)).
			Column(&values)
		if err != nil {
			return fmt.Errorf("check %s against %s.%s: %w", c.Setting, col.Collection, col.Field, err)
		}
		for _, v := range values {
			found = true
			if c.Key == "" {
				break
			}
			if _, err := security.Decrypt(strings.TrimPrefix(v, encryptedPrefix), c.Key); err == nil {
				return nil
			}
		}
	}
	if !found {
		return nil
	}

	env := "STONE_AGE_" + strings.ToUpper(strings.ReplaceAll(c.Setting, ".", "_"))
	problem := "does not open them"
	if c.Key == "" {
		problem = "is not set"
	}
	return fmt.Errorf("the private keys in this database are encrypted, and %s %s. "+
		"Set %s to the key this database was created with", c.Setting, problem, env)
}
