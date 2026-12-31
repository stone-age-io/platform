//go:build e2e

package e2e

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// A restore with the wrong keys used to start, report ready, and issue nothing.
func TestWrongEncryptionKeyRefusesToStart(t *testing.T) {
	export := func(natsKey, nebulaKey string) (string, error) {
		cmd := exec.Command(platform.bin, "--dir="+filepath.Join(platform.Dir, "pb_data"), "nats", "export", "--output", t.TempDir())
		cmd.Dir = t.TempDir()
		cmd.Env = append(os.Environ(), "STONE_AGE_NATS_ENCRYPTION_KEY="+natsKey, "STONE_AGE_NEBULA_ENCRYPTION_KEY="+nebulaKey)
		out, err := cmd.CombinedOutput()
		return string(out), err
	}

	newTenant(t) // a Nebula CA to check against
	if out, err := export(natsEncryptionKey, nebulaEncryptionKey); err != nil {
		t.Fatalf("the right keys were refused: %v\n%s", err, out)
	}
	for _, tt := range []struct{ nats, nebula, want string }{
		{nebulaEncryptionKey, nebulaEncryptionKey, "nats.encryption_key does not open them"},
		{natsEncryptionKey, natsEncryptionKey, "nebula.encryption_key does not open them"},
		{"", nebulaEncryptionKey, "nats.encryption_key is not set"},
		{natsEncryptionKey, "", "nebula.encryption_key is not set"},
	} {
		if out, err := export(tt.nats, tt.nebula); err == nil || !strings.Contains(out, tt.want) {
			t.Errorf("want a refusal with %q, got err %v and:\n%s", tt.want, err, out)
		}
	}
}
