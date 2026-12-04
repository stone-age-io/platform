# ESP32 NATS client 2.0: issue list

A hard fork of [debsahu/espidf-nats](https://github.com/debsahu/espidf-nats) v1.4.0
(MIT, from isobit/arduino-nats via daed/espidf-nats). It is a general-purpose NATS
client with no Stone Age specifics. Platform conventions (credentials in NVS,
subjects, twin, the standard health service) go in the separate platform-layer
repo, and so does the ESPHome component.

**The rule for 2.0: smallest client that does the job.** We maintain every line
after the fork, so 2.0 deletes what a device should not do and adds only what a
named feature needs. Anything else is in "Deferred" at the bottom until something
asks for it.

Line references are to `include/espidf_nats/nats_client.h` at v1.4.0 (`73b7118`).
**Confirmed** means read in the code. **Unverified** means it needs a test before
anyone relies on it.

Milestones are in order: M1 before any feature, because the features sit on the
code M1 fixes and shrinks.

**Status, 2026-12-03:** M0 to M4 are done. CI is green on ESP-IDF 5.5 and 6.0:
31 QEMU scenarios on each, host tests, and builds for ESP32, C3, S3 and C6.
Every README row is tested except the certificate bundle accepting a public CA,
which the release checklist checks (`RELEASING.md`). Left before tagging 2.0.0:
run that checklist once on the boards (Seeed XIAO ESP32-S3, C3 and C6), then
tag. The version history entry is drafted in `CHANGELOG.md`, and
`RELEASING.md` has the tagging steps (2026-12-04). The platform layer
(`stone-esp32`) pins `6080648`, and building it turned up 1.16 to 1.20; 1.21
was found while drafting the changelog.

---

## M0: Fork setup

### 0.1 Create the repo from upstream's full history
- A plain repo, not a GitHub fork, with the full history pushed in.
- Keep `LICENSE`, and credit isobit, daed and debsahu in the README.
- New registry name (e.g. `stone-age-io/nats`), so it cannot be confused with
  `debsahu/espidf-nats`.
- Open one issue upstream that says the fork exists and links it.

**Done when:** the component installs from our registry name and the example builds.

### 0.2 CI: build matrix and host tests
- Build the example on ESP-IDF 5.x and 6.0 for esp32, esp32s3 and esp32c6.
  Building is cheap; running tests is 0.3's job.
- Run the existing host tests (`tests/host`).
- Fail on warnings (`-Werror`). v1.3.0 already had to fix format-truncation errors.

**Done when:** every PR runs the matrix.

### 0.3 Integration tests
See [the harness plan](./esp32-nats-client-integration-tests.md): the client in
QEMU against a real `nats-server`, driven from Go.

**Done when:** every PR connects to a real `nats-server`, publishes, subscribes and
does a request/reply over TCP and TLS.

---

## M1: Correctness and deletion (no new features)

### 1.1 Bring in upstream PR #26: mTLS client cert is never attached
Confirmed by its author. `client_cert`/`client_key` are validated, then never
passed to mbedTLS, so a server with `verify: true` refuses every connection. The
README lists mTLS as a feature. Review it; do not merge it blind.

**Done when:** the integration test connects with mTLS to a server that requires it.

### 1.2 Bring in upstream PR #28: socket leak after a failed TLS upgrade
`disconnect()` returns early while `connected` is false, so a failed TLS upgrade
never closes its socket. After `CONFIG_LWIP_MAX_ACTIVE_TCP` (default 16) failures,
every socket in the firmware fails until reboot: OTA, HTTP and MQTT as well as NATS.

**Done when:** a test cuts the TLS handshake 20 times and the device can still
open a socket.

### 1.3 Every `-ERR` disconnects, which turns a permission error into a reconnect loop
Confirmed (around line 1710). Every `-ERR` sets `NATS_ERR_PROTOCOL_ERROR`, calls
`on_error()` with no details and calls `disconnect()`. In NATS,
`Permissions Violation for Subscription to ...` and `... for Publish to ...` are not
fatal: the server keeps the connection open.

The loop: a device subscribes to a subject its role does not allow. The server
sends `-ERR`, the client disconnects and reconnects, a successful connect resets
`reconnect_attempts` to 0 (lines 2382, 2548), `restore_subscriptions()` sends the
same SUB again, and it repeats about every second, forever. On our platform, where
roles are deliberately narrow, one mistyped subject does this.

**Fix:** permission violations are reported and leave the connection up. Every
other `-ERR` keeps closing it. Pass the server's text to the error callback (2.2).

**Done when:** a test subscribes to a denied subject and the connection stays up,
the error callback names the subject, and other subscriptions still deliver.

### 1.4 No-responders (503) looks like an empty successful reply
Confirmed by reading; behaviour unverified. CONNECT sends `no_responders: true`,
but the HMSG path only filters `Status: 100` (line ~1662). A `503` status message
therefore reaches the request callback as a normal message with an empty payload,
which looks like success.

**Fix:** detect `Status: 503` on a request's reply and report it as its own
outcome, next to reply and timeout.

**Done when:** a request to a subject with no subscribers fails at once with a
no-responders error and does not run the success path.

### 1.5 Reconnect has no jitter
Confirmed (`get_reconnect_delay()`, line 1955): 1, 2, 4, 8, 16, 30 s, the same on
every device. When the hub or a leaf restarts, the whole fleet reconnects in
lockstep.

**Fix:** a random delay between 0 and the backoff, from `esp_random()`. A few lines.

**Done when:** a host unit test shows the delay is random and stays in bounds.

### 1.6 Delete the duplicate TLS code (done, `2bd7ce6`)
The first version of this issue had it backwards. `TcpTransport` was never
constructed: plain TCP and TLS always ran on the socket path inside `NATS`, and
`NATS` skips the STARTTLS upgrade whenever a transport is set, so
`TcpTransport`'s TLS was not wired in either. The esp-tls branches inside `NATS`
were dead as well (nothing assigned the handle). Deleted `tcp_transport.h` and
the esp-tls branches, and kept the mbedTLS path that runs. #26 then applied once
(1.1, `8844241`).

### 1.9 TLS without a CA does not check the server certificate
Confirmed by reading `upgrade_to_tls()`. With no `ca_cert`, it sets
`MBEDTLS_SSL_VERIFY_NONE`, without a warning. `validate_tls_config()` accepts
`crt_bundle_attach` instead of a CA, but the TLS path never attaches the bundle,
so a bundle-only configuration connects without verifying the server at all.

**Fix:** attach the bundle when it is set. With neither a CA nor a bundle,
refuse to connect unless `skip_cert_verification` is set, and log that once.

**Done when:** a test with a server certificate from a CA the device does not
trust fails to connect, both with a CA and with the bundle.

### 1.10 Data mbedTLS has already decrypted waits for the next packet
Confirmed by reading; behaviour unverified. `process()` reads only when
`select()` says the socket is readable. `recv()` reads a line at a time, so
mbedTLS can already hold the rest of a TLS record, which `select()` cannot see.
Messages the server sent together then wait until more data arrives, possibly
the next PING, two minutes later.

**Fix:** also read while `mbedtls_ssl_get_bytes_avail()` is non-zero.

**Done when:** a test where the server sends two messages at once over TLS
delivers both without waiting for further traffic.

### 1.11 Every ESP-IDF 5.x build failed (done, `698d043`)
The component required `json` (cJSON) only if it was already in
`BUILD_COMPONENTS`, which is not complete when requirements are resolved, so 5.x
builds failed with `cJSON.h: No such file`. It now chooses by ESP-IDF major
version. The README's "4.4 – 6.0" claim was not true for 5.x; 1.8 fixes the table.

### 1.12 connect() succeeded before the server accepted CONNECT
Found by the QEMU tests (TestMTLS). The client set `connected = true` as soon
as it had sent CONNECT, so a wrong password, a revoked user or a refused client
certificate all looked connected. It now sends CONNECT and PING and counts the
connection from the PONG.

**Done when:** a wrong password is refused and the right one accepted
(TestBadPasswordRefused).

### 1.13 The reconnection count never counted (done, `920b8eb`)
Found by TestServerRestart. `metrics.reconnections` went up only if it was
already above zero, so it stayed at zero. The example's status line and the
release checklist both read it. It now counts every connect after the first.

### 1.14 A delayed nak did nothing (done, `f7efbf2`)
Found by TestJetStreamFetch. `jetstream_ack_delay()` sent `+NAK {"delay":n}`;
nats-server knows only `-NAK`, so it ignored it, and the message came back
after the consumer's AckWait instead of after the delay. Checked from Go
against nats-server: with `-NAK`, a pull during the delay gets a 408 and one
after it gets the message. A pull already waiting when the delay ends does not
get it: that is the server, not the client.

### 1.15 wss:// ignored the TLS server name (done, `53352d7`)
Found by reading, while writing TestWebSocketTLS. The WebSocket transport
passed the CA but not `server_name`, so `wss://` to an IP address could not
verify a certificate issued for a name. It now sets `cert_common_name`, which
needs `esp_websocket_client` 1.1.

### 1.16 kv_get read the whole bucket's permission (done, `3f7a965`)
Found while planning `stone-esp32` (`esp32-platform-layer.md`, risk 1).
`kv_get` used `$JS.API.STREAM.MSG.GET.KV_<bucket>` with the key in the
payload, so a role that allowed it could read every key in the bucket. It is
now a direct get, `$JS.API.DIRECT.GET.KV_<bucket>.$KV.<bucket>.<key>`, which a
role can scope to one device's keys. The reply is the value itself, and a
missing key is status 404. Buckets must allow direct gets, as nats.go and
nats.js create them. This is not 1.7's deleted direct get: that one was the
general API, and this is only how `kv_get` reads.

### 1.17 A message with headers and a reply was dropped (done, `6080648`)
Found by `stone-esp32`'s desired-state scenario: a deleted key never reached
the device. A server trace showed `HMSG <subject> <sid> <reply> <hdr> <total>`
arriving, six fields, and `NATS_MAX_ARGV` was 5, so the line was dropped
without a log. A KV delete marker arrives this way when nats.go deletes the key,
and so would any request sent with headers. `NATS_MAX_ARGV` is now 6.

**Done when:** headers with a reply and a body, then headers with a reply and
no body, then a plain message all arrive in order (TestReceiveHeadersWithReply).

### 1.18 A request never freed its subscription (done, `6080648`)
Found in the same trace: the device never sent UNSUB. After its one reply a
request's subscription was only marked for deletion, so the server kept it and
the slot was never reused. A device reporting its twin every 30 s would reach
`NATS_MAX_SUBSCRIPTIONS` in about 8.5 hours. A subscription that reaches its
maximum now sends UNSUB and frees its slot.

**Done when:** the server's subscription count is the same before and after
five requests (TestRequestsFreeTheirSubscriptions).

### 1.19 A message for an unknown sid desynchronised the stream (done, `6080648`)
Found by reading, while fixing 1.18. A MSG or HMSG for a sid the client no
longer had returned before reading its payload, and the payload bytes were then
parsed as protocol lines. 1.18 makes this more likely: a message can be in
flight when its subscription is freed. The payload is now read and discarded.

### 1.20 NATS_LOG did not trace the server (done, `ed80947`)
The QEMU harness set `NoLog`, which wins over `ConfigureLogger`, so
`NATS_LOG=1` printed nothing. Found in `stone-esp32`'s copy of the harness,
while tracing 1.17. It now clears `NoLog` and turns on trace and debug.

### 1.21 wss:// from a URI did not check the server (done, `dc129ab`)
Found while drafting `CHANGELOG.md`. `create_websocket_uri("wss://...")` with
no TLS config set `skip_cert_verification`, and the WebSocket transport left
the rest to esp-tls: depending on its config, the connection failed or was
not checked. The constructor ran `validate_tls_config()` but only logged a
failure. The helper no longer sets the skip, and `connect()` runs the check
itself: TLS with no CA and no bundle is refused at once with
`NATS_ERR_INVALID_CONFIG`, over TCP and WebSocket. The README example passes
the bundle.

**Done when:** the helper with no CA is refused with that error, and with a CA
connects (TestWebSocketTLS).

### 1.7 Delete the APIs a device should not call
Streams, consumers and buckets are set up by a NATS admin, not by the devices that
use them. Every line kept is a line we test and maintain.

**Delete:**
- Stream create, delete and info.
- Consumer create, delete, pause and resume, ordered consumers (they create a
  consumer).
- KV bucket create.
- Object Store, all of it.
- JetStream account info, direct get.

**Keep:**
- Connect, publish, subscribe, request, headers.
- KV get, put, delete and watch on a bucket that already exists.
- JetStream publish with ack.
- Fetch, ack and nak on a pull consumer that already exists.

`kv_watch` is a plain subscription to `$KV.<bucket>.<key>` (line ~3521): it sees
new writes only, not the current value. That is enough. Document "get, then
watch" in the header rather than building a JetStream watcher.

**Done when:** the deleted APIs and their types, parsers and tests are gone, the
example builds, and the README lists what remains.

`drain()` went too, after the rest of 1.7 (`920b8eb`): it unsubscribed, flushed
and disconnected, freeing subscriptions without the care the rest of the client
takes. `flush()` then `disconnect()` does what a device needs.

### 1.8 Check what the README claims, after 1.7
For each feature that survives 1.7, the README says one of: covered by an
integration test, verified by hand on a board (which board, which ESP-IDF), or
unverified.

**Done when:** that table is in the README.

---

## M2: API 2.0 (breaking changes allowed, there are no users yet)

### 2.1 Callbacks carry context
Confirmed: `typedef void (*sub_cb)(nats_msg_t e)`, `timeout_cb`, `event_cb` and
`connect_cb` are bare function pointers with no user data. A handler cannot belong
to an object, so services and the ESPHome component cannot be built cleanly. This
blocks M3.

**Fix:** `std::function` everywhere. ESPHome already uses it, and a lambda that
captures `this` fits in its small buffer without a heap allocation. In the same
change, say in the header that a message's pointers are only valid until the
callback returns (the buffer is freed right after, line ~1700).

**Done when:** every callback in the public API is a `std::function`, and the
example binds a member function.

### 2.2 Errors and disconnects carry a reason
`on_error`, `on_disconnect` and `on_connect` take no arguments, so the application
has to poll `last_error()`, which a later event may already have overwritten. Pass
a code and the server's text, and for a disconnect its cause: network, server
error, authentication, stale connection, closed by the application.

**Done when:** the application can tell an expired credential from a dropped Wi-Fi
link without reading logs.

### 2.3 Inbox prefix set at runtime
Confirmed: `NATS_INBOX_PREFIX` is a compile-time `#define` (`config.h:49`). Every
device in a fleet shares `_INBOX.>`, so a role that lets devices make requests lets
each one read the others' replies. Make it a connection option (e.g.
`_INBOX_<code>`), so each device's subscribe permission can be narrowed to its own
prefix.

**Done when:** two clients with different prefixes, each allowed only its own,
can both make requests, and neither can subscribe to the other's.

### 2.4 Headers API
Headers are a raw string when publishing and a raw buffer when receiving. Add a
small header type: set and get by name, and read the status and description from
the first line. 1.4 and the service errors in 3.3 use it.

**Done when:** no caller has to `strstr` a header block.

### 2.5 The client copies the strings it keeps
Found by the stale-connection scenario: the constructor keeps the caller's
`hostname` pointer, and every reconnect reads it again. A caller that built the
hostname in a buffer it later frees gets a reconnect to garbage, long after the
first connect worked. `user`, `pass`, the server list, `ws_path` and the TLS
PEMs are kept the same way. The puppet works around it by keeping them alive.

**Fix:** copy them in the constructor (and in `set_auth`, 4.2), free them in the
destructor. A device holds a few hundred bytes of them.

**Done when:** the puppet passes its strings from a buffer it frees right after
`connect`, and every scenario still passes.

---

## M3: Running the client, request/reply, services

### 3.1 The client runs its own task, and that is the only way it runs
Confirmed: today the application calls `process()` in a loop, and when the
connection is down `process()` calls the blocking `connect()` (default timeout
5 s, plus DNS and a TLS handshake). ESPHome's `loop()` must not block for more than
a few tens of milliseconds.

**Fix:** the client starts its own FreeRTOS task (stack size, priority and core
are options) and `process()` leaves the public API. One model to build, document
and test. Callbacks run on the client's task, and the header says so. Code that
must run elsewhere (ESPHome's main loop) hands the work over itself.

**Done when:** an application starts the client and never calls `process()`, and a
reconnect never blocks the application's tasks.

### 3.2 Blocking request
`request(subject, data, timeout)` blocks the calling task until a reply, a timeout
or no-responders (1.4). It is a semaphore around the existing request. Called
from the client's own task, it returns an error instead of deadlocking.

Requests keep one subscription each, as today. Devices make few requests, and the
shared-inbox version is deferred.

**Done when:** a second task makes a blocking request and gets each of the three
outcomes.

### 3.3 Services (NATS micro)
Implement the NATS services protocol (ADR-32), the one `nats micro` and the Go,
Rust and JS clients use:

- `$SRV.PING|INFO|STATS`, then `.<name>` and `.<name>.<id>` variants.
- A service with name, version, description and metadata; endpoints with optional
  groups and metadata; queue group `q` by default.
- Error replies use the `Nats-Service-Error` and `Nats-Service-Error-Code` headers.
- Stats per endpoint: requests, errors, processing time, last error.
- Its own header on top of the public API (needs 2.1 and 2.4). A firmware that does
  not use services does not compile it.

**Done when:** a Go test reading the device's `$SRV` replies with `nats.go`'s
`micro` types sees what the device registered, and a request reaches an endpoint,
including an error reply.

### 3.4 JetStream domain
Confirmed: `$JS.API` is hard-coded in every JetStream and KV call (e.g. line
~3427). A device on a leaf reaches the leaf's domain, and the same device on the
hub reaches the hub's: if it fails over, its KV reads and writes silently go to a
different store. Add a `domain` option that gives `$JS.<domain>.API`. After 1.7,
only the calls that survive need it.

**Done when:** a KV get with `domain: hub` reaches a bucket on a server whose
JetStream domain is `hub`.

---

## M4: Authentication

### 4.1 Built-in Ed25519 signer
Today the application must supply `sign_fn`, decode the seed itself and also pass
`nkey_public`. Add a signer that decodes a NATS seed (base32 and CRC16), derives
the public key and signs the nonce, using libsodium, which ESP-IDF ships as a
component. Upstream says mbedTLS PSA can do Ed25519 through `psa_sign_hash`; I do
not believe mbedTLS implements EdDSA, so check before choosing it.

**Done when:** a `.creds` file is enough to connect, with no extra code.

### 4.2 Authentication failures and replacing the credential
`Authorization Violation`, `User Authentication Expired` and a revoked user end the
connection. Report each as its own reason (2.2), and let the application set a new
credential before the next attempt (`set_auth` safe to call while reconnecting).
Our platform rotates credentials (`POST /api/me/nats-creds/rotate`), and a device
has to recover without a reboot.

**Done when:** a test revokes the user, the application gets the reason, and the
client connects with the new credential.

---

## Deferred: build when something needs it

| Item | Build it when |
|---|---|
| One shared reply inbox for all requests | A device makes enough requests that a SUB/UNSUB each shows up |
| Cluster server discovery (`connect_urls`) and lame duck mode | Listing several server URLs stops being enough |
| Generating an NKey on the device | We decide ESP32s hold their own keys (`POST /api/me/keys`) |
| `namespace nats` and renaming the header | Someone links both libraries into one build |
| Moving other `#define`s to runtime options | A device needs one of them changed at runtime |
| Splitting the header-only library into `.cpp` files | Build times hurt |
| Firmware updates over NATS | The platform layer exists and needs OTA |
| Anything specific to Stone Age | Never here: it belongs in the platform-layer repo |
