# Plan: stone-esp32, an ESP32 as a platform Thing

Status: **phases 1 to 5 done, not tagged.** As of 2026-12-03 all five are on
`stone-esp32` main with green CI: builds for ESP32/C3/S3/C6 and the QEMU
scenarios, on ESP-IDF 5.5 and 6.0. It pins `nats-esp32` `6080648`. Next:
the XIAO S3/C3/C6 boards run the release checklist, then `stone-esp32` tags
0.1.0 and `nats-esp32` 2.0.0. Phase 6 (ESPHome) is planned in `esp32-esphome.md`.

Decided 2026-12-03: the credential is a `.creds` file
in NVS; the ESP-IDF library comes first and ESPHome later; the repo is
`stone-age-io/stone-esp32`, public; the service name is the constant
`stone-esp32`; it develops against a pinned `nats-esp32` commit, and both tag
once the boards have run the release checklist.

`nats-esp32` is a general-purpose NATS client and stays that way
(`esp32-nats-client-2.0.md`). This repo holds what makes an ESP32 a Thing on
this platform: its identity, the digital twin, commands and health. It is an
ESP-IDF component that depends on `nats-esp32`. Every platform convention it
uses already exists for the edge agent. This repo reproduces those conventions
on a microcontroller. It invents none.

**The rule is the client's rule: the smallest layer that does the job.** A
helper earns its place by enforcing a platform convention that an application
would otherwise get wrong, such as the twin key format or pairing a desired
value with its echo. Anything else is the application's.

**One header, like the client.** No `.cpp` files, no registries, no plugin
points. `thing.nats()` hands over the client for anything the layer does not
do, so the layer never needs an option for it.

---

## What it is not

- **No HTTP to the platform.** The device holds a `.creds` file and speaks
  only NATS. Device-held keys (`POST /api/me/keys`) would need an HTTP client,
  the platform URL and the Thing's password on the chip. That waits until a
  deployment asks for it, along with the client's deferred "generate an NKey
  on the device" item.
- **No Wi-Fi or Ethernet setup.** The application brings the network up, then
  starts the layer. That is ESP-IDF's job and differs per board.
- **No creating buckets, streams or permissions.** An admin or the console
  creates them. The README lists what the Thing's NATS role must allow.
- **No stored liveness, no alarms, no thresholds.** "Is it answering" is
  `$SRV.PING` or the twin's timestamps. A threshold is a rule-router rule
  over `twin` (`ui/src/utils/twin.ts`).
- **No Nebula.** An ESP32 reaches NATS directly or through a site's leaf node.
- **No firmware updates.** That is the client's deferred OTA item, with the
  same trigger.

## Conventions it implements

All of them exist today. The source is in brackets.

| What | Convention | Source |
|---|---|---|
| Subject prefix | The Thing's resolved prefix, by default `{thing_type_code}.{thing}`, e.g. `sensor.S01`. The console resolves it; the device stores the result. | `ui/src/utils/subjectResolver.ts`, ADR 0003 |
| Reported state | KV bucket `twin`, key `thing.<code>.<prop>`. Only the device writes it. | `ui/src/utils/twin.ts` |
| Desired state | KV bucket `twin_desired`, the same key. Only operators write it. The device reads it and echoes what it accepted to the same key in `twin`. | `twin.ts`: "pair desired with an echo" |
| Commands | Endpoints of a NATS micro service, in group `<prefix>.cmd`. Metadata `code` is the Thing's code. | agent `internal/nats/handlers.go`; `thing-services.md` |
| Health | `<prefix>.cmd.health` answers with the agent's report shape: `ready`, `state`, `version`, `uptime`, `checks[]` of `{name, state, detail, fix}`. | agent `internal/health/health.go` |
| Events | Plain messages on `<prefix>.<suffix>`. | ADR 0003 |

**Behind a leaf node** the device writes the `twin` bucket on the site's own
server, and the agent relays it to the hub. Connected straight to the hub, it
writes the hub's `twin` bucket. In both cases plain `$KV.twin.<key>` reaches
the right bucket, so the layer sets no JetStream domain. An unusual topology
calls `thing.nats()->set_jetstream_domain()` (client 3.4).

## Identity: NVS namespace `stone`

| Key | Value |
|---|---|
| `creds` | The Thing's `.creds` file, as the console downloads it |
| `code` | The Thing's code, e.g. `S01` |
| `prefix` | The resolved subject prefix, e.g. `sensor.S01` |
| `servers` | Server URLs, comma-separated, e.g. `tls://nats.example.com:4222` |

**Writing it:** a CSV and ESP-IDF's `nvs_partition_gen`, which runs inside the
ESP-IDF environment like `idf.py`. The README gives the CSV. A `stone` CLI
command that downloads the creds and writes the CSV is open question 1.

**A credential that expired or was revoked:** the client reports an `auth`
disconnect (client 4.2). The layer logs it, reports `nats_credential: fail` in
health whenever it can connect at all, and keeps retrying. A new credential
means re-flashing NVS, or the application calling `set_creds()`.

## The API, roughly

```cpp
StoneThing thing(stone_config_from_nvs());   // or a struct the app fills
thing.on_desired("setpoint", [](const char* json) { return apply(json); });
thing.add_command("reboot", [](NATSServiceRequest& r) { ... });
thing.start();                                // connects; the client runs its own task

thing.report("temp", "21.5");                 // twin: thing.S01.temp
thing.publish("events.door", "{\"open\":true}");  // sensor.S01.events.door
```

- **`report(prop, json)`** puts `thing.<code>.<prop>` in `twin`, and keeps
  the latest value per prop. On every connect it puts all of them again. That
  covers a report made while offline with no dirty-tracking: the twin is
  state, so resending the newest value is always right. (The client's message
  buffer does not apply: `kv_put` refuses while disconnected.)
- **`on_desired(prop, cb)`**: on every connect the layer watches
  `$KV.twin_desired.thing.<code>.>` first, then reads each registered prop, so
  a write between the two cannot be missed. Duplicates are harmless because
  values are idempotent. When `cb` returns true, the layer echoes the value to
  the same key in `twin`. That is the pairing the console's "differs" relies
  on. A deleted desired key calls `cb(NULL)`.
- **`add_command(name, cb)`** adds an endpoint to the service. `health` is
  always there.
- **Health checks, a fixed set:** Wi-Fi RSSI if on Wi-Fi, free heap and its
  low-water mark, reconnections, and the last disconnect reason (an `auth`
  one is the credential). No way to add checks until an application asks; a
  command of its own answers anything else.

## Risks to settle in phase 1

Both settled. 1: `nats-esp32` `3f7a965` made `kv_get` a direct get, and the
QEMU scenarios run with the README's role, so a Thing reads only its own keys.
2: an empty group is none, and the phase 4 scenario checks every endpoint's
queue group is empty.

1. **Reading a desired value scopes badly.** The client's `kv_get` uses
   `$JS.API.STREAM.MSG.GET.KV_twin_desired`. A role allowed that subject can
   read every Thing's desired state in the org. A direct get
   (`$JS.API.DIRECT.GET.KV_twin_desired.$KV.twin_desired.thing.<code>.<prop>`)
   can be scoped to one Thing. The buckets allow it: the console's KV client
   defaults `allow_direct` to what the server supports
   (`@nats-io/kv` `kv.js`), and the agent's nats.go `jetstream` defaults it
   to true. So `nats-esp32` gains a direct-get `kv_get` (a client issue)
   before phase 3, and the README's role allows only the Thing's own keys.
2. **The service's queue group.** The agent turns it off: two Things with one
   code both act, and `$SRV.PING` shows both. Do the same.
   `NATSService::add_endpoint` defaults to `"q"`. Check that an empty group
   means none.

## Phases

Each phase adds one or two QEMU scenarios: the layer's behaviour, not the
client's again. The harness is copied from `nats-esp32`'s `tests/qemu`
rather than shared, because it is a `_test` package and a shared Go module
across two repos costs more than the copy. The Go side creates the buckets and
acts as the operator.

1. **Done** (`e6c85f4`, `b0e32d3`). **Repo, CI, identity.** The component depends on `nats-esp32` by git
   commit until it tags 2.0.0. CI runs the same build and QEMU matrix: ESP-IDF
   5.5 and 6.0, ESP32/C3/S3/C6. `stone_config_from_nvs()`, connecting with the
   NVS `.creds`, and `publish()`. Settle both risks.
2. **Done** (`d1fad8f`, `500c9c3`). **Reported state:** `report()`, with the latest value per prop kept while
   offline. Scenario: report while the server is down, restart it, and check
   that the twin holds the newest value only.
3. **Done** (`17b3d67`, `f46ba1f`). **Desired state:** `on_desired()` with the echo. Scenarios: a desired value
   set before boot is applied on connect; one set while running is applied and
   echoed; a refused value is not echoed; a deleted key calls `cb(NULL)`.
4. **Done** (`364c9c2`, `507bf02`). **Commands and health:** the service, `health`, `add_command()`.
   Scenario: nats.go's `micro` reads `$SRV.INFO`, with metadata `code` and the
   `<prefix>.cmd` subjects, and `health` returns the agent's shape.
5. **Done** (`0c8df48`), except the tag. **The example and README**, including
   the NATS role a Thing needs. Then tag 0.1.0, after the boards.
6. **Later, separately: the ESPHome component**, wrapping this library once its
   API has settled. Its plan is `esp32-esphome.md`.

What the phases turned up:
- **The client dropped a KV delete** (phase 3). A delete arrives as an HMSG
  with a reply, six fields, and the client split lines into at most five.
  Fixed in `nats-esp32` `6080648`, which also frees a request's subscription.
  Without that, a Thing reporting every 30 s runs out of subscriptions in
  about 8.5 hours.
- **"Connected" is not "subscribed"** (phase 4). The device says connected
  once it has sent its SUBs, as nats.go does. A request sent at once can reach
  the server first and get no responders. The scenarios ask again for up to
  10 s; a console asking right after a reconnect sees the same thing.
- **The harness needs a system account** for JetStream in operator mode, and
  a restarted server must clear the `TrustedKeys` the first start filled in.
  `NATS_LOG` traces the server only if `NoLog` is cleared too (fixed in both
  harnesses, `nats-esp32` `ed80947`).

Added after phase 5, 2026-12-04: `TestDesiredState` covers a value changed
while the device was away (`f390136`). The server restarts and the value is
put before the device is back, so the get on connect delivers it.

## Open questions

1. Who writes NVS: the README's CSV with `nvs_partition_gen`, or a `stone`
   CLI command that also downloads the Thing's creds? The CSV is enough to
   start.
2. ~~The service name.~~ `stone-esp32`, a constant, as the agent's is
   `stone-agent`: one `$SRV.PING` finds every device.
   `thing_types.service_name` (`thing-services.md`, parked) can declare it
   per type later.
3. ~~Release order.~~ A pinned `nats-esp32` commit; both tag after the boards
   run the checklist.
