package main

import (
	"log"

	pbnats "github.com/skeeeon/pb-nats"
	"github.com/spf13/viper"
)

// Hosted NATS: Synadia Cloud runs the servers and owns the accounts. pb-nats
// holds the difference; this file is the configuration.

// synadiaOptions is set when nats.synadia.system_id and api_token are.
// pb-nats refuses one without the other.
func synadiaOptions() pbnats.SynadiaOptions {
	return pbnats.SynadiaOptions{
		SystemID: viper.GetString("nats.synadia.system_id"),
		APIToken: viper.GetString("nats.synadia.api_token"), // never log it
		BaseURL:  viper.GetString("nats.synadia.base_url"),
	}
}

// setNatsAddresses fills in each NATS address that is empty. An empty address
// means "the usual one", which depends on who runs the servers. An address that
// is set is kept, right or wrong.
func setNatsAddresses(hosted bool) {
	for _, a := range []struct {
		key          string
		selfOperated any
		hosted       any
	}{
		{"nats.server_url", "nats://localhost:4222", "tls://connect.ngs.global"},
		// Self-operated: the console falls back to its compiled-in
		// ws://localhost:9222, and an edge site cannot start without an address
		// the operator chose.
		{"nats.websocket_urls", []string{}, []string{"wss://connect.ngs.global"}},
		{"nats.leaf_url", "", "tls://connect.ngs.global:7422"},
		{"nats.jetstream_domain", "hub", "ngs"},
	} {
		if len(viper.GetStringSlice(a.key)) > 0 {
			continue
		}
		if hosted {
			viper.Set(a.key, a.hosted)
		} else {
			viper.Set(a.key, a.selfOperated)
		}
	}
	if hosted && viper.GetString("nats.jetstream_domain") == "hub" {
		log.Print("⚠️  nats.jetstream_domain is \"hub\", but Synadia Cloud's domain is \"ngs\". Edge sites will not reach the hub's JetStream. Remove the key to use the right one.")
	}
}
