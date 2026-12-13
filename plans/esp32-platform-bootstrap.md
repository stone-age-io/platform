# Plan: stone-esp32 bootstraps from the platform

Status: **phases 0 to 3 done, 2026-12-13.** Phase 2, the page's Platform
mode, has run on an ESP32-C6 against ui.stone-age.io: a Thing with a
device-held key signed in, enrolled, and connected over `wss://`. Phase 3
has too: a revoke on the platform is followed, within seconds and with no
restart, by a new key and a connection. Phase 4 remains.
Phase 1 as it was recorded:
`NATSNKeys::create_user_seed()` shipped in `nats-esp32` 2.1.0; its host tests
against Go's `nkeys` pass in CI, and `stone-esp32` pins 2.1.0.
`stone_platform_bootstrap()` is written in `stone_esp32.h` and compiles and
links in an ESPHome build for the ESP32-C6. Its QEMU scenarios pass in CI on
ESP-IDF 5.5 and 6.0; it has not run on a board or against the real platform. It
builds on `web_config`, the `/stone` page on ESPHome's web server, committed
to `stone-esp32` and run on an ESP32-C6 (save, refuse, fall back, forget,
health over NATS); `esp32-esphome.md` now says so.

A device flashed with no identity, then set up from its web page with three
things: the platform's URL, the Thing's login email and its password. The
device signs in to the platform as the Thing, makes its own NKey pair, enrolls
the public key, takes the JWT the platform signs, and connects. Nobody copies
a `.creds` file, and the seed never leaves the device.

**The rule is the repo's rule: reproduce the agent, invent nothing.** The agent
already has this flow, in `nats.auth.type: "platform"`
(`agent/docs/credentials.md`, `agent/internal/platform/`). It has device-held
keys too (`device-held-keys.md`, built, agent v0.11.0). This plan ports that
flow to a microcontroller. The one platform change it asks for (phase 4) is a
route the agent's own rule comments already point at.

---

## What it is not

- **Not an operator login on the device.** The page never takes a console
  user's password. A Thing's password unlocks one Thing: its own record, its
  own NATS identity, and enrollment of a key only when none is enrolled.
- **Not a replacement for the manual page.** Today's fields (code, prefix,
  servers, CA, `.creds`) stay, as "manual" mode. A device on a NATS server that
  is not this platform, or on a site that cannot reach it, still needs them.
- **Not the agent's sync timer, at first.** The agent polls the credential's
  revision every 24 hours. The ESP32 re-reads it only when it must (phase 3).
- **Not Nebula.** An ESP32 runs no Nebula. It enrolls `nats_public_key` only.

## What the operator does

1. In the console, or with `stone thing provision`, make the Thing with a NATS
   identity in `auto` mode with `device_key` set. Record the Thing's email and
   the password the platform prints once.
2. Flash the firmware. Every device of the type gets the same image.
3. Open `http://<device>/stone`, choose **Platform**, and give the platform URL,
   the email and the password. Save.
4. The device restarts, enrolls, and connects. The page shows the code, the
   prefix and "connected".

Until phase 4 the page also asks for the prefix and the NATS servers (below).

## How it works

### The library: one blocking call

`stone_esp32.h` gains a platform client, so a plain ESP-IDF application gets it
as well as ESPHome:

```cpp
struct StonePlatform {
    std::string url;       // https://platform.example.com
    std::string identity;  // the Thing's email
    std::string password;
};

// Signs in, enrolls a key if the platform has none, and fills out->creds and
// out->code. Blocks for a TLS handshake or two: call it from a task, after
// the network is up. On failure returns false and says why.
bool stone_platform_bootstrap(const StonePlatform& p, StoneConfig* out, const char** error);
```

The calls are the agent's `EnsureCredentials` with `credsFor`:

1. `POST /api/collections/things/auth-with-password?expand=nats_user` with
   `{"identity", "password"}`. This is the one call that carries the Thing's
   NATS record.
2. If a code is already configured, it must equal the record's `code`. A
   mismatch fails, as in the agent (`finishAuth`). If no code is configured,
   the record's code is the code.
3. If the record's NATS user is platform-held (`device_key` false), its
   `creds_file` is the credential. The agent supports both, and this path costs
   nothing extra.
4. If it is device-held, apply the agent's rule. **If the platform has no key
   for me, make a new one. Never send again a key the platform dropped.**

   | The platform's `public_key` | The device |
   |---|---|
   | empty | makes a seed, writes it to NVS, then `POST /api/me/keys` `{"nats_public_key"}` and reads the NATS user again |
   | the same as mine | goes on |
   | something else | stops: an owner or admin enrolled another key (`409` from the route means the same) |

   Write first, then enroll. A crash in between leaves a key nobody enrolled,
   and the next boot finds the platform empty and makes another.
5. Build the `.creds` from the record's `jwt` and the local seed, in the
   format `jwt.FormatUserConfig` writes, and store it in the NVS key `creds`.

After step 5 the device is exactly a device provisioned by hand. Every later
boot reads `creds` from NVS and connects, with no platform call. A platform
that is down never stops a device that has enrolled.

### NVS

Namespace `stone`, as today. Keys are at most 15 characters.

| Key | What |
|---|---|
| `platform` | The platform URL |
| `identity` | The Thing's email. Its presence selects platform mode (phase 2: not `platform`, which the YAML can default) |
| `password` | The Thing's password |
| `seed` | The device-held NATS seed, `SU...`. Written before enrollment |
| `creds` | The built `.creds`, as in manual mode |
| `code`, `prefix`, `servers`, `ca` | As in manual mode |

**The password stays in NVS, and there is no session token.** The agent keeps
a 7-day session token so that it can drop the password. An ESP32 can be
switched off for a month, and then its token is dead and it cannot recover
alone. The agent's own advice is to keep the password on a device that is
often offline. In NVS the password is as exposed as the seed beside it, and it
reaches no further: it can do on the platform what this Thing can do. So the
device signs in with the password each time it needs the platform, which is
rarely, and keeps nothing else.

### HTTPS

- `https://` only, checked against the certificate bundle, or against `ca`
  when one is set. A plain `http://` URL is refused, as the agent refuses one
  without `allow_insecure_url`. There is no such flag here.
- `esp_http_client`, one request at a time, before the NATS client starts. The
  bootstrap and the WebSocket transport never hold a TLS session at the same
  time.
- `cJSON` reads the responses. The library already uses it for `health`.

### The page and the YAML

- The page gets a **Platform / Manual** switch. Platform shows URL, email,
  password, and until phase 4 the prefix and the servers. Saving checks the
  fields' shape, writes NVS and restarts, as today. The bootstrap runs at boot,
  on a task the component starts, not on the web server's task: a TLS
  handshake there would stall every other request, and the server's task stack
  is small.
- The page shows the bootstrap's state: signing in, enrolling, connected, or
  the error (wrong password, code mismatch, foreign key, platform
  unreachable). A failed bootstrap keeps the fields, so the operator fixes one
  and saves again.
- The YAML can give `platform_url:` as a default, as `servers:` is a default
  today. The email and the password never go in YAML. They are per device, and
  the point is one image for many devices.
- **Forget saved settings** erases the namespace, the seed included. The
  enrolled key then belongs to nobody. Re-enrolling needs an operator to revoke
  it on the platform first. The page says so before it erases.

## The platform gap: the prefix and the servers

A Thing signed in to the platform can read its own record and its own NATS
user, and nothing else. `thing_types`, `locations` and `organizations` have no
Thing branch in their rules. So the device cannot read the subject prefix
template (`{org}`, `{location}`, `{thing}`, `{thing_type_code}`), nor fill it
in. `/api/client-config` returns `natsWebsocketUrls`, the WebSocket listeners
a browser dials and an ESP32 can dial too, but it requires a `users` login.

The rule comment on `nats_users` says how edge features get more: "extend that
route instead", not another rule branch. Phase 4 does that:

- **`GET /api/me/thing`**, Thing auth. It answers `{"code", "subject_prefix"}`,
  with the prefix resolved on the server, where the type, location and
  organization are readable. The platform resolves prefixes in one place, and
  the device repeats no template logic.
- **`/api/client-config` accepts a Thing as well as a user.** That gives the
  device the same WebSocket URLs the console dials.

With both, the page asks for three fields. Without them, the page asks for the
prefix and the servers as well, and everything else in this plan still works.

Noticed while reading for this: the agent asks for `expand=nats_user,location`
and warns when the location differs. The `locations` view rule has no Thing
branch, so the expand most likely comes back empty and the warning never
fires. Check that in the agent. It is not this plan's to fix.

## Risks to settle in phase 1

What phase 1 found, in order:

1. **Settled.** `REQUIRES esp_http_client` in `stone-esp32`'s CMake is enough.
   ESPHome's exclusion list removes components only from the initial set, and
   ESP-IDF adds back any component another one requires. An ESPHome build for
   the C6 that calls the bootstrap links `esp_http_client_open`; flash use
   rose from 61.7% to 64.7%. The component need not ask for it. Phase 2 may
   still call `request_http_client()` from `to_code`, the documented way to
   ask; that it links without it has been checked, that it handshakes has not.
2. **Settled by order, not measured.** The bootstrap closes each HTTP client
   before it returns, and the NATS client starts after it, so the two TLS
   peaks never overlap. The C3 measurement waits for a board.
3. **Settled.** One buffer, capped at 16 KB, refused above it. A Thing with a
   platform-held identity answers with a few kilobytes: a JWT and a `.creds`.
4. **Settled.** `esp_wifi_get_mode()` says whether the radio is on. When it is
   not (Ethernet, or Wi-Fi not started), the bootstrap calls
   `bootloader_random_enable()` around making the seed and disables it after.

The list as written before phase 1:

1. **`esp_http_client` in an ESPHome build.** ESPHome 2026 builds with a
   trimmed list of ESP-IDF's own components. Check that adding it to
   `stone-esp32`'s `REQUIRES` pulls it in, or that the component must ask for
   it, as it asks for the certificate bundle today.
2. **Heap with two TLS clients.** Measure the bootstrap's peak on a C3, the
   smallest chip in CI. The NATS client starts after the bootstrap releases its
   session, so the peaks never add.
3. **The size of the auth response.** The record with its NATS user expanded
   holds a JWT and, for a platform-held identity, a `creds_file`. A few
   kilobytes. Read it into one buffer with a cap, and refuse a larger body.
4. **Random numbers.** libsodium's `randombytes_buf` on ESP-IDF draws from
   `esp_random()`. That is a true RNG only while Wi-Fi or Bluetooth is on, or
   after `bootloader_random_enable()`. The seed is made after Wi-Fi is up, so
   this holds, but the code checks for it rather than assume it.

## Testing

- **QEMU.** The harness gains a small HTTP server in Go that answers the three
  routes the way the platform does: `auth-with-password`, `GET` of the NATS
  user, and `POST /api/me/keys` with `200` and `409`. The harness signs the JWT
  for the key the device enrolled, with the operator keys it already makes, so
  the device then connects to the test `nats-server` for real. Scenarios: first
  boot enrolls and connects; a second boot makes no platform call; a foreign
  key stops it; a code mismatch stops it; a platform-held identity uses
  `creds_file`.
- **Not the real platform in CI.** The e2e suite in this repo already tests
  the routes. The fake server is checked against them by reading, and the
  board checklist runs against a real platform.
- **The board checklist** gains: a freshly erased board enrolls from the page
  and connects; a wrong password shows on the page; the console shows the
  enrolled public key; **Regenerate** on the identity, then a restart, still
  connects (phase 3).

## Phases

0. **NKey creation in `nats-esp32`.** `NKeys` can decode a seed, derive its
   public key and sign, but cannot make a seed. Add `create_user_seed()`: 32
   bytes from `randombytes_buf`, the two prefix bytes, the CRC-16, base32. The
   format belongs to the client, and the client's host tests cover it against
   seeds from Go's `nkeys`. `stone-esp32` bumps its pin. **Released** in
   `nats-esp32` 2.1.0, with `encode_user_seed()` for bytes the caller has and
   `KEY_BUF_SIZE`; `stone-esp32` pins 2.1.0.
1. **The library.** `StonePlatform` and `stone_platform_bootstrap()`, both
   identity kinds, NVS as above, and the QEMU scenarios. Settle the four risks
   first. **Written.** The call takes the code from `config` and checks it,
   and returns the code and the `.creds`; the caller stores them, so the page
   decides when to write NVS. It writes only `stone/seed` itself, before it
   enrolls. `tests/qemu/platform_test.go` has a fake platform (the three
   routes, `409` included) and three scenarios: a platform-held identity, a
   device-held one (enroll, run again without enrolling, revoke and enroll a
   new key, each time connecting to a real server), and the refusals (no
   `https://`, a wrong password, an unknown CA, no credential, a code
   mismatch, a key with no seed here, a `409`, a foreign key). All three pass
   in CI on ESP-IDF 5.5 and 6.0.
2. **The page.** The Platform / Manual switch, the bootstrap task, its state on
   the page, `platform_url:` in the YAML, the ESPHome page in the docs, and the
   board checklist. **Done**, and run on an ESP32-C6 against ui.stone-age.io
   with Thing S03 (device-held key, org 816tech): a wrong password stops with
   the platform's refusal; an unresolvable URL retries at 5, 10, 20 s; the
   right password enrolls and connects, and `health` answers; saving the
   password again signs in without enrolling; a restart connects from NVS with
   no sign-in. The sign-in task used about 3.9 KB of stack, so it has 8 KB.
   What changed from the design:
   - **The email selects platform mode, not the URL.** `platform_url:` in the
     YAML is a default, so the URL's presence would put every device of an
     image in platform mode.
   - **The platform's certificate is checked against the bundle only.** The
     page's CA field is the NATS servers'. A platform with a private CA needs
     a field of its own; deferred until one exists.
   - **A transient failure retries; a refusal stops.** The library reports
     which (`transient`): no answer, 5xx and 429 retry with backoff up to
     5 minutes; anything else waits for a change on the page.
   - **Saving signs in again** when the URL, the email, the password or the
     code changes: the stored `creds` is erased, the seed kept.
   - Found on the bench: `stone nats-user create` without `--active` makes an
     inactive identity. The key enrolls, no JWT is signed, and the device
     says "is the identity deactivated?", which was the cause.
3. **Taking a new JWT.** A role edit, a signing-key rotation or **Regenerate**
   re-signs the JWT on the platform, and the device holds the old one. The
   agent finds out with its 24-hour poll. The device finds out when the server
   refuses it: on an authorization failure, it signs in again, reads the NATS
   user, rebuilds `creds`, and reconnects. That is one platform call per
   refusal and none otherwise, and the trigger is the moment the device needs
   it. Backoff keeps a revoked device from hammering the platform. If the user
   is revoked (`public_key` empty), the device stops and says so. It does not
   enroll a new key on its own, because a revoke is an operator's decision.
   **Settled, 2026-12-13: the device follows the agent** and enrolls a new
   key after a revoke. Locking out a lost device is a password reset, then a
   revoke, as the agent's `credentials.md` says. **Done**, as built:
   - The library: `StoneThing::on_auth_refused`, from the client's `on_error`
     for `NATS_ERR_AUTH_FAILED` (it fires on a refused CONNECT too, where
     `on_disconnect` does not), and `StoneThing::set_creds()`, which the
     client takes at its next attempt. QEMU: `TestCredsReplaced`, an expiring
     JWT replaced live.
   - The component: the first refusal signs in again at once, on the sign-in
     task, with the password read from NVS (not kept in RAM). Further
     refusals wait 1 min, doubling to 1 h, until a connection resets it. A
     platform refusal erases the dead `creds`, closes the client and turns
     off the watchdog; the next start signs in once, and stops.
   - Run on the C6 with S03: revoke gave `User Authentication Revoked`, a new
     key enrolled, connected in about 13 s; a password reset then a revoke
     stopped it with no further attempts; the new password on the page
     brought it back with another key.
   - **What it does not cover:** a role edit or **Regenerate** re-signs the
     JWT and the server keeps accepting the old one, so the device never
     hears of it. Saving the password on the page forces a sign-in. The
     deferred periodic sync is the general answer, as the agent's 24-hour
     poll is.
   - Also in phase 3, on request: ESPHome's page at `/` stays, with a "Stone
     Age settings" button from `esphome/stone-link.js` (`web_server:
     js_include:`). The component cannot add it alone: ESPHome builds its
     page from `web_server:`'s settings at compile time.
4. **The platform routes**, in this repo, which can go in parallel with 1 to
   3: `GET /api/me/thing` and Thing access to `/api/client-config`, with their
   e2e tests. Then the page drops the prefix and servers fields when the
   platform answers.

## Deferred: build when something needs it

- `cmd.rotate_creds` (`POST /api/me/nats-creds/rotate`), as the agent has.
  Rotation is an operator's tool, and **Regenerate** in the console does the
  same from the platform side.
- A periodic sync, for a fleet that must take a role change before it next
  reconnects.
- Bootstrap over BLE or a captive portal, for a device with no Wi-Fi yet.
  ESPHome's captive portal already sets the Wi-Fi, and then the page is
  reachable.
- Dropping the password from NVS after enrollment, as an option, for a device
  that is always online and whose operator prefers re-provisioning.

## Open questions

1. Does `GET /api/me/thing` belong in this repo's hooks beside `/api/me/keys`,
   or as a field on an existing response? A new route is the smaller change,
   and the leaf-config route already sets the pattern.
2. Should the page let an operator choose the server when the platform
   advertises several WebSocket URLs, or take them all as the client's
   failover list? Taking all of them matches what the console does.
