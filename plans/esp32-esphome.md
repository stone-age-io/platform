# Plan: stone-esp32 for ESPHome

Status: **phases 1 to 4 written, not tagged.** As of 2026-12-04 the component
is on `stone-esp32` main, and CI compiles it with ESPHome 2026.11.2 for ESP32,
C3, S3 and C6, once from git at the pushed commit as users get it. It has not
run on a board. Next: the board checklist in the README, then 0.2.0, after
0.1.0.

Decided 2026-12-03: the component is Python and C++
like every ESPHome component, and its Python only declares config and
generates code. It is phase 6 of `esp32-platform-layer.md`.

An ESPHome device as a Thing on this platform, by wrapping `stone-esp32`. An
ESPHome user already writes YAML, `secrets.yaml` and automations. This
component lets that YAML make the four calls the library has: `report()`,
`publish()`, `on_desired()` and `add_command()`. `health` and the micro
service come with the library, unchanged.

**The rule: the YAML is the library's API, and nothing more.** Each key maps to
one library call. The component adds no conventions, because `stone-esp32`
already holds them. The only code it adds is a hand-off between the client's
task and ESPHome's loop (below). A feature earns a place when an ESPHome user
cannot do it with an automation and a lambda.

---

## What it is not

- **Not a way to map entities.** There is no `sensor:` list that reports
  itself, and no `number` or `switch` platform that follows the twin. An
  automation does that in one line (`on_value:` then `stone_esp32.report`).
  An entity platform is three more platforms to keep in step with ESPHome.
- **Not a second way to get the credential, except the web page.** ESPHome
  users flash YAML, not partitions. `web_config: true` (2026-12-12) is the one
  exception: a `/stone` page on ESPHome's web server writes NVS namespace
  `stone`, key by key over the YAML, so one build serves every Thing of a type.
  See `esp32-platform-bootstrap.md` and `stone-esp32/docs/esphome.md`.
- **Not a Home Assistant bridge.** It sits next to ESPHome's `api:` and
  `mqtt:` and knows neither of them.
- **Not its own repo.** It lives in `stone-esp32` under `esphome/components/`,
  so the wrapper moves with the API it wraps and tags with it.

## The YAML

```yaml
external_components:
  - source:
      type: git
      url: https://github.com/stone-age-io/stone-esp32
      ref: v0.2.0

esp32:
  framework:
    type: esp-idf

stone_esp32:
  code: S01
  prefix: sensor.S01
  servers: tls://nats.example.com:4222
  creds: !secret stone_creds  # the .creds file the console downloads
  # ca: optional PEM; without it, ESP-IDF's certificate bundle

  desired:
    - prop: interval
      lambda: |-                       # json is nullptr when the key is deleted
        if (json == nullptr) return false;
        int s = atoi(json);
        if (s < 5 || s > 3600) return false;
        id(interval_s) = s;
        return true;                   # accepted: echoed to the twin

  commands:
    - name: blink
      then:
        - light.toggle: status_led

sensor:
  - platform: wifi_signal
    name: rssi
    on_value:
      - stone_esp32.report:
          prop: rssi
          json: !lambda 'return to_string((int) x);'

button:
  - platform: template
    name: doorbell
    on_press:
      - stone_esp32.publish:
          suffix: events.doorbell
          data: '{}'
```

**The credential is compiled into the firmware.** Anyone holding the image
holds the Thing's credential. The README says so and points at ESP-IDF's
flash encryption. Rotating the credential means flashing again: the console
downloads a new `.creds`, and OTA delivers it.

## How it works

- **`setup()`** builds the `StoneConfig` from the YAML, registers `desired`
  and `commands`, and calls `start(0)`, which does not wait. The client then
  connects on its own task, as it does after any disconnect. `setup()` must not
  block, or ESPHome's watchdog and safe mode see a hang. The setup priority is
  after Wi-Fi.
- **A hand-off between the client's task and the loop.** Callbacks from the
  library run on the client's task. ESPHome entities may be touched only from
  ESPHome's loop. So the component keeps one queue, guarded by a mutex, and
  drains it in `loop()`:
  - **desired:** the library's callback queues `(prop, value)` and returns
    false. In `loop()` the user's lambda runs, and if it returns true the
    component calls `report(prop, value)` itself. That is the echo the library
    would have made, done from the loop. These are the only lines that repeat a
    convention, and they repeat it exactly.
  - **commands:** the library's handler queues the command and responds `{}`
    at once: accepted, and it will run. In `loop()` its `then:` actions run. A
    reply must be sent on the client's task, and waiting there for the loop
    would stall the client's pings.
- **The actions** `stone_esp32.report` and `stone_esp32.publish` call the
  library from the loop. The library already takes calls from any task.
- **`id(stone).thing()`** hands a lambda the `StoneThing`, and `.nats()` on it the
  client, for anything the YAML does not do: other subjects, requests, other
  KV keys. Its callbacks run on the client's task, as the library's do.
- **The Python** in `__init__.py` validates the config, generates the C++,
  and adds `stone-esp32` as an IDF component at the same git ref. Its
  `idf_component.yml` brings in the pinned `nats-esp32`, so there is still only
  one pin.

## Risks to settle in phase 1

All three settled by reading ESPHome 2026.11.2. 1: it builds with ESP-IDF
5.5.6, which CI already covers. 2: `add_idf_component` takes a `path`, and the
external component is a checkout of `stone-esp32`, so it passes the repo root:
the library comes from the same checkout and ref, and `nats-esp32` from its one
pin. 3: a git source looks in `esphome/components` by default, so the YAML
needs no `path:`. One more turned up: ESPHome builds without the certificate
bundle unless a component asks, so the component calls
`require_certificate_bundle()`.
Another, caught by compiling from git in CI: ESP-IDF names a path dependency
after its directory, and ESPHome clones into a directory named by a hash, so
the component names the dependency after the directory (`7b5232b`).

1. **The IDF versions.** ESPHome 2026.4 moved to ESP-IDF 5.5.4. Check what the
   pinned ESPHome builds with. CI covers 5.5 and 6.0, so an older IDF means
   either more CI or a floor in the README, not code.
2. **Pulling an IDF component from git.** Check that `add_idf_component`, or
   whatever ESPHome now calls it, takes a git URL and ref. Check too that the
   native ESP-IDF toolchain (the default since 2026.7) resolves its
   dependencies through the component manager. If the component cannot pull
   `stone-esp32`, it copies nothing in: settle this before writing anything
   else.
3. **`path:` on a git source.** Check that it exists, or else move the
   component to `components/` at the repo root.

## Testing

- **CI compiles** the example YAML for ESP32, C3, S3 and C6 with ESPHome
  pinned to one version, in ESPHome's own Docker image. ESPHome is bumped on
  purpose, never by `latest`.
- **No QEMU.** What the component adds is a queue and a drain. Everything
  else is the library, and the library's QEMU scenarios already test it.
  Getting ESPHome onto QEMU's emulated Ethernet costs more than it would catch.
- **One board runs a short checklist** before the tag. It connects over Wi-Fi.
  A desired value set in the console is applied and echoed, and a refused one
  shows "differs". A command runs its actions. `health` shows the Wi-Fi check
  with an RSSI.
- **The Python is never run locally.** CI's compile is its test.

## Phases

1. **Done** (`c93506f`, `7906eab`). **The skeleton and the risks.** `esphome/components/stone_esp32/` with an
   empty `stone_esp32:` that only connects, and a CI job that compiles it for
   the four chips. Settle all three risks.
2. **Done** (`929653e`). **Report and publish:** the two actions, and the example YAML.
3. **Done** (`2efb41b`). **Desired and commands:** the queue, the echo from the loop, and the
   `{}` reply.
4. **Written** (`4560137`), with three small additions: a command's actions
   get the request's data as `x`, a `stone_esp32.connected` condition, and
   `dump_config` lists the desired props and commands. **The README section
   and the board checklist.** Then `stone-esp32` tags
   0.2.0. 0.1.0 tags first, after its own checklist, and does not wait for
   this.

Since phase 4: the loop sleeps until something is queued (`1e727d3`).
`loop()` turns itself off when the queue is empty, and `queue_()` turns it
back on with `enable_loop_soon_any_context()`, which is safe from the
client's task. The mutex is no longer taken on every pass.

## Deferred: build when something needs it

- A command that answers with data (a lambda returning the reply). It needs a
  reply from the loop, so the client would have to wait, or reply later.
- Triggers for `on_connect` and `on_disconnect`.
- Entity platforms (`number`, `switch`, `select`) that follow the twin.
- ~~The credential from NVS, for fleets flashed with one image.~~ Built as
  `web_config`, 2026-12-12.

## Open questions

1. Should a command's reply say more than `{}`, for example the time the
   command was queued? Not until a caller reads it.
