package demoseed

import (
	"bytes"
	"context"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	natsserver "github.com/nats-io/nats-server/v2/server"
	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
)

// TestGatewayRoleCarriesJetStreamAcrossTheLeaf: a leaf whose uplink holds the
// seeded gateway role can do what the docs tell a gateway to do. The hub filters
// the leaf by that role, and a missing subject is silent: the stream or mirror is
// created, looks healthy, and receives nothing.
//
// The volume matters. Flow control starts only once a catch-up is large, so
// without $JS.FC.> a handful of messages passes and a real outage stalls.
func TestGatewayRoleCarriesJetStreamAcrossTheLeaf(t *testing.T) {
	const (
		hubDomain  = "hub"
		leafDomain = "s01"
		messages   = 20000
	)
	payload := bytes.Repeat([]byte("x"), 400)

	hub, leaf := startGatewayLeaf(t, hubDomain, leafDomain)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	hubJS, leafJS := connectJS(t, hub), connectJS(t, leaf)

	// fill publishes the backlog before anything reads the stream.
	fill := func(t *testing.T, js jetstream.JetStream, stream, subject string) {
		t.Helper()
		for range messages {
			if err := js.Conn().Publish(subject, payload); err != nil {
				t.Fatalf("publish: %v", err)
			}
		}
		if err := js.Conn().Flush(); err != nil {
			t.Fatalf("flush: %v", err)
		}
		waitForMessages(ctx, t, js, stream, messages)
	}

	// Leaf Nodes §6.3 in platform-docs: telemetry stored at the site.
	t.Run("a hub stream sources from the leaf", func(t *testing.T) {
		if _, err := leafJS.CreateStream(ctx, jetstream.StreamConfig{
			Name: "SITE_TELEMETRY", Subjects: []string{"temp-probe.*.telemetry.>"},
		}); err != nil {
			t.Fatalf("create the leaf stream: %v", err)
		}
		fill(t, leafJS, "SITE_TELEMETRY", "temp-probe.TP-1.telemetry.reading")

		if _, err := hubJS.CreateStream(ctx, jetstream.StreamConfig{
			Name:    "TELEMETRY",
			Sources: []*jetstream.StreamSource{{Name: "SITE_TELEMETRY", Domain: leafDomain}},
		}); err != nil {
			t.Fatalf("create the hub stream: %v", err)
		}
		waitForMessages(ctx, t, hubJS, "TELEMETRY", messages)
	})

	// The agent's sync.mirrors, and the twin_desired half of sync.twin.
	t.Run("the leaf mirrors a hub bucket", func(t *testing.T) {
		if _, err := hubJS.CreateKeyValue(ctx, jetstream.KeyValueConfig{Bucket: "twin_desired", History: 64}); err != nil {
			t.Fatalf("create the hub bucket: %v", err)
		}
		// History caps a key at 64 values, so spread the backlog over keys.
		for i := range messages {
			if err := hubJS.Conn().Publish(fmt.Sprintf("$KV.twin_desired.thing.S%d.setpoint", i), payload); err != nil {
				t.Fatalf("publish: %v", err)
			}
		}
		waitForMessages(ctx, t, hubJS, "KV_twin_desired", messages)

		if _, err := leafJS.CreateKeyValue(ctx, jetstream.KeyValueConfig{
			Bucket: "twin_desired",
			Mirror: &jetstream.StreamSource{Name: "twin_desired", Domain: hubDomain},
		}); err != nil {
			t.Fatalf("create the mirror: %v", err)
		}
		waitForMessages(ctx, t, leafJS, "KV_twin_desired", messages)
	})

	// The agent's sync.relays, and the twin half of sync.twin: it opens or
	// creates the hub bucket through the hub's domain, then writes to it.
	t.Run("the leaf writes a hub bucket", func(t *testing.T) {
		viaHub, err := jetstream.NewWithDomain(leafJS.Conn(), hubDomain)
		if err != nil {
			t.Fatalf("jetstream: %v", err)
		}
		kv, err := viaHub.CreateKeyValue(ctx, jetstream.KeyValueConfig{Bucket: "twin"})
		if err != nil {
			t.Fatalf("create the hub bucket from the leaf: %v", err)
		}
		if _, err := kv.PutString(ctx, "thing.S1.temp", "4"); err != nil {
			t.Fatalf("write the hub bucket from the leaf: %v", err)
		}
		waitForMessages(ctx, t, hubJS, "KV_twin", 1)
	})
}

// startGatewayLeaf runs a hub and a leaf that connects to it as a user holding
// the seeded gateway role. Accounts come from the config file rather than JWTs:
// the server enforces the same permissions either way.
func startGatewayLeaf(t *testing.T, hubDomain, leafDomain string) (hub, leaf *natsserver.Server) {
	t.Helper()

	var role *roleFixture
	for i := range roleTemplates {
		if roleTemplates[i].Name == "gateway" {
			role = &roleTemplates[i]
		}
	}
	if role == nil {
		t.Fatal("no gateway role in roleTemplates")
	}
	// Not json.Marshal: it escapes ">", which the config parser refuses.
	list := func(subjects []string) string { return `["` + strings.Join(subjects, `", "`) + `"]` }

	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("reserve leafnode port: %v", err)
	}
	leafPort := l.Addr().(*net.TCPAddr).Port
	l.Close()

	hub = startServer(t, fmt.Sprintf(`
server_name: hub
listen: "127.0.0.1:-1"
jetstream { domain: %q, store_dir: %q }
leafnodes { listen: "127.0.0.1:%d" }
accounts { ORG {
  jetstream: enabled
  users: [
    { user: local, password: local }
    { user: gateway, password: gateway, permissions: { publish: %s, subscribe: %s } }
  ]
} }
`, hubDomain, filepath.ToSlash(t.TempDir()), leafPort, list(role.Publish), list(role.Subscribe)))

	leaf = startServer(t, fmt.Sprintf(`
server_name: %q
listen: "127.0.0.1:-1"
jetstream { domain: %q, store_dir: %q }
accounts { ORG { jetstream: enabled, users: [ { user: local, password: local } ] } }
leafnodes { remotes: [ { url: "nats-leaf://gateway:gateway@127.0.0.1:%d", account: ORG } ] }
`, leafDomain, leafDomain, filepath.ToSlash(t.TempDir()), leafPort))

	deadline := time.Now().Add(10 * time.Second)
	for hub.NumLeafNodes() == 0 {
		if time.Now().After(deadline) {
			t.Fatal("the leaf never connected to the hub")
		}
		time.Sleep(50 * time.Millisecond)
	}
	return hub, leaf
}

func startServer(t *testing.T, conf string) *natsserver.Server {
	t.Helper()
	path := filepath.Join(t.TempDir(), "nats.conf")
	if err := os.WriteFile(path, []byte(conf), 0o600); err != nil {
		t.Fatalf("write config: %v", err)
	}
	opts, err := natsserver.ProcessConfigFile(path)
	if err != nil {
		t.Fatalf("nats-server rejected the config: %v", err)
	}
	opts.NoLog, opts.NoSigs = true, true
	s, err := natsserver.NewServer(opts)
	if err != nil {
		t.Fatalf("new server: %v", err)
	}
	go s.Start()
	t.Cleanup(func() { s.Shutdown(); s.WaitForShutdown() })
	if !s.ReadyForConnections(10 * time.Second) {
		t.Fatal("nats-server did not start")
	}
	return s
}

func connectJS(t *testing.T, s *natsserver.Server) jetstream.JetStream {
	t.Helper()
	nc, err := nats.Connect(s.ClientURL(), nats.UserInfo("local", "local"))
	if err != nil {
		t.Fatalf("connect: %v", err)
	}
	t.Cleanup(nc.Close)
	js, err := jetstream.New(nc)
	if err != nil {
		t.Fatalf("jetstream: %v", err)
	}
	return js
}

// waitForMessages waits for the stream to hold exactly want messages.
func waitForMessages(ctx context.Context, t *testing.T, js jetstream.JetStream, stream string, want uint64) {
	t.Helper()
	var got uint64
	deadline := time.Now().Add(15 * time.Second)
	for time.Now().Before(deadline) {
		if s, err := js.Stream(ctx, stream); err == nil {
			if got = s.CachedInfo().State.Msgs; got == want {
				return
			}
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatalf("%s holds %d messages, want %d", stream, got, want)
}
