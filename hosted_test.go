package main

import (
	"reflect"
	"testing"

	"github.com/spf13/viper"
)

// An empty address becomes the usual one for the backend, and an address that is
// set is kept.
func TestSetNatsAddresses(t *testing.T) {
	keys := []string{"nats.server_url", "nats.leaf_url", "nats.jetstream_domain", "nats.websocket_urls"}
	const chosen = "wss://chosen.example"

	for _, tc := range []struct {
		name   string
		hosted bool
		set    string // the key given a value beforehand
		want   []any  // in the order of keys
	}{
		{"self-operated", false, "", []any{"nats://localhost:4222", "", "hub", []string{}}},
		{"hosted", true, "", []any{"tls://connect.ngs.global", "tls://connect.ngs.global:7422", "ngs", []string{"wss://connect.ngs.global"}}},
		{"hosted, one address chosen", true, "nats.server_url", []any{chosen, "tls://connect.ngs.global:7422", "ngs", []string{"wss://connect.ngs.global"}}},
		{"hosted, own WebSocket address", true, "nats.websocket_urls", []any{"tls://connect.ngs.global", "tls://connect.ngs.global:7422", "ngs", chosen}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			viper.Reset()
			t.Cleanup(viper.Reset)
			setDefaults()
			if tc.set != "" {
				viper.Set(tc.set, chosen)
			}
			setNatsAddresses(tc.hosted)
			for i, key := range keys {
				if got := viper.Get(key); !reflect.DeepEqual(got, tc.want[i]) {
					t.Errorf("%s = %#v, want %#v", key, got, tc.want[i])
				}
			}
		})
	}
}
