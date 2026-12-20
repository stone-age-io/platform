package health

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/url"
	"strings"
	"time"

	"github.com/nats-io/jwt/v2"
	"github.com/nats-io/nats.go"
	"github.com/nats-io/nkeys"
)

// ServerInfo is the subset of a NATS server's INFO greeting worth reporting.
type ServerInfo struct {
	ServerName string `json:"server_name"`
	Version    string `json:"version"`
	JetStream  bool   `json:"jetstream"`
	Host       string `json:"host"`
	Port       int    `json:"port"`
}

// DialInfo opens a TCP connection to a NATS server and reads the INFO line the
// server sends unprompted on connect, before any authentication.
//
// Not a client connection: an authenticated connect fails the same way whether
// nothing is listening or the server distrusts the operator. This answers
// reachability alone, and CheckCreds answers trust, so a report can say which
// is broken.
func DialInfo(ctx context.Context, serverURL string, timeout time.Duration) (*ServerInfo, error) {
	addr, err := hostPort(serverURL)
	if err != nil {
		return nil, err
	}

	d := net.Dialer{Timeout: timeout}
	conn, err := d.DialContext(ctx, "tcp", addr)
	if err != nil {
		return nil, err
	}
	defer conn.Close()

	if dl, ok := ctx.Deadline(); ok {
		_ = conn.SetReadDeadline(dl)
	} else {
		_ = conn.SetReadDeadline(time.Now().Add(timeout))
	}

	line, err := bufio.NewReader(conn).ReadString('\n')
	if err != nil {
		return nil, fmt.Errorf("connected to %s but read no INFO greeting: %w", addr, err)
	}
	// A TLS-only listener or a non-NATS service sends no INFO. Say so rather
	// than report a JSON parse error.
	if !strings.HasPrefix(line, "INFO ") {
		return nil, fmt.Errorf("%s answered but did not send a NATS INFO greeting (is it a NATS server, or TLS-only?)", addr)
	}

	var info ServerInfo
	if err := json.Unmarshal([]byte(strings.TrimPrefix(line, "INFO ")), &info); err != nil {
		return nil, fmt.Errorf("could not parse INFO from %s: %w", addr, err)
	}
	return &info, nil
}

// CheckCreds connects to serverURL with the contents of a .creds file and
// reports whether the server accepted the credential.
//
// It catches a nats-server whose configured operator no longer matches this
// database's: every account claim then fails to publish while the console
// looks fine. Creds are a string because they live in a database column.
func CheckCreds(serverURL, creds string, timeout time.Duration) error {
	nc, err := connectCreds(serverURL, creds, timeout)
	if err != nil {
		return err
	}
	nc.Close()
	return nil
}

// connectCreds opens one client connection with the contents of a .creds file.
func connectCreds(serverURL, creds string, timeout time.Duration) (*nats.Conn, error) {
	userJWT, kp, err := parseCreds(creds)
	if err != nil {
		return nil, err
	}
	defer kp.Wipe()

	return nats.Connect(serverURL,
		nats.UserJWT(
			func() (string, error) { return userJWT, nil },
			func(nonce []byte) ([]byte, error) { return kp.Sign(nonce) },
		),
		nats.Name("stone-age-readiness"),
		nats.Timeout(timeout),
		// One attempt: a diagnostic must not retry or outlive the check.
		nats.MaxReconnects(0),
		nats.NoReconnect(),
	)
}

// JetStreamCeiling is a server's own JetStream maximum, from its JSZ answer.
type JetStreamCeiling struct {
	MaxMemory int64
	MaxStore  int64
	// Disabled: the server runs without JetStream.
	Disabled bool
	// Clustered: the server is in a JetStream cluster, where nats-server does
	// not reserve account limits up front (jetStream.sufficientResources).
	Clustered bool
}

// ServerJetStream asks the server for its JetStream maximum over $SYS, with the
// system account's credential. The unauthenticated INFO line does not carry it.
//
// With no max_file_store in nats.conf the maximum is 75% of the disk that was
// free when the server started, so only the server itself knows it.
func ServerJetStream(ctx context.Context, serverURL, sysCreds string, timeout time.Duration) (*JetStreamCeiling, error) {
	nc, err := connectCreds(serverURL, sysCreds, timeout)
	if err != nil {
		return nil, err
	}
	defer nc.Close()

	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	msg, err := nc.RequestWithContext(ctx, "$SYS.REQ.SERVER.PING.JSZ", []byte("{}"))
	if err != nil {
		return nil, fmt.Errorf("JSZ request: %w", err)
	}

	var resp struct {
		Data *struct {
			Disabled bool `json:"disabled"`
			Config   struct {
				MaxMemory int64 `json:"max_memory"`
				MaxStore  int64 `json:"max_storage"`
			} `json:"config"`
			Meta json.RawMessage `json:"meta_cluster"`
		} `json:"data"`
		Error *struct {
			Description string `json:"description"`
		} `json:"error"`
	}
	if err := json.Unmarshal(msg.Data, &resp); err != nil {
		return nil, fmt.Errorf("could not parse the JSZ answer: %w", err)
	}
	if resp.Error != nil {
		return nil, fmt.Errorf("JSZ: %s", resp.Error.Description)
	}
	if resp.Data == nil {
		return nil, fmt.Errorf("the JSZ answer has no data")
	}
	return &JetStreamCeiling{
		MaxMemory: resp.Data.Config.MaxMemory,
		MaxStore:  resp.Data.Config.MaxStore,
		Disabled:  resp.Data.Disabled,
		Clustered: len(resp.Data.Meta) > 0 && string(resp.Data.Meta) != "null",
	}, nil
}

// JetStreamReservation is what a set of accounts takes out of a standalone
// server's JetStream maximum.
type JetStreamReservation struct {
	// Accounts counts the accounts that reserve anything.
	Accounts int
	Memory   int64
	Store    int64
}

// ReserveJetStream adds up what the given account JWTs reserve, as nats-server
// counts it in jetStream.sufficientResources: every positive limit, across all
// tiers. An unlimited limit (-1) reserves nothing, and so does an expired
// account. A JWT that does not decode is skipped: the server refuses it whole.
//
// The server refuses JetStream to an account whose limits do not fit beside the
// accounts it already enabled. It says so only in its own log, as
// "insufficient storage resources available (10047)". The account's clients
// see "no responders" for every KV and stream request.
func ReserveJetStream(accountJWTs []string, now time.Time) JetStreamReservation {
	var r JetStreamReservation
	for _, token := range accountJWTs {
		ac, err := jwt.DecodeAccountClaims(token)
		if err != nil {
			continue
		}
		if ac.Expires != 0 && ac.Expires < now.Unix() {
			continue
		}

		// A valid JWT holds a global limit or tiers, never both. Read them as
		// Server.updateAccountClaimsWithRefresh does: the global limit when it
		// is set, else the tiers.
		tiers := []jwt.JetStreamLimits{ac.Limits.JetStreamLimits}
		if global := ac.Limits.JetStreamLimits; global.DiskStorage == 0 && global.MemoryStorage == 0 {
			tiers = tiers[:0]
			for _, l := range ac.Limits.JetStreamTieredLimits {
				tiers = append(tiers, l)
			}
		}

		var mem, store int64
		for _, l := range tiers {
			mem += max(l.MemoryStorage, 0)
			store += max(l.DiskStorage, 0)
		}
		if mem > 0 || store > 0 {
			r.Accounts++
			r.Memory += mem
			r.Store += store
		}
	}
	return r
}

// parseCreds pulls the JWT and the signing key out of a decorated .creds file.
// Both failures get one message: the fix is the same (re-mint), and nkeys
// accepts any undecorated text as a JWT, so garbage fails at the seed and a
// seed-specific error would mislead.
func parseCreds(creds string) (string, nkeys.KeyPair, error) {
	const problem = "not a valid .creds file"

	jwt, jwtErr := nkeys.ParseDecoratedJWT([]byte(creds))
	kp, kpErr := nkeys.ParseDecoratedNKey([]byte(creds))

	switch {
	case jwtErr != nil:
		return "", nil, fmt.Errorf("%s: %w", problem, jwtErr)
	case kpErr != nil:
		return "", nil, fmt.Errorf("%s: %w", problem, kpErr)
	case strings.TrimSpace(jwt) == "":
		return "", nil, fmt.Errorf("%s: it contains no JWT", problem)
	}
	return jwt, kp, nil
}

// hostPort turns a nats:// URL into a dialable host:port, defaulting the port
// to 4222 the way every NATS client does.
func hostPort(rawURL string) (string, error) {
	// url.Parse needs a scheme to find the host; tolerate "localhost:4222".
	if !strings.Contains(rawURL, "://") {
		rawURL = "nats://" + rawURL
	}
	u, err := url.Parse(rawURL)
	if err != nil {
		return "", fmt.Errorf("invalid NATS URL %q: %w", rawURL, err)
	}
	if u.Host == "" {
		return "", fmt.Errorf("invalid NATS URL %q: no host", rawURL)
	}
	if u.Port() == "" {
		return net.JoinHostPort(u.Hostname(), "4222"), nil
	}
	return u.Host, nil
}
