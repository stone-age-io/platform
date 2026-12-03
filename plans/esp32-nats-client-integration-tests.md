# ESP32 NATS client: integration tests

Issue 0.3 of [the 2.0 issue list](./esp32-nats-client-2.0.md). Today the only
tests are `tests/host`, which check the parsers and utilities with fake ESP-IDF
headers. Nothing connects to a `nats-server`, which is how mTLS shipped broken
(upstream #26). Every "done when" in the issue list that mentions a server needs
this.

**The rule: one automated setup, as small as the scenarios allow.** Add a second
setup, a fault or a check only when a scenario needs it.

## What it is

- **The client runs on an emulated ESP32 in QEMU**, the only automated target. It
  runs the real lwIP, mbedTLS and FreeRTOS on a real memory map.
- **A test firmware, the puppet,** does only what it is told over the serial
  console and prints what happened.
- **A Go test program** starts `nats-server`, drives the puppet, and holds every
  scenario and every assertion.
- **Real boards** get a short checklist by hand before each release. Wi-Fi cannot be
  emulated, so it is only tested there.

No Python in the parts we write. `idf.py` is Python, but it runs inside the
ESP-IDF container.

---

## Design

### The puppet

One firmware image for every scenario. It reads a command per line on the serial
console, calls the client, and prints a line for the result and for every
callback. It does no retries and no fixing up: if the client misbehaves, the
puppet prints exactly that, and Go decides.

Plain text, one line each, fields separated by spaces. A field that can hold
spaces or binary (a payload, a certificate) is base64:

```
> connect tls://10.0.2.2:4443 <base64 ca> <base64 creds>
< ok
< event connected
> sub 1 sensors.>
< ok
< event msg 1 sensors.a.temp - <base64 data>
< event error PERMISSION <base64 server text>
> stat
< ok heap_free=81234 sockets=1 stack_hwm=1520
```

A command is added when the first scenario needs it, not one per API.
Everything else the device prints (ESP-IDF logs) is kept for the failure output.

Control goes over the serial console, never over NATS, so the channel running a
test cannot be broken by the bug it is looking for.

### The Go side

A normal Go module run with `go test`. Each scenario is one Go test.

- **`nats-server` as a library** (`github.com/nats-io/nats-server/v2/server`), one
  per test, started and stopped by the test. A server with JetStream domain `hub`
  is enough for the domain issue (3.4): no leaf nodes, no clusters.
- **Credentials and certificates made fresh each run** with `nats-io/jwt` and
  `nkeys` (the libraries the platform uses) and the Go standard library for the
  TLS certificates. They reach the device in the `connect` command. Nothing secret
  is checked in.
- **`nats.go`** is the other end of requests, and its `micro` types check the
  device's service replies (3.3).
- **QEMU is started by the test** and its serial console is the puppet's. With
  QEMU's user-mode network the guest reaches the host at `10.0.2.2`.
- **On failure** the test prints the serial transcript and the server log in the
  `go test` output. Nothing else is saved.

### A proxy, for two faults

Two scenarios need to break a connection in a way stopping the server cannot: cut
a TLS handshake partway (1.2), and stop all traffic on an open connection
(stale-connection detection). For those, the test puts a small TCP proxy between
the device and the server, with two operations: close after N bytes, and stop
forwarding. Other scenarios connect straight to the server.

---

## Scenarios

Each is tied to a "done when" in the issue list.

| Scenario | Issue |
|---|---|
| Connect over TCP, publish, subscribe, request/reply | 0.3 |
| Connect over TLS with the run's CA | 0.3 |
| Server cert from an untrusted CA: refused, with a CA and with the bundle | 1.9 |
| Server sends two messages at once over TLS: both delivered without more traffic | 1.10 |
| Connect with mTLS to a server with `verify: true` | 1.1 |
| Wrong password refused, right one accepted | 1.12 |
| Cut the TLS handshake 20 times (proxy), then open a socket | 1.2 |
| Subscribe to a denied subject: connection stays up, error names it, other subscriptions keep delivering | 1.3 |
| Request with no subscriber: fails at once as no-responders | 1.4 |
| Stop forwarding (proxy): client notices by PING and reconnects | 1.8 |
| Restart the server: subscriptions come back, none twice | 1.8 |
| Connect over `ws://` and `wss://` | 1.8 |
| Disconnect reason: network vs authentication | 2.2 |
| Two clients with their own inbox prefixes, each allowed only its own | 2.3 |
| Blocking request from a second task: reply, timeout, no-responders | 3.2 |
| `$SRV.PING/INFO/STATS` match what the device registered; endpoint reply and error reply | 3.3 |
| KV get with `domain: hub` | 3.4 |
| Connect with only a `.creds` file | 4.1 |
| Revoke the user: reason reported, new credential set, client reconnects | 4.2 |
| Publish while the server is down, restart it: reconnect, subscriptions back, buffer sent, reconnection counted | 1.8, 1.13 |
| JetStream publish: ack, and a repeated message id acked as a duplicate | 1.8 |
| JetStream fetch: ack, nak, and nak with a delay | 1.8, 1.14 |
| Key-Value put, watch, delete | 1.8 |
| Token auth; a hostname from DNS, with TLS checking the certificate against it; failover between two servers; TLS 1.2 | 1.8 |
| The certificate bundle accepting a public CA | 1.8: by hand, `RELEASING.md` (needs an outside server) |

**After every scenario,** the test checks with `stat` that the socket count is
back where it started. **After the connect scenarios,** it checks that free heap
after 50 connect/disconnect cycles is within a tolerance of where it started, the
tolerance set once from measurement. The stack high-water mark is printed, not
gated.

Jitter (1.5) is a host unit test: QEMU time is not real time.

---

## CI

- **Image:** the official `espressif/idf` container, plus Go and Espressif's QEMU
  (`idf_tools.py install qemu-xtensa`). Built once and cached.
- **Every PR:**
  - the existing host tests;
  - the build matrix from issue 0.2;
  - every scenario, in QEMU on ESP32, on ESP-IDF 5.5 and 6.0 (mbedTLS 3 and 4).
    On 6.0 the puppet selects QEMU's OpenCores MAC through the `ethernet_init`
    component's own options (`ff52499`); without them it drives the real EMAC
    and panics at boot.
- **Nothing scheduled.** If the PR run gets too slow, add a nightly job then, not
  before.

## Before each release: by hand

`RELEASING.md` in the client repo, on Seeed XIAO ESP32-S3, C3 and C6 (there is
no original ESP32 on the bench; QEMU covers it). The example runs it:

- connect over TLS on Wi-Fi; publish, subscribe, request, call a service;
- turn the access point off for a minute and back on: the client reconnects and
  its subscriptions come back;
- check free heap after an hour;
- connect to `demo.nats.io` over TLS with the certificate bundle.

Automate it only after it has been done by hand twice and found something worth
catching.

---

## Where it lives

```
tests/
  host/          existing unit tests
  qemu/
    puppet/      ESP-IDF app: the test firmware
    *.go         the Go tests, server setup, proxy, serial
```

## Steps

1. **Spike: does QEMU networking work for us?** Build the current example for
   ESP32 with `CONFIG_ETH_USE_OPENETH=y` and `CONFIG_ETH_USE_ESP32_EMAC=n`, start
   it in QEMU, and connect to a `nats-server` on the host at `10.0.2.2`. These
   settings come from a third-party component's guide (espp), not Espressif's
   docs. If it does not work, stop and re-plan before writing anything else.
2. **Puppet and the first scenarios:** TCP, TLS, mTLS (1.1), denied subscription
   (1.3), no-responders (1.4). They are expected to fail on v1.4.0 and pass once
   M1 lands, so M1 work starts here.
3. **The proxy, with 1.2 and the stale-connection scenario.**
4. **The release checklist** (`RELEASING.md`).

Steps 1 to 4 are done.

Each later issue adds its scenario when it lands, and is not closed until it
passes.

## Open questions

1. ~~Does the step 1 spike work?~~ Yes.
2. ~~Which real boards?~~ Seeed XIAO ESP32-S3, C3 and C6. Still open: who runs
   the checklist.
