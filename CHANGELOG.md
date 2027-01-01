# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html) from 1.0.0. Before
that, a minor version could break something.

History before `0.1.0` is not reconstructed here. Roughly three hundred commits
of pre-release development preceded it; `git log` is the record for that period,
and this file starts where the versioned releases do.

## [Unreleased]

**There is nothing to do.**

### Changed

- **From 1.0, what your scripts, devices and
  applications depend on stays stable.** [Stability](https://github.com/stone-age-io/platform-docs/blob/main/docs/stability.md) lists
  the surfaces. A minor or patch release only adds to them, and only a major
  release removes or changes one. A security fix is the one exception.

### Fixed

- **A stream or KV bucket page survives a refresh.** Refreshing it, or opening a
  link to it, showed "Not connected to NATS" and went back to the list, because
  the page did not wait for the connection. Editing a stream did the same.
- **The NATS user and Nebula host forms have no large gaps.** v0.39.0 removed the
  email and password fields, and that left one column almost empty.

## [0.39.0] - 2026-12-31

**There is nothing to do. Upgrade if you run v0.38.0 or v0.38.1** and add
devices from the console: see Fixed.

### Changed

- **A NATS user and a Nebula host no longer need an email or a password.**
  Nothing signs in as either one: a device signs in as its Thing. The console no
  longer asks for them, the API makes them optional, and the platform sets a
  random password that nobody sees. `POST /api/org/things` no longer invents
  `@….nats.local` and `@….nebula.local` addresses. Existing emails stay, and a
  script that sends either field still works. Things keep both, because they do
  sign in.

### Fixed

- **The console can attach identities to a Thing and add Nebula hosts again.**
  v0.38.0 removed the Active switch from Nebula networks, but two forms still
  asked for it. An owner or admin saw "Failed to load form options" on the Thing
  form, with no NATS or Nebula identity to choose, and "Failed to load networks"
  on the Nebula host form. The API and the CLI were not affected.

## [0.38.1] - 2026-12-30

**There is nothing to do.** If this version does not start, its message names the
encryption key to correct.

### Fixed

- **A wrong or missing encryption key stops the platform at startup.** After a
  restore without the original `STONE_AGE_*_ENCRYPTION_KEY` values, it started and
  `/api/ready` answered 200, but nothing could be signed: devices could not
  connect, and a new NATS user or a renewed Nebula host was saved with no
  credential and no error. The message names the variable to set. An installation
  whose key was changed at some point still starts, as long as the key opens some
  of its private keys.

## [0.38.0] - 2026-12-30

**There is nothing to do, unless your config says `audit.log_console`.**

### Removed

- **The Active switch on a Nebula network.** It said "Enable or disable this
  network overlay" and did nothing: the hosts of an inactive network kept
  working. To take a host off the mesh, deactivate the host. The upgrade drops
  `nebula_networks.active`.
- **`audit.log_console`.** Use `audit.log_to_console`. The old name is now
  ignored.

## [0.37.0] - 2026-12-30

Deactivating a Nebula host now always reaches the other hosts, or is refused, and
the audit log records addresses. **If you run behind a reverse proxy, set its
header once after the upgrade: see Fixed.** There is nothing else to do.

### Security

- **A deactivated Nebula host could stay on the mesh with no error.** A host
  config lists every revoked certificate under its CA. Once it passed 50,000
  characters (about 650 certificates) it could not be saved, so the other hosts
  never learned of a new revocation. There is now room for 1,000, and at that
  point a deactivation is refused, with the reason in the server log. Rotating
  the CA clears the list. If the list cannot be read, hosts keep the config they
  have, instead of getting one with no revocations in it.

### Fixed

- **The audit log records the address of a request.** It was always `unknown`.
  **Behind a reverse proxy, set the proxy's header** in the PocketBase dashboard
  under Settings → Application → User IP proxy headers (`X-Forwarded-For` for
  Caddy or nginx). Until then, records have the proxy's address. Set it only if
  clients cannot reach the platform except through the proxy.

### Changed

- pb-nebula v0.10.0, pb-audit v0.4.0.

## [0.36.0] - 2026-12-30

An edit to a large NATS role could look saved and never take effect. Search your
server log for `Must be no more than 5000 character(s)`: if it is there, save
that role again after the upgrade. There is nothing else to do.

### Fixed

- **An edit to a large NATS role could be shown as saved and never take effect.**
  When a role's users' credentials outgrew a 5,000-character column, the role
  saved and its users kept their old permissions. **A grant removed in the same
  edit went on working.** A new user on such a role got no credentials. A role is
  now refused, with a message, when its credentials would pass 4,096 bytes (about
  75 subjects of 30 characters). A role that is already larger can be made
  smaller, but not larger.

  To see if you had this, search the server log for `Must be no more than 5000
  character(s)`. If it is there, save that role again after the upgrade.

### Changed

- pb-nats v0.9.0. `nats_users.jwt` and `creds_file` hold larger credentials, so a
  user's own permissions fit on top of a role's.

## [0.35.0] - 2026-12-30

The console's stream and bucket forms take sizes and ages with a unit, and can
compress a stream. If a gateway uses the demo seed's `gateway` role, update the
role: see Fixed. There is nothing else to do on upgrade.

### Added

- **The stream form can compress a stream**, and does by default for a new one
  on file storage. It saves disk on the server. An organization's storage limit
  still counts the uncompressed size. An existing stream stays as it is until
  you tick the box.
- **Sizes and ages take a number and a unit** in the stream and bucket forms, in
  place of a byte count and a typed duration.

### Fixed

- **A Max Age or TTL of `1mo` meant one minute, and `1w` meant no limit.** The
  forms no longer take typed durations. A dashboard's time window now takes
  weeks, and refuses a unit it does not know.
- The bucket list showed a TTL a million times too short.
- **The demo seed's `gateway` role blocked KV sync and edge streams.** With it,
  the Agent's `sync:` buckets (`twin` and `twin_desired` included) did not cross
  the leaf, and a hub stream could not source from a stream on the leaf. It now
  also carries `$JS.*.API.>`, `$JSC.R.>`, `$JS.S.>` and `$JS.FC.>` on publish,
  and `$JSC.R.>`, `$JS.M.>` and `$JS.FC.>` on subscribe. Re-running `demo-seed`
  updates an existing install's role. A connected gateway picks it up only after
  its agent re-fetches the leaf config and reconnects. Roles you wrote yourself
  are not touched.

### Changed

- **Built on kit v0.5.0** (from v0.3.0). The generator for Thing and Location
  codes moved there, so the applications can use it for people (ADR 0013 in
  platform-docs). Codes look the same, and there is nothing to do on upgrade.

## [0.34.0] - 2026-12-28

You can leave the platform and stay on Synadia Cloud: one command hands your
NATS users over. There is nothing to do on upgrade.

### Added

- **`stone-age nats handover`: leave the platform and keep Synadia Cloud.** It
  imports every active NATS user into its account at Synadia, with its secret
  key, and the credentials your devices have keep working. It asks before it
  sends the keys. A device that holds its own key cannot be handed over. Read
  "Leaving the platform" in the hosted NATS guide first.

### Changed

- pb-nats v0.8.0.

## [0.33.0] - 2026-12-28

An organization on Synadia Cloud can rotate its signing key, and long error
messages in the console can be read. There is nothing to do on upgrade.

### Added

- **Rotate an organization's signing key with Synadia Cloud.** "Rotate All" on
  the NATS account page now works there too. Use it when a signing key may have
  leaked: every credential in the organization stops working, and active users
  get new ones. Adding or removing a single key still needs your own servers.

### Changed

- **A refused signing key change says why**, for example with Synadia's own
  message, instead of "key operation failed".
- pb-nats v0.7.0 and pb-nebula v0.9.0. pb-nebula now locks its own default API
  rules; the platform has always set stricter ones, so access does not change.

### Fixed

- **Long messages in the console wrap.** A message wider than the window ran off
  its left edge, so the start of a long error could not be read.

## [0.32.0] - 2026-12-27

Synadia Cloud can run the NATS servers instead of you. **Nothing changes on an
existing install**: migration `4_synadia_ids` only adds three empty fields.

### Added

- **Synadia Cloud as the NATS backend.** Set `nats.synadia.system_id` and
  `nats.synadia.api_token` before the first `init`, and each organization gets an
  account there. An install cannot switch later. `docs/hosted-nats.md` says how
  to set it up and what differs.

### Changed

- **An empty `nats.server_url` or `nats.jetstream_domain` now means the default**
  (`nats://localhost:4222` and `hub`), and the shipped `config.yaml` leaves them
  empty. Values you set are kept.
- **When an organization's NATS account or Nebula CA cannot be created, the error
  says why**, and that the organization was saved and can be saved again to retry.
  It said "Failed to create record".

### Fixed

- **Live State offers "Initialize Bucket" again** on an organization with no
  twin bucket. A missing bucket was shown as an empty one. The button now makes
  both `twin` and `twin_desired`.
- **Saving a desired value creates `twin_desired` when it is missing.** The
  console could say "saved" while nothing was stored.
- **Running `init` or `bootstrap` again provisions the operator organization**
  when an earlier run saved it without its NATS account or Nebula CA.
- **A new owner's generated password is shown even when creating the
  organization fails.** The user already existed, and the password was lost.
- **An empty `STONE_AGE_BOOTSTRAP_OPERATOR_ORG` skips the operator organization**
  in a container. It created one called "Operator".
- **The demo seed creates `TP-001`.** The demo rules and the cold-chain
  dashboard use that probe, but the generated probes started at `TP-002`. A
  database that is already seeded does not gain it: seed a new one.

## [0.31.0] - 2026-12-24

Map widgets show live state and trails, kiosk mode works on a screen with no
keyboard, and a list is where you left it when you go back. **A type or
operation that is in use can no longer be deleted**, so a script that did so now
gets an error. Migration `3_type_code_set_once` changes API rules, not data.

### Added

- **A Location page can list the Things in its sub-locations.** Turn on
  **Include sub-locations** above the list.
- **Search finds what is inside a location.** The Things and Locations lists
  now match the location path, so a building's code finds its rooms and the
  Things in them.
- **Map widget markers show their state.** Markers from a KV bucket can take a
  colour and a label from a value in the entry, and turn grey when the entry has
  not been written for a set time. It is off until you turn on **Colour markers
  by state**. A marker you place by hand can have a colour too.
- **Map widget trails.** Turn on **Show trails** to draw the path behind each
  marker from a KV bucket, up to 64 points. The path comes from the history the
  bucket keeps, and the line breaks where a device went quiet.
- **Kiosk mode without a keyboard.** It has a button in the toolbar and an exit
  button on screen, and the `dashboard` role can use it. It keeps the variable
  bar if that was open, and it locks the dashboard.
- **Lists keep their search, sort and page in the URL.** Back, a refresh and a
  shared link return to the same rows.
- **Dashboard buttons are 44px on a touch screen.** With a mouse nothing changes.
- **An OwnTracks demo.** `demo/owntracks` has simulated drivers and the rule
  that puts any OwnTracks phone on a map, with a dashboard to import.

### Changed

- **A Thing Type or Location Type in use cannot be deleted.** The delete
  blanked the type of every record that had it, and a blank type can be set
  again, so it was a way around the type freeze.
- **An operation in use keeps its subject suffix.** The suffix is half of a
  subject, like the type's prefix, which was already fixed while a Thing used
  it. An operation that a Thing Type links cannot be deleted either: remove it
  from the type first.
- **The console requires a code on a Thing Type.** The default subject starts
  with it. The API still accepts a blank one.
- **Saving a Thing or Location opens its page**, not the first page of the
  list. Back returns to the list as you left it.

### Fixed

- **A type saved without a code can be given one.** The freeze applied while
  the code was still blank, so the save failed with "not found" and the
  type's default subjects never resolved.
- **A Thing that moves loses its old floor plan position.** It kept the
  coordinates from the old plan and was drawn there on the new one.
- **The demo's `COLDCHAIN` stream is 256 MiB, not 1 GiB.** NATS takes a
  stream's whole `max_bytes` from the organization's JetStream limit when it is
  created. At v0.30.0's 1 GiB default the stream took all of it, and every
  later stream or KV bucket in Northwind was refused.
- **Copy buttons work over plain HTTP.** The one-time password dialogs for a new
  Thing and a new organization did nothing there, and said "copied" even when
  the browser refused.
- **Dashboard dialogs no longer close by accident.** Selecting text and releasing
  the mouse outside the dialog closed it and lost the edits.
- **Changing two dashboard variables quickly keeps both.** Only the second was
  kept. Typing a letter to pick a variable no longer triggers a shortcut.
- **A slow reply to an earlier search no longer replaces the current results.** A
  list that fails to reload now says so instead of keeping the old rows.
- **A new page opens at the top**, not as far down as the last one was scrolled.
- **Password managers recognise the login and invitation fields.**
- **Dashboard tables show 0 and false.** When the whole value was `0` or
  `false`, as twin values often are, KV Table and Stream Table showed `-` and a
  KV Value widget with the path `$` said the path was not found.

### Security

- **`postcss-selector-parser` 7.1.8** (from 7.1.6) closes a CPU exhaustion
  advisory. Only the console's build uses it, and the built console is
  identical byte for byte, so a running deployment needs nothing. It stays
  pinned exactly, because 7.2.0 breaks selectors under Tailwind 3.

## [0.30.0] - 2026-12-23

PocketBase v0.43.3, which fixes a security issue in how files are handled:
upgrade every deployment. A new organization now gets 1 GiB of JetStream
disk instead of 5 GiB. Existing organizations keep their limit, and there is
nothing to change in a deployment's config.

### Security

- **PocketBase v0.43.3** (from v0.41.1). v0.43.2 fixes a security issue in how
  it handles files, and this platform stores photos, floor plans, avatars and
  logos.

### Added

- **`init` warns when an encryption key is not set.** Setting one later does
  not encrypt what `init` already stored, and until now only `/api/ready` said
  the keys were missing. It warns and carries on.

### Changed

- **A new organization gets 1 GiB of JetStream disk, not 5 GiB.** A standalone
  nats-server reserves the whole limit for each account, so at 5 GiB a disk
  with 22 GB free had room for three organizations. Existing organizations
  keep the limit they have. A deployment that sets
  `nats.default_limits.max_jetstream_disk_storage` is not affected; to keep
  5 GiB for new organizations, set it to `5368709120`.

## [0.29.0] - 2026-12-20

A new readiness check warns when the organizations' NATS accounts reserve
more JetStream than the NATS server has, which until now only the server's
log said. It warns, so `/api/ready` stays 200. Nothing to change in a
deployment's config.

### Added

- **Readiness check `nats_jetstream_reservations`.** A standalone nats-server
  reserves each account's whole JetStream limit out of its own maximum (75% of
  free disk when `nats.conf` sets none), and refuses JetStream to an account
  that does not fit. Only the server log said so; the organization's clients
  got "no responders" for every KV and stream request. The check adds up the
  limits in every active account's JWT and asks the server for its maximum
  over `$SYS`. It warns when they do not fit, before the server loads the
  account that does not fit. With the 5 GiB default per organization, that
  is the fourth organization on a disk with 22 GB free. Skipped on a cluster,
  which reserves nothing up front.
- **`demo/env/`: the whole demo on one Linux box.** `up.sh` fetches every
  component at the release `versions.lock` pins, checks its sum, and sets up
  the platform and all four organizations, the MSP helpdesk included.
  `run.sh` starts the 15 processes, and `run.sh --check` checks them
  working together, down to a Northwind ticket filed in MSP's helpdesk. It
  is a development tool, not a deployment: `demo/env/README.md`.

## [0.28.0] - 2026-12-19

Codes can no longer be channel names, and the demo seed follows ADR 0011 in
platform-docs: its kiosk controller's type is `kiosk-server`, and its
`application` role can't file a helpdesk ticket as another organization.
Re-run `demo-seed` to update the seeded roles. Nothing to change in a
deployment's config.

### Changed

- **Built on kit v0.3.0** (from v0.2.0). Nothing changes in behaviour or
  config.
- **`cmd`, `evt`, `heartbeat` and `telemetry` can't be codes** (ADR 0011
  rule 4 in platform-docs). Creating an organization, Thing or Location with
  one, in any case, is refused with a message saying why; an organization
  whose name derives to one needs an explicit code, and `bootstrap` falls back
  as it does for an unusable name. A managed application tells its relative
  and imported subjects apart by where the channel sits, so a code equal to a
  channel reads both ways. Generated codes never are one.
- **Migration `2_reserved_codes` warns about codes already stored**, and
  changes nothing: a code is frozen and an organization's can never change.
  Recreate such a Thing or Location with another code.
- **The demo's kiosk controller type is `kiosk-server`** (ADR 0011 rule 2),
  matching the kiosk contract; `application` grants `kiosk-server.>`. A
  Thing's type can't change, so a re-seed leaves an existing database's
  `KIOSK-CTRL-01` on the old type: seed a new demo database to see it.
- **The demo's `application` role files tickets only as its own
  organization** (ADR 0011 rule 3). It publishes `helpdesk.cmd.tickets.>`
  instead of `helpdesk.>`, and denies `helpdesk.*.cmd.>`, which `*.*.cmd.>`
  would otherwise match. In the operator organization that shape is trusted
  because only the managed-org import delivers it, so any application could
  file a ticket as any managed organization. Re-running the seed updates
  existing roles.

### Fixed

- **The demo's `device` and `gateway` roles run the edge agent.** Both now
  allow `agents.>`, the agent's subtree under its default `subject_prefix`,
  and `device` allows `$JS.API.INFO` for the agent's `jetstream` check. An
  agent on either role was refused its heartbeat, telemetry and commands.
  Re-running the seed updates existing roles.
- **The history demo asks `history.HIST-01.cmd.…`**, the history service's
  subjects from services v0.7.0, which put its Thing code in them. The
  Grafana notes name `history.*.cmd.events.>`.

## [0.27.0] - 2026-12-18

A minor, for ADR 0010 in platform-docs. **`GET /api/me/inventory`** gives
the history service its organization's inventory, and `things.reads_inventory`
grants it per Thing. The demo's subjects follow ADR 0008, and its history moves
to the history service and Grafana, so seed a new demo database. One security
fix: a member could create a Thing already linked to a NATS user or Nebula
host. Migration `1_things_reads_inventory` adds the field and the new create
rule.

### Added

- **`GET /api/me/inventory`, the organization's inventory for the history
  service** (ADR 0010 in platform-docs). A Thing calls it and gets every Thing
  and Location in its organization as codes, names, type codes and paths, in
  one answer with no paging. It never returns a record id, `metadata`, or
  anything from a NATS or Nebula identity. The history service serves it to
  VictoriaMetrics, so a dashboard can group readings by location.
- **`things.reads_inventory`, the grant for that route.** Off for every Thing,
  including the ones that exist now. Only an owner or admin can set or clear
  it. The Thing edit form shows it to them. A Thing without it is refused
  (403). A suspended organization can still call the route, as it can still
  use the console. Migration `1_things_reads_inventory` adds the field.
- **History in the demo** (`demo/history`, ADR 0010 step 4). One stream, one
  VictoriaMetrics, one VictoriaLogs and one history service for Northwind,
  with the steps to run them and the queries to try, including readings
  grouped by location.
- **Grafana for the demo's history** (`demo/history/grafana`, ADR 0010 step 6).
  Grafana loads two data sources and two dashboards at start: Northwind's
  readings by location, and its events filtered by location. The console draws
  no history. Grafana reads both stores directly, so the README says how to
  keep events to the people who may read them.

### Changed

- **The demo's subjects start with the kind, then the code, then the
  channel** (ADR 0008): `temp-probe.TP-001.telemetry.temperature`,
  `door-sensor.DS-001.evt.door`, `reefer-unit.REEFER-1180.cmd.setpoint`. Every
  seeded Thing Type that no application owns has the prefix
  `{thing_type_code}.{thing}`, and every operation's suffix starts with
  `telemetry`, `evt`, `cmd` or `heartbeat`. No subject carries a location.
  Access control and the kiosk keep their own prefixes. The rules in
  `demo/rules` and the cold-chain dashboard follow, and every stored publish
  carries a `Nats-Msg-Id` and a UTC `ts`. The three echoes (`setpoint.echo`,
  `mode.echo`, `curtail.echo`) are now events: `evt.setpoint`, `evt.mode`,
  `evt.curtail`.
- **The seeded NATS roles name kinds instead of subject roots**
  (`temp-probe.>` instead of `telemetry.>`). `device` and `gateway` lose
  `status.>`, `config.>` and `cmd.>`, which nothing published on, and
  `application` sends commands on `*.*.cmd.>` instead of `cmd.>`. Seed a new
  database: a re-seed of an existing one moves its roles to the new lists but
  keeps its Thing Types and operations, so its old subjects lose their
  permissions. The platform refuses to change a prefix while Things use the
  type.

### Removed

- **The demo's Telegraf config and inventory feed** (`demo/telegraf`,
  `demo/inventory`), and the three `inventory-feed@…` logins the seed made for
  the feed. The history service replaces both.

### Security

- **A member could create a Thing already linked to a NATS user or Nebula
  host.** Attaching an identity is owner/admin only, and editing a Thing
  enforced that. Creating one through the record API did not: the create rule
  used `@request.body.nats_user:changed = false`, and a create rule sees the
  record as submitted, so the term compared the body with itself and refused
  nothing. The member could not sign in as that Thing, since a member's create
  gets a random password and a Thing has no password reset. But an owner who
  later deactivated or deleted the Thing acted on an identity a member had
  chosen. The create rule now tests the new values (`nats_user = ""`,
  `nebula_host = ""`), and `test-authz.sh` checks both. `POST /api/org/things`
  was never affected. Migration `1_things_reads_inventory` carries the new rule.

## [0.26.0] - 2026-12-18

A minor. **An Image widget draws camera pictures sent over NATS**, so a
camera dashboard works on a phone and in the installed PWA. Other widgets now
show a binary message as its size instead of as garbled text. No schema change
and no API change.

### Added

- **An Image widget, for camera pictures over NATS.** It draws the newest
  message on one subject as a picture, and marks it stale after 30 seconds
  without a new one (configurable). The payload is the JPEG, PNG or WebP
  itself, not JSON. The browser never contacts the camera or its recorder, so
  it works on a phone and in the installed PWA. `demo/cameras` has rule-router
  rules that fetch the pictures from a DVR, from a file or from the KV rule
  store, and a dashboard to import. These are stills, not video.

### Changed

- **Other widgets show a binary message as `[binary, 40 KB]`** instead of
  decoding it as text.

## [0.25.0] - 2026-12-16

A minor. **The embedded nats-server is 2.15.4 and the binary is built with
Go 1.27.5**, which fixes four standard-library vulnerabilities. One change can
break a tenant: a subscribe permission with a `*` token no longer admits a
subscription ending in `>`, so check any NATS role written by hand. No schema
change and no API change.

### Changed

- **The branding overlay is part of the 1.0 contract.** No code changes. The
  stable parts are the `branding.dir` key; `GET /branding/{path}`, served
  without login; the file names `branding.json` and `theme.css`, and their
  fallbacks (`{}` and an empty stylesheet) when missing; the `appName` and
  `logo` fields of `branding.json`; and, in `theme.css`, the twenty DaisyUI v4
  color variables as OKLCH triplets under `[data-theme="light"]` and
  `[data-theme="dark"]`, plus the `.brand-logo-img` hook. A release that
  changes the console's CSS framework keeps those variable names working.
  Shape variables and anything else in `theme.css` are not covered
  (platform-docs, Stability, "Branding").
- **NATS libraries updated.** The embedded nats-server moves to 2.15.4,
  nats.go to 1.56.0, nkeys to 0.5.1 and jwt to 2.9.1, and pb-nats to v0.5.4.
  The console moves to nats.js 3.5.0. Every key and credential stays
  Ed25519: 2.15.4 accepts post-quantum (ML-DSA) keys, but nothing here makes
  one, and browsers cannot sign with one yet. TLS and `wss://` connections already prefer a
  hybrid post-quantum key exchange (X25519MLKEM768). Service discovery now
  stops at 3 seconds in total, because nats.js 3.5 makes the request's
  `maxWait` a hard limit.
- **A subscribe permission with a `*` token no longer admits a subscription
  ending in `>`** (nats-server 2.15.4). `telemetry.*` used to let a client
  subscribe to `telemetry.>`, which it never should have. No role the
  platform creates relies on this. A tenant's own NATS role that does is
  refused at subscribe time from this release: write the `>` it means.
- **Built with Go 1.27.5,** which fixes standard-library vulnerabilities in
  `net/http`, its HTTP/2 code and `mime/multipart` (GO-2026-7039, -7049,
  -7051, -7052). The console's HTTP server and the embedded NATS server both
  reach the affected code.
- **The console opens without a blank screen after the loader.** The loader now
  stays up until the first page is ready, then fades out over it. The dashboard
  also starts with one less forced layout.
- **The service worker no longer has a `fetch` listener.** It was empty, and a
  browser may start the worker before each page load to call it. Chrome still
  installs the console from its menu, but may stop offering its own install
  prompt.

### Fixed

- **An operator's `theme.css` colors take effect.** The file loaded before the
  console's own stylesheet, which set the same variables again and won. If your
  `branding.dir` already holds a `theme.css` with colors in it, the console
  changes to them with this release.
- **A suspended organization reactivated within a second of its suspension
  comes back on NATS** (pb-nats v0.5.2). From nats-server 2.15.4 on, the
  server keeps a delete as a tombstone and refuses any account JWT issued in
  the same second or earlier, so such an organization stayed off NATS until
  someone edited it. pb-nats now issues a fresh JWT when the server refuses
  one this way. The embedded server is now 2.15.4, which keeps the
  tombstones.
- **Shutdown waits for the NATS account queue** (pb-nats v0.5.2). A queue
  run still in progress when the database closed could panic the process
  on exit.

## [0.24.0] - 2026-11-30

A minor, server only, and the last before 1.0. **The 52 migrations are
squashed into one baseline.** A new database gets the same schema as before,
and an existing one at v0.21.0 or later gains one `_migrations` row and
nothing else. No schema change and no API change.

### Upgrading

- **Upgrade from v0.21.0 or later.** From an older version, upgrade to
  v0.23.x first and start it once, then upgrade to this release. An older
  database is refused at startup with an error that says so.
- **Nothing else changes in the database.** The upgrade adds one row to
  `_migrations`. Do not run `migrate history-sync`; the old rows do no harm.

### Changed

- **The 52 migrations are squashed into one baseline,
  `migrations/0_baseline.go`** (`plans/migration-squash.md`). A new database
  imports `schema.json`, which gives the same schema the 52 gave (checked
  collection by collection). A database that ran v0.21.0 or later is left as
  it is, and an older one is refused. The tests that rebuilt an old shape to
  check one migration are deleted; the checks on the final schema are in
  `migrations/schema_test.go`. New migrations sort after `0_baseline.go`.
- **The `schema_version` readiness check knows the old rows.** The
  `initial_schema.go` and `schema_update_*.go` rows stay in `_migrations`, and
  the check does not report them as migrations from a newer build.

## [0.23.0] - 2026-11-30

A minor, server and console. **Request widgets can collect every reply**
(scatter-gather): the Button, the Publisher and a map or floor plan marker
action have a new Replies setting. The server moves to pb-audit v0.3.1 and
pb-nats v0.5.1, which fix a retention loop and log an unreadable signing key.
No schema change and no API change.

### Upgrading

- **Nothing to migrate.** No `migrate up` is needed, and no agent, stone or
  pb-nebula version moves.
- **Existing request widgets keep their behaviour.** A widget saved before
  this release has no Replies setting, which reads as First reply.

### Added

- **Request widgets can collect every reply (scatter-gather).** The Button,
  the Publisher and a map or floor plan marker action have a new **Replies**
  setting for requests. **First reply** works as before. **All replies**
  collects each reply that arrives before the timeout and lists them with
  their latency. An optional **Stop after** count ends the wait early. No
  reply in this mode reads "No replies in Nms", not an error. The setting is
  stored in the dashboard, so there is no schema change.

### Fixed

- **Audit retention can no longer loop forever** (pb-audit v0.3.1). If every
  delete in a batch failed, the same rows came back on each pass and the
  cleanup job never ended. It now stops and tries again on its next run, and a
  failed delete is always logged.
- **A signing key that cannot be read is logged** (pb-nats v0.5.1). A wrong
  or missing encryption key left the operator and account signing keys empty
  with nothing in the logs that pointed at the key. JWT generation still fails
  in that state, but the log now names the field and the record.

## [0.22.0] - 2026-11-22

A minor, server and console. **`SIGHUP` reloads `nats.conf`** under
`serve --nats`, so an edited config applies to the embedded NATS server without
a restart. The demo's kiosk and access-control Thing types follow the ADR 0008
subjects, and the console keeps local dashboards per user and per organization.
No schema change and no API change.

### Upgrading

- **Nothing to migrate.** No `migrate up` is needed, and no agent, stone,
  pb-nats or pb-nebula version moves.
- **A demo database keeps its old kiosk and access-control Thing types.** The
  seed only creates what is missing; seed a fresh one for the new subjects.
- **Local dashboards move to the first user and organization** to open the
  Visualizer in each browser, once (see Fixed).
- **systemd**: `ExecReload=/bin/kill -HUP $MAINPID` now reloads the embedded
  server's config under `serve --nats`.

### Added

- **`SIGHUP` reloads `nats.conf` under `serve --nats`** (ADR 0001 step 3).
  An edited config now applies to the embedded server without a restart, and
  connections stay up: `kill -HUP`, `docker kill --signal=HUP stone-age`, or
  systemd's `ExecReload`. It is nats-server's own reload, so it is all or
  nothing: a change nats-server cannot make live, such as the client port, is
  refused, logged, and the server keeps the config it had. Accounts and users
  never needed it; their JWTs still arrive over `$SYS`. Windows has no
  `SIGHUP`, so there a change still needs a restart.

### Changed

- **The demo's kiosk operations follow the kiosk's new subjects** (ADR 0008):
  `evt.…` for its events and `cmd.>` for its commands, where they were
  `event.…` and `command.>`. The kiosk moved to
  [stone-age-io/kiosk](https://github.com/stone-age-io/kiosk). As with the
  access Thing types, an existing demo database keeps the old operations.
- **The demo's access-control Thing types follow access-control's new
  subjects** (ADR 0008 in platform-docs). Their prefix is `acc.{location}`, and
  each operation carries the channel, the portal type and `{thing}`, such as
  `evt.door.{thing}.tap`. Door and gate now have operations of their own, since
  the portal type is a literal token. The seed only creates what is missing, so
  an existing demo database keeps the old Thing types: seed a fresh one to get
  the new shape.

### Fixed

- **Local dashboards were shared by everyone who used one browser, in every
  organization.** They were saved under one fixed `localStorage` key, so the
  next person to sign in, or the same person in another organization, opened
  the previous one's dashboards, whose widgets named subjects and buckets in
  another org's account. They are now kept per user and per organization, with
  their settings (startup dashboard, KV bucket). Switching organization opens
  that organization's pinned startup dashboard. On upgrade, the first user and
  organization to open the Visualizer in a browser take over the dashboards it
  already held, once; on a single-user browser or a wall screen that is the
  person who made them.
- **The console signed you out whenever it could not reach the server at
  startup.** Any failed session check counted as an invalid session, so a
  server restart or a network blip signed out every open tab, including an
  unattended dashboard screen that nobody was there to sign back in. Only a
  4xx answer now signs you out. On a network error or a 5xx the console keeps
  the session and retries (1s, then up to every 30s), and the loading screen
  says it cannot reach the server.
- **The README gave the from-source `demo-seed` command right after the
  container instructions**, where it does not work. It now gives
  `docker exec stone-age stone-age demo-seed --confirm --dir /data/pb_data`
  for the container. `demo-seed --help` no longer lists message schemas,
  which it has not seeded since they were removed.

### Tests

- **`e2e/credskeeper_test.go`** runs the kit's `credskeeper` (kit v0.2.0, ADR
  0009 in platform-docs) against the built binary and the real NATS server in
  both key modes, and shows a copied session outliving a Revoke until the
  Thing is deactivated.
- **`e2e/reload_test.go`**: `SIGHUP` applies an edited `max_payload`, and an
  open connection and an account pushed over `$SYS` survive it. The
  `internal/natsd` tests cover a refused port change and a file that does not
  parse.
- **`internal/health/conform_test.go`** checks every `GET /api/ready` state
  with the kit's `healthtest.Conform`. The kit is a test-only import.

## [0.21.0] - 2026-11-20

A minor, server, console and schema. **Device-held keys:** a Thing can keep its
own NATS and Nebula private keys, and the platform holds only the public
halves, so a stolen database or backup holds no working credential for it.
It is chosen per Thing when the Thing is provisioned ("Key held by device"),
and nothing changes for an existing Thing. A device that holds its own key
needs agent v0.11.0. Run `migrate up` on upgrade.

### Upgrading

- **Run `migrate up`.** `schema_update_device_keys` adds `device_key` to
  `nats_users` and `nebula_hosts`, `public_key` to `nebula_hosts`, and a unique
  index on non-empty `nats_users.public_key`. Existing rows read
  `device_key = false`, which is how they already behave. pb-nats v0.5.0 and
  pb-nebula v0.8.0 add the same fields when they start.
- **The unique index cannot be built if two NATS identities share a public
  key.** The platform never generates one twice, so this means a hand edit;
  pb-nats then refuses to start and names the collection.
- **Agent v0.11.0 on any device that holds its own key.** An older agent finds
  no `creds_file` and stops. Things whose keys the platform holds work with any
  agent version.
- **stone v0.11.0** for the CLI flags (`thing provision --nats-device-key`,
  `--nebula-device-key`, `--public-key`).

### Added

- **Device-held keys for Things** (`plans/device-held-keys.md`). The device
  makes its own key pairs and enrolls the public halves through
  `POST /api/me/keys`: Thing auth, no record id, 200 for the key already
  enrolled, 409 for a different one. pb-nats signs a JWT for the NATS key and
  stores no seed or `creds_file`; pb-nebula signs a certificate for the X25519
  key and stores no private key, and the config's `pki.key` is the path
  `/etc/nebula/host.key`. An owner or admin can paste a key for a device with
  no agent. The libraries enforce every rule (the flag is frozen at create, a
  key changes only from empty, an invalid or revoked key is refused), so there
  is no API rule change.
- **The console**: a "Key held by device" checkbox in each auto section of the
  Thing form, and on the NATS user and Nebula host pages a badge, a "Waiting
  for the device" notice and a field to paste a key. On a device-held NATS
  identity, Revoke says the device must enroll a new key, and to reset the
  Thing's password too if the device itself is compromised.
- **`POST /api/org/things`** takes `device_key` and an optional `public_key` in
  the `nats` and `nebula` auto sections.

### Changed

- **`GET /api/me/leaf-config` also returns `jwt`**, eleven fields. For a
  device-held key `creds` is empty and the agent builds it; before the device
  has enrolled, the route answers 409 naming `POST /api/me/keys`.
- **`public_key` on a platform-held NATS identity changes only through
  Revoke** (pb-nats v0.5.0). An owner or admin could overwrite it, and Revoke
  then revoked the overwritten key rather than the one in the device's hands.
- **`revoke` on a device-held NATS identity** revokes the key and empties it;
  the device enrolls a new one. There is no Nebula key reset: deactivate the
  host and attach a new one.

### Fixed

- **Copy buttons in the console said "copied" when the copy failed** (for
  example over plain HTTP, where the browser has no clipboard). Five pasted
  copies are now one helper.
- **A NATS limit of -1 (unlimited) displayed as "NaN undefined".** It now reads
  "Unlimited". The role and user forms share one parser for subject lists, so
  both save the same permissions for the same text.

### Tests

- **The e2e suite runs a Thing's NATS connect and a host's Nebula config a
  second time with a device-held key**, enrolled through `POST /api/me/keys`
  as the Thing, with the `.creds` and the key file built as the agent builds
  them. The harness now runs on Windows.
- **`scripts/test-authz.sh` section 29** (344 checks): a Thing enrolls its own
  key and cannot replace it, `dashboard` cannot call the route, an owner cannot
  change `device_key` and can paste a key a member cannot.
- **`hooks/key_routes_test.go`** drives the route through the real router
  against both libraries.

## [0.20.2] - 2026-11-18

A security patch: no schema or migration change, and nothing to run on
upgrade. Releases are now built with Go 1.27.4, which fixes 14 standard-library
vulnerabilities the platform's code reaches, so upgrade every deployment. Nebula
1.12 and pb-nebula v0.7.0 come with it. The configs the platform issues are
unchanged, but a 1.12 host refuses some firewall rules 1.11 accepted, so check
any host rules entered by hand.

### Security

- **Built with Go 1.27.4.** `go.mod` said `go 1.27.0`, and CI and the release
  build install exactly that version, so every release so far shipped Go
  1.27.0's standard library. govulncheck finds 14 known vulnerabilities in it
  that the platform's code reaches: HTTP/1 and HTTP/2 server crashes, memory
  exhaustion and connection desynchronization in `net/http`, a MIME header
  memory limit bypass, malformed ECH handling in `crypto/tls`, compromised
  intermediates `crypto/x509` should distrust, and two context-tracking bugs in
  `html/template`. Go 1.27.4 fixes all 14. Upgrade every deployment.

### Changed

- **pb-nebula v0.7.0 and Nebula 1.12.0** (from v0.6.0 and 1.11.0). The agent
  uses the same Nebula version. pb-nebula v0.7.0 changes nothing but the Nebula
  version it builds against. Nebula 1.12 needs Go 1.27.3 or later. It is stricter about what it
  loads, and that reaches hosts through the configs the platform issues:
  - **A firewall rule's `group` must be a string.** A number like `1.10`, or a
    `null` group with no `host`, other group or `cidr` beside it, makes a 1.12
    host refuse the config. 1.11 accepted both and quietly turned `1.10` into
    the group `1.1`. The configs the platform generates by default load; check
    any host rules entered by hand.
  - **IPv6 traffic in protocols Nebula does not parse** (SCTP, GRE, IP-in-IP)
    now needs a `proto: any` rule. It may have been passing only through an
    IPv6 firewall bypass that Nebula 1.11.1 fixed.

## [0.20.1] - 2026-11-18

A patch, console and demo seed: no schema or migration change, and nothing to
run on upgrade. The console now connects to NATS on login by default, and its
list views switch to cards below 1280px. The demo seed's `gateway` role now lets
the hub reach a gateway's own leaf JetStream; re-run `demo-seed` to update an
existing demo install. Roles you wrote yourself are not touched.

### Changed

- **The console connects to NATS on login by default.** Auto-connect used to
  be off until someone ticked it in Settings, so a first login showed an empty
  dashboard under a "Disconnected" banner, the Thing page's Live State said to
  go to Settings, and every reload dropped the connection. A device that has
  turned it off keeps it off.
- **The demo seed's `gateway` role lets the hub reach the leaf's JetStream.**
  Its subscribe list now carries `$JS.*.API.>`. The gateway credential is the
  leaf's uplink, and the hub forwards to a leaf only what the uplink may
  subscribe to, so a request to `$JS.<code>.API.>` from the hub (`stone js
  pull --domain <code>`, say) failed with "no responders". Re-running
  `demo-seed` updates an existing install's role. A gateway that is already
  connected picks it up only after its agent re-fetches the leaf config and
  reconnects. Roles you wrote yourself are not touched; add `$JS.*.API.>` to
  their subscribe list for the same effect. The `application` role is left
  as it is (publish `$JS.API.>` only): managing an edge site's JetStream is an
  operator's job, and an application that needs it can be given it.

### Fixed

- **List views show cards below 1280px, not 1024px.** The sidebar opens at
  1024px, so the table got about 680px there, and on the Things list the
  Location column wrapped one character a line. Between 1024px and 1279px
  every list now uses the card layout phones and tablets already had.

## [0.20.0] - 2026-11-14

A minor, server and console. Re-issuing a Nebula host certificate now revokes
the certificate it replaces. Before, the old certificate stayed valid until it
expired (pb-nebula v0.6.0). There is nothing to run on upgrade: pb-nebula adds
two columns when it starts. One behaviour changes: a host re-issued on request
is cut off from each peer that redeploys before the host fetches its new
config. Certificates replaced before this release were never stored and stay
valid; the upgrade notes say what to do about one that matters.

### Upgrading

- **Nothing to run.** pb-nebula adds two columns to `nebula_hosts` on start
  (`revoked_certificates`, `retired_certificates`); there is no migration.
- **A Nebula certificate replaced before this release stays valid until it
  expires.** It was never stored, so it cannot be listed. If one matters, such
  as a host deactivated after a leak and since reactivated, rotate the
  organization's Nebula CA: once `finish` runs, nothing the old CA signed
  verifies.

### Security

- **A replaced Nebula certificate is revoked.** Re-issuing a host overwrote its
  certificate and kept the old one nowhere, and Nebula has no CRL, so the old
  certificate stayed valid until it expired. A host taken out of a group kept
  the group in the certificate its device still held. Reactivating a device that
  had been deactivated after a leak took the leaked certificate off every
  peer's blocklist. And Re-issue, the remedy `SECURITY.md` names for a leaked
  key, blocklisted nothing. pb-nebula v0.6.0 keeps each replaced certificate
  until it expires and lists it in `pki.blocklist` across the organization's CA.
  A re-issue someone asks for revokes it at once: an edit to a host's name,
  overlay IP, groups, unsafe networks or validity, Re-issue, or reactivation. A
  routine one (the nightly renewal, CA rotation) does not, so it cuts no host
  off, but deactivating the host later refuses that certificate too.

### Changed

- **Re-issuing a Nebula host cuts it off until it is redeployed.** Every peer
  refuses the old certificate once its own config is redeployed, so until the
  host gets its new config it reaches only peers that have not. Before, it kept
  running on the old certificate. Each such change also regenerates every host
  config under the organization's CA, as deactivating one does. The Re-issue
  dialog and the host form now say so.

### Tests

- **An end-to-end suite runs the built binary** against the real NATS server
  and Nebula's own config loader (`e2e/`, `go test -tags e2e -count=1 ./e2e/`,
  a step in CI). It covers five cases:
  - issued creds connect;
  - a Thing publishes only where its role allows;
  - a suspended organization stays off the bus;
  - a deactivated Thing is disconnected;
  - Nebula starts on an issued lighthouse config and an issued host config.

  Against pb-nats v0.4.0 and pb-nebula v0.5.0, it fails on both bugs that
  v0.19.1 fixed.
- **A CA rotation test opens the tunnels Nebula would at every step**
  (`hooks/nebula_rotation_e2e_test.go`). It runs with some devices having
  fetched their new config and some not. After `prepare` and after `commit`,
  the two groups still reach each other. A device that skipped a wait does
  not. Deactivated hosts and another organization's hosts are refused
  throughout.

## [0.19.1] - 2026-11-14

A patch, server and console: no schema or migration change, and nothing to do
on upgrade. Two fixes come from the libraries and act on their own after the
upgrade. Nebula hosts issued by earlier versions could never start; the nightly
renewal job re-issues every active one (set `renew` on a host to fix it at
once). A suspended organization could be put back on the hub by any member, and
the first start removes any account that got back that way. A failed shared
dashboard save now says so, the cross-organization relation check fails closed
on a database error, and `init` reads `STONE_AGE_NATS_EMBEDDED_CONFIG`.

### Fixed

- **Nebula hosts can start.** Every host certificate the platform issued came
  with a private key that did not belong to it, and Nebula refuses to start on
  such a pair ("private key is not a pair with public key in nebula cert"), so
  no host could join the mesh. pb-nebula v0.5.1 issues X25519 key pairs, as
  `nebula-cert` does. **Existing hosts repair themselves:** the nightly renewal
  job (03:00) re-issues every active host whose key does not pair, so each
  device picks up a working `config_yaml` on its next fetch. To fix a host at
  once, set `renew` on it. Inactive hosts are not touched; reactivating one
  issues a new pair.
- **A suspended organization stays off the hub.** Suspension removes the
  organization's NATS account from the server, but any change to a NATS user in
  that account put it back. Any member, `dashboard` included, could undo an
  operator's suspension by rotating their own credentials, and an owner
  deactivating a device did the same. pb-nats v0.4.1 removes an inactive
  account instead of publishing it, whatever change queued it. The first start
  after upgrading also removes any suspended account that reached the hub this
  way.
- **A failed dashboard save no longer says "Dashboard saved".** The Save
  button did not wait for a shared (KV) save and always showed success, so a
  revision conflict or a lost connection discarded the edit silently. It now
  waits and shows the error. Every load, save and limit failure the dashboard
  store records also appears as a dismissible banner on the Visualizer; nothing
  showed them before (`stores/dashboard.ts`, `VisualizerView.vue`).
- **The cross-organization relation check fails closed on a database error.**
  `hooks/relation_tenancy.go` skipped a related record whose lookup failed for
  any reason, so a database error let the check pass. Only "no such record" is
  skipped now (PocketBase's own validation reports a dangling id); any other
  error refuses the save, as `hooks/lookup.go` already does elsewhere.
- **`init` honours `STONE_AGE_NATS_EMBEDDED_CONFIG` and `nats.embedded_config`.**
  It read only the `--nats-config` flag, while `serve --nats` reads all three, so
  setting the variable alone made `init` export to the default path and `serve`
  look somewhere else.

## [0.19.0] - 2026-11-13

A minor, server only. Four traps that the docs used to warn about are now
refused or fixed on the server, deactivating a Thing fails closed, and a
database error during a lookup is no longer read as "not found". One migration
(`schema_update_member_leave.go`) changes the `memberships` delete rule.
Nothing to do on upgrade, but three behaviours change: a Thing with a live
identity can no longer be deleted, a used Thing Type's `subject_prefix` can no
longer be edited, and a deactivation whose revoke fails is refused rather than
saved.

### Changed

- **A Thing whose NATS user or Nebula host is still active cannot be
  deleted.** The delete answers `400` and names the identity. A delete reaches
  neither identity, so it used to leave the credential working and the
  certificate trusted. Deactivate the Thing first, then delete it. A Thing with
  no identity deletes as before. The check is a model hook, so it also holds for
  the admin UI (`hooks/active_flag.go`, `guardThingDelete`).
- **A Thing Type's `subject_prefix` cannot change while any Thing uses the
  type.** The update answers `400` with the count. An edit moved every subject
  of every Thing of the type at once (ADR 0003, "The sharp edge"). A type that
  no Thing uses stays editable (`hooks/codes.go`).
- **An Organization created through the API without `active` is born active.**
  PocketBase bools have no default, so it used to start suspended, and its first
  Thing with a NATS identity failed with "no active NATS account". An explicit
  `"active": false` is kept (`hooks/org_active_flag.go`).

### Fixed

- **A migration with no embedded schema fails instead of skipping.** Every
  schema re-import logged a warning and returned success when
  `migrations.SchemaJSON` was empty, so `migrate up` recorded it as applied
  having imported nothing, and it never ran again. Only a build that forgot to
  set the schema could hit this; the shipped binary sets it.
- **A database error during a lookup is no longer read as "not found".**
  Managed-org exports, Thing creation (code, NATS username, identity email,
  Nebula hostname and overlay IP), invitation accept, organization codes, the
  owner membership and email-template seeding ignored the error and went on as
  if the record were absent. Managed-org exports could create a second export
  and a second hub import that way. Each now stops and reports the error
  (`hooks/lookup.go`, `findFirst`).
- **Deactivating a Thing fails closed.** Its NATS user and Nebula host are
  revoked before the Thing saves, and if either revoke fails the deactivation
  answers `400` and the Thing stays active. It used to save the Thing as
  inactive and only log the failure, so the console showed a device as cut off
  while its credential still worked. An identity revoked before the failure
  stays revoked. Reactivation is unchanged: best-effort, because a failure
  there leaves the device off (`hooks/active_flag.go`).
- **Linking a NATS user or Nebula host to a deactivated Thing revokes it.**
  The cascade used to run only when the Thing's flag changed, so an identity
  linked afterwards kept working behind a device the console showed as cut
  off. Every save that leaves a Thing inactive now revokes what it links, and
  refuses the save if it cannot.
- **Leave Org works for admin, member, viewer and dashboard.** The
  `memberships` delete rule allowed only an owner or admin, so the console's
  button always failed for the other roles. A user can now delete their own
  membership unless it is the owner one. `scripts/test-authz.sh` section 28
  covers this and the three changes above.

## [0.18.1] - 2026-11-12

Release packaging only: no code, schema or migration change, and nothing to do
on upgrade. The release now includes a FreeBSD amd64 binary.

### Added

- **A FreeBSD release binary**, `stone-age_<version>_freebsd_amd64.tar.gz`.
  FreeBSD is amd64 only, the same set the agent releases. The build is pure Go
  with `CGO_ENABLED=0`, like every other target.

## [0.18.0] - 2026-11-12

Console only: no schema change, no migration, and nothing to do on upgrade.
Dashboard templates are written `{name}`, as Thing Type prefixes and rules
already are, and the old `{{name}}` is still read. A switch, slider or gauge
row on a map or floor-plan marker is configured with the widget's own form.
One behaviour to know about: the switch widget now sends a payload that is not
JSON as typed, where it used to refuse it.

### Changed

- **Dashboard templates are written `{name}`**, the spelling Thing Type
  prefixes and the rule engine already use. Placeholders, help text, the
  variable editor and new widgets' defaults show it. `{{name}}` is still read
  everywhere, so no saved dashboard needs editing.
- **Either spelling works in every template.** `{{thing}}` resolves in a Thing
  Type prefix and `{device}` in a widget's subject. A widget whose subject, KV
  key or payload held a literal `{name}` matching a dashboard variable now has
  it filled in.
- **The slider's value template fills every `{value}`**, not only the first.
- **A switch or slider row on a map or floor-plan marker is configured with the
  same form as the widget**, and saved in the same shape. A switch row gains a
  default state for core mode, and honours a confirmation message if its config
  has one. No saved dashboard changes.
- **A gauge row on a marker uses the gauge widget's form for its scale**, and
  gains the decimal places field the row already honoured.
- **The switch widget no longer refuses a payload that is not JSON.** Text
  that does not parse is sent as typed, as a marker's switch row always did, so
  a bare `ON` works. Text that starts with `{` or `[` and does not parse shows a
  warning under the box, since a missing quote is the likely cause.

### Fixed

- **A floor plan item that used a dashboard variable named `org`, `location`,
  `thing` or `thing_type_code`** resolved to the value wrapped in braces
  (`{hq}`), and so matched nothing.
- **A widget form refused a KV key holding a `{name}` token**; only `{{name}}`
  skipped the check.

## [0.17.0] - 2026-11-12

Mostly removals. Inventory events, the `/32` certificate audit and ten
`/metrics` series are gone, and a Nebula network's CIDR can no longer change
after it is created. Also a Button Pad dashboard widget, shared-dashboard
fixes, and an invite-accept route bound to user logins. Upgrading is
`migrate up` (the container does it on start); check the metric names below
against your dashboards and alerts first.

### Upgrading

- **`nats.inventory_events_enabled` and `nats.inventory_local_subject` are
  gone**, and the server ignores them. A deployment that turned inventory
  events on keeps the `inventory-<org id>` exports, the `inventory-events`
  imports and the `platform-events` NATS user and role it provisioned. Nothing
  publishes through them any more; delete them by hand if you want them gone.
- **`GET /api/org/nebula/cert-audit` is gone**, and so is
  `stone nebula cert-audit` in stone-cli.
- **Run `migrate up`** (the container does it on start). It freezes
  `nebula_networks.cidr_range`; see Changed.
- **Ten metric names are gone from `/metrics`**: the eight `stone_age_nats_*`
  server series (`_embedded_up`, `_connections`, `_cluster_routes`,
  `_leafnode_connections`, `_slow_consumers_total`, `_msgs_total`,
  `_bytes_total`, `_jetstream_bytes`), `stone_age_certificates` and
  `stone_age_certificates_expiring`. Move any dashboard or alert on them; see
  Removed. `stone_age_nats_users_revoked` stays.

### Added

- **A Button Pad dashboard widget**: one widget holding a fixed rows × columns
  grid of publish-only buttons, with gaps where a position is empty. It keeps
  its shape on a phone, where separate Button widgets are paired two to a row
  and a remote built from them lost its layout. No request/reply,
  hold-to-repeat or per-key state.

### Changed

- **Every dashboard opens locked** (a new one opens unlocked), and the lock is
  no longer saved. One editor's save used to leave a shared dashboard unlocked
  on every display.
- **Shared dashboards can be renamed.** The KV key stays the same.
- **Hashed console assets are cached for a year** (`Cache-Control: immutable`).
  Vite content-hashes everything under `assets/`; `index.html` and `sw.js`
  are not cached this way.
- **The floor plan's zoom range follows the image**: one level out and five in
  from the fitted zoom, never less than 4× native. Zoom is fractional, so
  Fit fills the widget instead of rounding down to a whole level.
- **A Nebula network's `cidr_range` cannot change once the network exists.**
  pb-nebula regenerates host configs on a CIDR change but re-signs no
  certificate, and Nebula routes the overlay from the certificate, so the edit
  left every host in the network unable to reach its peers until each was
  renewed by hand. The update rule now refuses it, and the network form shows
  the CIDR read-only when editing. Create a new network instead.

### Removed

- **Inventory events on the bus.** Publishing was best-effort, so a missed
  event was simply lost, and every consumer still had to poll the list API to
  be correct. Polling is what remains: `demo/inventory` shows the pattern.
- **The `/32` certificate audit**: the route, the "Wrong mask" badge on the
  Nebula host list and the banner on the host page. It found certificates
  signed by pb-nebula before v0.3.0. pb-nebula re-signs a host when its
  `overlay_ip` changes. Its own audit still logs a warning naming every active
  host whose certificate does not match its network, with the fix (`renew`),
  at start-up.
- **The embedded NATS server's metrics.** They copied nats-server's own
  counters, only with `serve --nats`. Monitor NATS the same way whether it is
  embedded or not: add `http: 8222` to `nats.conf` and scrape it with
  `prometheus-nats-exporter`.
- **`stone_age_certificates` and `stone_age_certificates_expiring`.** The
  warning window belongs in the alert rule:
  `stone_age_certificate_expiry_seconds - time() < 30*86400` (90 days for
  `kind="nebula_ca"`). `stone_age_certificates_expired` and the expiry
  timestamp remain.

### Fixed

- **`POST /api/org/invites/accept` is bound to user logins.** A Thing or NATS
  identity token is refused with `403` at the route, instead of reaching the
  handler and failing on the membership save.
- **The `$SYS` account is found by the operator's `system_account_id`**, as
  pb-nats does, not by the name "System Account". An organization named like
  it could have been picked up by `leaf-config` and the readiness check.
- **A database error during the cross-collection type-prefix check now refuses
  the save.** It used to let a clashing prefix through.
- **Shared dashboards:** the list shows each dashboard's name, not its KV key;
  switching between a shared copy and its local source rebuilds the grid and
  subscriptions; saving no longer offers Update for your own change; deleting
  the open dashboard opens another instead of a blank screen; and unsaved
  changes are confirmed before you leave.
- **Durations:** `500ms` is 500 milliseconds, not 500 minutes.
- **Accepting an invitation switches to that organization**, not to the last
  membership in an unsorted list.
- **The organization delete and owner fields say what actually happens**:
  delete removes memberships and leaves inventory, the NATS account and the
  Nebula CA orphaned; reassigning the owner gives the new owner an owner
  membership and the previous owner keeps theirs.
- **File tokens:** a token whose mint was in flight at logout is discarded.
- **KV watchers report every bucket-open error**, not only "not found".
- **The `postcss-selector-parser` override is pinned to exactly 7.1.6.**
  7.2.0 escapes selectors twice under Tailwind 3, and 127 selectors in the main
  stylesheet stopped matching while every check stayed green.

## [0.16.0] - 2026-11-05

Three tenant-isolation fixes: the platform's own NATS exports are private to
the one account each serves, a Thing no longer answers a password reset, and an
organization can be deleted only once it is suspended and empty. Also a floor
plan dashboard widget, and PocketBase v0.41.1 on its new module path. Upgrading
is `migrate up` (the container does it on start).

### Upgrading

- **Deleting an organization now needs it suspended and empty.** The delete
  is refused while the organization's NATS account is still active, and while
  it still has Things, Locations or Nebula hosts. Suspend it (clear `active`),
  remove what is left, then delete.
- **Run `migrate up`** (the container does it on start). It adds
  `allowed_importers` and `revocations` to `nats_account_exports` and re-saves
  every managed organization, which makes its helpdesk export private. Inventory
  exports are made private by the sweep on the next start.

### Added

- **Floor plan dashboard widget.** A location’s uploaded floor plan as a
  dashboard widget, with the Things placed on it as live markers. Markers are
  inventory: they are the Things in the chosen location whose
  `floorplan_position` is set, so positions stay editable only on the location
  page and a dashboard cannot drift from the floor. State bindings are written
  **per Thing Type**, not per Thing, and resolve `{thing}` against each one, so
  sixty doors take one binding and one subscription. Clicking a marker opens
  the same detail panel the map widget uses. Nothing was added to the API: no
  schema change, no migration, no rule change.

  Note that this puts a location’s floor plan and its fixtures on any screen
  that can open the dashboard, including one signed in with the `dashboard`
  appliance role, which the console otherwise does not let browse inventory.
  The reads were always permitted (they are org-scoped, not role-scoped); the
  widget makes them visible. `plans/floorplan-widget.md` records the decision.

- **Setpoint and level rows on map and floor plan markers.** A marker’s detail
  panel can now carry a slider (writes a number to a KV key or a subject) and a
  gauge (reads one back as a level bar), alongside the existing text, KV, switch
  and publish rows.
- **A Northwind cold-chain dashboard, in the demo**
  (`demo/dashboards/northwind-cold-chain.json`). A console export, ready to
  import, that reads the subjects and twin keys the Northwind rules publish, so
  the demo has a dashboard alongside its inventory and traffic.

### Changed

- **PocketBase v0.41.1, on its new module path.** PocketBase moved off GitHub
  to `ganigeorgiev.com` with v0.41.0 and archived the GitHub repository, so
  `github.com/pocketbase/pocketbase` gets no release after v0.40.6. Every
  import now reads `ganigeorgiev.com/pocketbase/...`, `dbx` included.
  pb-audit v0.3.0, pb-nats v0.4.0 and pb-nebula v0.5.0 make the same move and
  nothing else. They had to move together with this binary: Go treats the two
  paths as unrelated modules, and a build that mixes them has two `core.App`
  types and does not compile. `--version` names the new path. Beyond the move,
  v0.41 adds an `Extra` map to hook events, a `StartBannerFunc` on the serve
  event, minor mailer fixes, and lowers the default
  `PB_THUMBS_MAX_SOURCE_PIXELS` from 250 to 100 megapixels.
- **nats-server v2.15.2 and nats.go v1.55.0.** nats-server stays on the v2.15
  line this platform has run since v0.10.0.

### Security

- **A tenant could import another tenant's events.** The platform's own
  exports were public: the per-organization inventory export on the provider
  account, and each managed tenant's `helpdesk-events` export. Any account can
  import a public export, and an owner may create an import that names any
  account key. So a tenant that knew the hub key (shown on its own inventory
  import) and another tenant's code (printed on labels) received that tenant's
  thing and location records whenever inventory events were on. Both exports
  are now private (`token_req`) to the one account each is meant for, listed in
  the export's new `allowed_importers`. pb-nats v0.3.3 signs the activation
  token for that account, and nats-server refuses the import from any other.

- **A member could sign in as a Thing they created.** The record API let a
  member choose the new Thing's email, and PocketBase answers
  `request-password-reset` on every auth collection with password sign-in. A
  reset sent to the member's own mailbox gave them the Thing's password, and
  with it the credential of any identity an admin later attached. Password
  reset is now refused for Things. Owners and admins set a Thing's password
  directly, as before.
- **Deleting an organization could leave its tenant on the bus.** A delete
  blanks the organization on the records that pointed at it rather than
  removing them, so a delete of a live tenant left its NATS account published
  and its Things signing in, and `GET /api/me/leaf-config` compared a blank
  organization with a blank one and served the account. The delete now needs
  the organization suspended and empty (above), and the leaf-config checks
  refuse a blank organization.

### Fixed

- `init` refuses a `--nats-config` whose file is not named `nats.conf`.
  `nats export` always writes that name, so any other one was never found,
  and every start ran `init` again, resetting the superuser password.

### Tests

- `scripts/test-authz.sh` refuses a Thing password reset while a user one
  succeeds, refuses a member changing a Thing's email, and refuses an
  organization delete while active and while it holds a location. It also
  asserts that the inventory export is private to its tenant's account, and
  that the tenant's account JWT carries the activation token for its own
  import (328 checks, from 320).

### Dependencies

Development scope only: nothing here reaches the binary or the console bundle
at runtime.

- **`minimatch` ^11.0.1 and `glob` ^14.0.2, by override**, off
  GHSA-g3hv-75wg-m249 and GHSA-3g3m-2fjr-6pw4. Both arrive only through
  `@vue/test-utils` → `js-beautify`, which pins the vulnerable ranges even in
  its latest release, so an override is the only fix. `npm audit` is clean.

## [0.15.0] - 2026-11-03

`stone-age init` makes a binary deployment two commands, inventory changes can
be published on the bus, and the console's dashboards are reworked for phones
with one icon set throughout. One view-only migration; no data changes. The
collection-name settings are gone from `config.yaml`.

### Upgrading

- **A duration setting that does not parse now stops the server.**
  `audit.retention.max_age`, `readiness.interval` and `readiness.timeout` take
  Go durations. A value like `30d` (days are not a unit) used to be ignored in
  silence, which for `max_age` meant retention by age was off. Write `720h`.
- **Run `migrate up`** (the container does it on start). It adds the
  `org_stats` view; no data changes.

### Removed

- **The collection-name settings.** `tenancy.*_collection`,
  `nats.*_collection_name`, `nebula.*_collection_name` and
  `audit.collection_name` are gone from `config.yaml`, and a config that still
  sets them is ignored. The API rules in `schema.json` name each collection
  directly, so a renamed collection only ever broke authorization. The names
  are now constants that match `schema.json`.

### Added

- **`stone-age init`: first-run setup in one command.** It runs `superuser
  upsert`, `migrate up`, `bootstrap` and `nats export` in the one order that
  works, so a binary deployment is `init` then `serve --nats`. The password
  comes from `STONE_AGE_BOOTSTRAP_PASSWORD` or a prompt, and never appears in a
  process list. It writes the NATS config where `--nats-config` points and does
  nothing once that file exists; a run that fails part-way can be repeated. The
  container entrypoint now calls it instead of running the four commands
  itself. `bootstrap --operator-org ""` now skips the operator organization
  without prompting.
- **The organization page shows the tenant's size and its identity
  boundaries.** An Inventory card counts things (and how many are active),
  locations and members, and an Identity card shows the organization's NATS
  account and its Nebula CA, with an expiry warning inside 90 days and the
  rotation state when one is in flight. Both are on the operator-only
  organization page.
- **`org_stats`**, a view collection with one row per organization carrying
  those four counts and nothing else, readable by platform operators only.
  Operators still have no read access to tenant inventory itself; see
  `AUTHORIZATION.md`.
- **Inventory events on the bus.** Every Thing and Location create, update and
  delete is published as the record plus a `changed` list, and each
  organization receives its own on `stone-age.inventory.<kind>.<action>`
  through a per-organization export/import pair that the console shows
  read-only. A location move republishes its subtree, since the paths change
  with it. A failed publish never fails the write. Off by default: set
  `nats.inventory_events_enabled: true`, and `nats.inventory_local_subject` to
  move the tenant-side prefix.
- **NATS → Services lists the micro services answering in the account**, edge
  agents (`stone-agent`) included. The list has one row per service, with its
  instance count, version, and request and error totals, and flags a service
  whose instances run more than one version. A service's page lists its
  instances with their metadata keys (a site code, a location) as columns, marks
  any instance off the most common version, and opens an instance to show each
  endpoint's subject, requests, errors, average time and last error. Go
  pseudo-versions are shortened to the base version and commit. It asks
  `$SRV.INFO` and `$SRV.STATS` when a page opens or on Refresh and stores nothing. The
  console's NATS user needs publish on `$SRV.>`, and the page says so when it
  is refused. A service behind a leaf node answers only if the leaf's uplink
  credential allows `$SRV.>`, so an empty list is not proof that anything is
  down. Shown to owners and admins while the console is connected.

### Changed

- **One icon set across the console.** Every emoji in the app shell, views
  and dashboards is a lucide icon, so icons follow the theme and look the
  same on every OS. Nav icons stay visible on the light theme's active item.
- **Dashboards on a phone read as tiles.** Stat cards and gauges pair two to a
  row, charts and the console get a full row, locked tiles carry their title
  inside the card, and controls have 44px touch targets. A phone toolbar keeps
  the name, Save and the lock, with the rest in an overflow menu that also
  reaches the debug panel.
- **The console reopens the dashboard you had open**, after a pinned startup
  dashboard, shared dashboards included.
- **Dashboard widgets:** a "12s ago" freshness label on every buffer-fed
  widget, threshold lines and an optional fixed y-axis on line and bar charts,
  a bar gauge, stat card decimal places and a "rising is bad" trend, and one
  disconnect banner instead of a red border on every widget. The dashboard
  role is offered every widget type.

### Security

- **DOMPurify 3.4.17**, used by the Markdown widget. None of the three
  advisories it fixes applies to the plain `sanitize()` call the widget makes.
  `undici` (via `jsdom`) moves to 7.30.1; it is a test-only dependency.

### Fixed

- `bootstrap` stops if it cannot set `is_operator`, instead of warning and then
  printing a summary that says it did.
- The console waits for the first organization to be selected before loading a
  page, so the first page no longer asks for data in the wrong context.
- A failed organization switch shows an error, instead of doing nothing.
- Moving from one location to another starts its sub-location and thing lists
  on page one.
- The debug panel reports a copy with a toast rather than `alert()`, and the
  service worker no longer logs on every load.
- Naming a new local dashboard uses the console's own dialog rather than the
  browser's `prompt()`, the last native dialog left in the console.
- On a phone, a wide stat value no longer pushes every tile past the edge of
  the screen, and widgets mount once instead of twice.
- Gauges: zones meet without overlapping, range labels are readable in a
  phone tile, a long value fits the dial, and a min at or above the max says
  so instead of drawing nothing.
- Locking a shared dashboard no longer marks it as changed, and a locked
  dashboard still lets you choose variable values.

### Tests

- `scripts/test-authz.sh` covers invitation edits and deletes and the NATS
  export and import records, including a user who is admin in one organization
  and dashboard in another (310 checks, from 275).
- `scripts/test-authz.sh` reads `org_stats` as an operator with no
  membership and denies the organization's owner and the dashboard role
  (315 checks), and the scoping of the inventory events export/import pair
  (320 checks).
- The code repetition test no longer fails on one honest collision in 2,000
  draws, about one CI run in a hundred.

## [0.14.0] - 2026-10-24

Authorization fixes around organization owners and device passwords, a
handful of small bugs found in a pre-release review, and documentation that
had drifted from the code. One rule-only schema migration; no data changes.

### Upgrading

- **Run `migrate up`** (the container does it on start). It re-imports
  `schema.json` for the membership and invitation rules under Security.
- **Read the migration's log for owners without a membership.**
  `organizations.owner` no longer grants anything by itself, so an owner whose
  owner or admin membership is gone loses access to the organization. The
  migration names each such organization and grants nothing, because it cannot
  tell an owner who was removed on purpose from one who never had a row. If
  one should have access, invite them as admin; operators can invite into any
  organization.
- **`--config=/path` now works.** Only the space-separated form,
  `--config /path`, was honoured before; the `=` form fell through to
  `./config.yaml` or the built-in defaults without a word. If you have been
  passing the `=` form, the file you named takes effect from this release.

### Security

- **Removing or demoting an organization's owner now takes effect.** The
  memberships and invites rules had a branch on `organizations.owner` that
  never looked at the owner's membership. An owner an admin had demoted, or
  removed, kept managing invitations and members and could PATCH their own
  role back to owner; and because `memberships.user` was frozen only for a
  caller editing their own row, a removed owner could also PATCH any
  membership in the organization to `{"user":"<self>","role":"owner"}` and be
  back in, displacing the member who held it. The owner branches are gone, so
  the membership role is the only authority, and `user` is frozen on every
  branch. An operator who reassigns an organization's owner now gives the new
  owner an owner membership with it; before, they got none and could not
  write inventory.
- **A member never learns a Thing's password.** Whoever can sign in as a
  Thing can read the credential of any identity an admin later attaches to it,
  and members create Things. `POST /api/org/things` now returns the generated
  password to owner and admin only, and a password a member sends to the
  record API is replaced. A member's Thing gets its password from an owner or
  admin, who can set one on the Thing form.
- **`/metrics` no longer lets an anonymous client mint time series.** The
  `method` label was taken from the request as sent, Go accepts any token as a
  method, and the catch-all route runs the metrics middleware, so every made-up
  method added a counter and a histogram. Anything outside the standard methods
  is now `method="other"`.
- **The deactivated-device guard refuses on a database error.** A failed lookup
  was treated as "no deactivated Thing links this identity", so a transient
  error could let a decommissioned device's NATS user or Nebula host come back
  up. It now fails the save.

### Fixed

- **The batch API no longer hangs on inventory collections.** The activity feed
  wrote its row through the root app, which waited on SQLite's only write
  connection while the batch transaction held it, so any `/api/batch` touching
  things, locations or the three type collections timed out — and the feed row
  landed anyway, describing a change that had rolled back. The row is now
  written inside the request's transaction. The batch API is off by default and
  the console does not use it.
- **The console no longer sits on "Reconnecting…" forever** once the NATS
  client gives up, as it does after repeated auth errors when the user's
  credential is revoked or the organization is suspended. It shows
  disconnected.
- **Searching a location's sub-locations or things with a `"` in the query**
  produced an invalid filter and the list silently kept its old rows. The query
  is now bound with `pb.filter`, like every other search box.
- **Switching organization no longer leaves the previous one on screen.** The
  live values and chart history buffered for each widget, and an open shared
  (KV) dashboard, carried over into the new organization. Both are reset on
  the switch, falling back to a local dashboard.
- **Viewers are no longer offered the floor plan's Position control.** The save
  was refused by the API and the dragged marker stayed where it was dropped.

### Dependencies

Development scope only: nothing here reaches the binary or the console bundle
at runtime.

- **vite 8.3.5** (from 8.2.1), off three launch-editor advisories
  (GHSA-587h-7wmj-h5pm, GHSA-698v-4r3x-3vcv, GHSA-r825-w8mm-5pxw, all
  Windows-only). Rolldown moves 0.144 → 0.155; all 138 emitted chunks were
  compared by sourcemap and none changed which packages it holds, and the
  MapLibre worker is still emitted. Builds are about three times faster.
- **vitest 4.1.12** (from 4.1.11), off two `@vitest/mocker` advisories
  (GHSA-xp26-3454-mjgp, GHSA-qxg6-89mg-rqv8).

## [0.13.1] - 2026-10-21

Nothing here changes what the platform does. It is the console's internals, the
contributor documentation that was missing, and a test that failed on CI for
reasons that were never about the code under it. No schema migration, no
dependency bump, no API surface — upgrading from 0.13.0 is replacing the binary
or the image.

**Adding a widget to the console meant editing six places across three
directories, and two of them failed in silence.** `MOBILE_TITLED_TYPES` and
`MOBILE_EXPANDABLE_TYPES` were hardcoded `Set`s of type strings inside
`WidgetContainer.vue`: leaving a type out of either was an error nowhere, so
the widget simply behaved wrong on a phone, where nobody developing it was
looking. A seventh place was the Add Widget palette — sixteen hand-written
`<button>` blocks — where the omission is total, since a widget missing from it
cannot be added to a dashboard at all.

All of it is one object now, `ui/src/components/dashboard/widgets.ts`: the
renderer, the config panel, the palette entry, both mobile behaviours and
whether the shared data-source panel applies, keyed by widget type. Adding a
widget is the component plus one line there, and because the object is a
`Record<WidgetType, …>`, a type with no entry does not compile. It is a map and
not a plugin system, deliberately — no `import.meta.glob`, no manifest, no
self-registration. Sixteen widget types that change about twice a year do not
need a framework, and the object is less code than the switch, the two `Set`s,
the second component map and the palette markup it replaced.

Two things are visible from outside. Config panels load on demand now, because
folding them into that object would otherwise have pulled twenty editor
components into the chunk that renders a dashboard nobody is editing; the
configure modal fetches its panel on open. And a widget category with nothing
in it — which only happens where a caller restricts the palette — is no longer
drawn as a heading over an empty row.

**`WidgetConfig` is a discriminated union, so a widget's own config object is
present rather than asserted.** Sixteen optional `xxxConfig?` fields on one
interface meant every widget read `props.config.gaugeConfig!` — an assertion
the compiler accepts and the browser finds out about — and a type could reach
the palette without ever declaring a config at all. The field *names* are
unchanged on purpose: a single `config` field would read better and would also
rename keys inside every dashboard ever saved to localStorage, to a KV bucket,
or to an exported JSON file somebody is keeping. Stored dashboards load exactly
as they did.

**The console has a widget gallery, in dev builds only.** `npm run dev`, then
`/dev/widgets`, renders every widget type against fixtures with no NATS
connection, no login and no dashboard. Roughly 24,000 of the console's lines
are the dashboard and its widgets and CI renders none of them, so this is the
nearest thing to an eye on them. The route is registered inside
`if (import.meta.env.DEV)`, which Vite replaces with the literal `false`, so
the view and its fixtures are dropped from a production bundle rather than
merely unreachable from one.

**Three components are now rendered by the test suite, bringing the total to
five of 242.** The suite is otherwise pure logic on purpose, and the list at
the top of `ui/vitest.config.ts` says what earns a mount: a failure that is
both silent and total.

- `ThingFormView` and `NebulaHostFormView`, the two places the UI meets
  provisioning. What is pinned is the body each one submits, which is not a
  shape the compiler checks — including that a member's Thing edit **omits**
  `nats_user` and `nebula_host`. That is not tidiness: the member branch of
  `things.updateRule` requires `nats_user:changed = false`, a field absent from
  a JSON body counts as unchanged, and sending it turns an ordinary inventory
  edit into a 404. `scripts/test-authz.sh` proves the server half; this proves
  the client still sends what that half expects. The Nebula form's tests pin
  the translations pb-nebula needs: comma-separated groups to an array,
  textareas to trimmed lines, a half-filled unsafe route dropped, an empty MTU
  sending `0` rather than `null`, and `validity_years` omitted when blank.
- `AddWidgetModal`, because a widget missing from the palette cannot be added.

**`ui/CONTRIBUTING.md`** is the short version for somebody who has not opened
the repo before: running the console, the gallery, and how to add a widget in
two files.

**A NATS limits test polled a report the server revises.**
`TestNatsLimits/real_server/a_Subs-0_credential` failed on CI twice in a row on
a diff of three markdown files, at roughly two failures in eight locally. The
safety property was never in doubt — the subtest fails if a `Subs-0` credential
is still connected after five seconds, and that never fired. What failed was
the follow-up assertion that something *names* the subscription limit: the
server's closed-connection ring may not hold the entry yet, or may hold it
under a provisional `Client Closed` reason that is replaced moments later. The
server report is now polled for up to two seconds, the same patience the client
report already had. The assertion itself is unchanged and deliberately not
weakened to "closed is enough".

### Upgrading

- **Nothing to do.** No migration, no configuration change, no credential
  re-issue. Dashboards saved by 0.13.0 load unchanged.

## [0.13.0] - 2026-10-19

**A lighthouse can be reached at more than one address, and a host can say
where it really is.** Three optional columns on a Nebula host, all omitted from
the generated config when unset, all added to an existing deployment at
bootstrap:

- `additional_host_ports` — the rest of a lighthouse's `static_host_map` entry.
  Nebula's value there is a list and always was; one address was the shape of
  the column, not of the feature. A dual-stack lighthouse, one reachable over
  two internet paths, and split horizon — peers in the lighthouse's own rack
  bootstrapping via its LAN address while roaming peers use the public one —
  were all inexpressible. `public_host_port` stays the primary and remains the
  only source of `listen.port`.
- `advertise_addrs` — what a host reports about *itself* to the lighthouses, as
  opposed to what peers are *told* about it. Behind cloud 1:1 NAT both are
  needed: the host sees only its private address on the wire and reports that
  to every peer that queries, while `static_host_map` is simultaneously and
  correctly pointing those peers at the public one.
- `local_allow_list` — which of a host's own interface addresses it advertises.
  Nebula's default is all of them, so a containerised host offers `docker0` at
  172.17.0.1 and every bridge to peers, who then burn a handshake timeout each.
  The symptom is slow tunnel establishment rather than anything that logs as an
  error.

An existing one-address deployment renders byte-identical config after this
upgrade, asserted as a whole-document comparison rather than key by key:
`config_yaml` is pulled by devices, so a diff that is only whitespace still
reads as "every host changed" and still earns a restart of the fleet.

**`public_host_port` is parsed properly, and a malformed one is refused.** It
was split on the last colon, and two shapes got through silently: an address
with the port left off rendered `listen.port` 0, and a bare IPv6 address
rendered `listen.port` 1. Either way the host is advertised to the whole
network through every peer's `static_host_map` and reachable from none of it.

**PocketBase v0.40.5, and Go 1.27 with it.** v0.40.0 raises the minimum Go
version, so building from source now needs 1.27. PocketBase also moved its JSON
column types onto `encoding/json/v2`, which does not HTML-escape by default: a
NATS permission list stored as `[">"]` now serializes as `[">"]`. The
value is identical and an empty allow list still grants nothing — that was
checked specifically, by comparing both versions side by side, because `>` is
the full-access wildcard and the two render differently. Nebula `config_yaml`
is unaffected: it is generated with `yaml.Marshal` and never passes through
JSON, so no device sees a changed config.

**Off a dependency its author retracted.** `gabriel-vasile/mimetype` v1.4.15
was withdrawn for spending quadratic time on specially crafted CDF files
(GHSA-jjmc-jx7j-hp68). This binary now requires v1.4.16 directly, and
pb-nebula v0.4.1, pb-audit v0.2.2 and pb-nats v0.3.2 carry the same correction
so the requirement is no longer held here alone.

### Upgrading

- **Building from source needs Go 1.27.** The container image handles itself.
  Nothing else changes for a deployment that runs the published image.

- **Expect one JWT re-issue per NATS user, spread over time.** The escaping
  change above means pb-nats sees each user's permission fields as changed the
  first time that record is saved after the upgrade, and re-signs its JWT. It
  is lazy — nothing happens until something writes the record — one per user,
  and the new JWT carries identical claims. Credentials already in the field
  keep working. The same one-time change appears in the audit trail's
  `changed_fields`.

- **No migration is required for the Nebula columns.** They are added at
  bootstrap and omitted from generated config until set, so an existing host
  renders exactly what it rendered before.

## [0.12.0] - 2026-10-15

**A gateway can check its leaf's account JWT without fetching its
credential.** New route `GET /api/me/account-jwt` returns only the caller's
account JWT and public key. The Agent's leaf refresh polls it and fetches
`GET /api/me/leaf-config`, which carries the Thing's nkey seed, only when the
JWT changed. Revocations live in the account JWT, so this is how a revocation
reaches a site's leaf node without sending key material every few minutes.

**The docs no longer say a revocation or suspension disconnects every device
at once.** That holds at the hub. A site's leaf checks credentials against its
own preloaded copy of the account JWT, so a revocation reaches it at the
Agent's next leaf refresh, and an organization suspension does not reach it.

## [0.11.0] - 2026-10-12

**Edge sites can join a fresh install.** The NATS config that `nats export`
writes, and that the container generates on first boot, now has a leaf node
listener on 7422 and the hub's JetStream domain. Before, an edge box had
nothing to connect to, and with a listener added by hand every mirror from the
hub still failed. Set `STONE_AGE_NATS_LEAF_URL` to the address edge boxes dial.
An existing deployment needs two settings added to its `nats.conf`: see
Upgrading.

**A NATS role saved without its limits works again, and a limit of 0 is
refused.** NATS reads 0 as none, so every user of such a role was disconnected
as soon as it connected. An unset limit is now -1, and the upgrade repairs
roles that hold 0.

### Upgrading

- **Add the leaf node listener and the domain to an existing `nats.conf`.**
  Nothing rewrites it: the container generates it only on first boot, at
  `/data/nats-config/nats.conf`. Add the two blocks by hand and restart. Use
  your `nats.jetstream_domain` if it is not `hub`. Adding the domain keeps
  existing streams and buckets.

  ```
  jetstream: {
    store_dir: '...'    # leave as it is
    domain: hub
  }

  leafnodes {
    port: 7422
  }
  ```

  In Docker, also publish the port with `-p 7422:7422`.
- **Set `nats.leaf_url` before an edge box asks for its config.**
  `GET /api/me/leaf-config` now answers 503 while it is empty. The agent shows
  that message, which names `STONE_AGE_NATS_LEAF_URL`.
- **Check `nats.default_limits` for 0 before deploying.** `stone-age` refuses
  to start when `max_connections`, `max_subscriptions` or `max_payload` is 0.
  Use -1 for no limit.
- **Fetch `.creds` again on devices whose role held a 0 limit.** The upgrade
  sets those limits to -1 and re-signs the role's users. The console picks up
  its new credential by itself.
- **If you rotated credentials with `regenerate` after a stolen database, set
  `revoke` now.** See Security.

### Security

- **After a stolen database, rotate NATS credentials with `revoke`, not
  `regenerate`.** `SECURITY.md` said to set `regenerate` on every `nats_users`
  row, and the 0.5.0 and 0.7.0 notes said the same. `regenerate` signs a new
  JWT for the *same* stored seed and revokes nothing, and every stolen
  `creds_file` contains that seed, so the leaked credentials kept working.
  `revoke` generates a new key pair and puts the old public key on the
  account's revocation list. Each device then needs its replacement `.creds`
  redelivered. If you followed the old advice, set `revoke` now.
  Documentation only. The code has not changed.

### Fixed

- **Edge sites can join a fresh install.** `nats export` wrote no leaf node
  listener and no JetStream domain, so an edge box had nothing to connect to.
  Even with a listener added by hand, every mirror from the hub failed: the
  agent asks for the hub's JetStream as `$JS.hub.API`, and a hub with no domain
  does not answer it. The export (pb-nats v0.3.1) now writes
  `leafnodes { port: 7422 }`, and
  `domain` inside `jetstream { }` from `nats.jetstream_domain`, the key that
  `GET /api/me/leaf-config` already serves to agents as `hub_domain`. The
  container exposes 7422. Set `STONE_AGE_NATS_LEAF_URL` to the address edge
  boxes dial. When `nats.leaf_url` or `nats.jetstream_domain` is empty,
  `GET /api/me/leaf-config` now answers 503 and names the setting, instead of
  serving a config the agent rejects. An existing deployment keeps its
  `nats.conf`: see Upgrading.
- **A NATS role created without its limits now works.** A role created through
  the API, `stone nats-role create` or `stone apply` without `max_subscriptions`,
  `max_data` and `max_payload` stored 0 for each, and NATS reads 0 as none.
  Every user of the role was disconnected as soon as it connected, and the
  browser reconnected every few seconds with no message in the console UI. A
  limit left unset is now -1: no per-user limit, and the account limit still
  applies. The upgrade sets -1 on every role limit that holds 0 and re-signs
  the users of those roles. The console picks up the new credential when it
  next connects. A device that stores its `.creds` file needs the file fetched
  again.
- **A NATS limit of 0 is now refused.** A write that sets a role limit, or an
  account's connection, subscription, payload or data limit, to 0 gets an error
  that says what 0 would do. The console forms show that error. JetStream 0
  is still allowed, because it means JetStream off. An account limit that is
  already 0 is left as it is. `stone-age` now refuses to start with 0 for
  `nats.default_limits.max_connections`, `max_subscriptions` or `max_payload`.
  In `nats-server.conf` 0 means "use the server default", but these values go
  into the account JWT, where it means none.
- **Switching organization starts every list over.** Only the Activity list
  reset its page number, so page 2 of a long list switched to an empty page
  in an organization with fewer records. A list now opens on page one with no
  search and its default order, and loads once: a search typed before the
  switch used to load it twice. The Locations list no longer carries the
  previous organization's search into the next one.
- **Switching organization on a record page goes to its list.** The record
  belongs to the organization being left, so the page kept showing it, and any
  action on it failed. A Thing goes to Things, a stream to Streams, and so on.
- **Switching organization checks the page against your role there.** An owner
  in one organization and a viewer in the next, on a page a viewer cannot open
  (NATS Users, say), stayed on it and saw a mostly empty screen. The page now
  goes to the dashboard, as opening it directly would.
- **A deleted KV key no longer keeps its last value on screen.** The Slider
  and Status widgets ignored deletes, so a removed key went on showing what it
  last held. The Slider now returns to its default value, as it does for a key
  that was never written (or when a variable points it at another key), and
  Status shows no data.
- **A Switch on a deleted KV key shows its default state.** It always showed
  OFF, whatever the switch's default was set to.
- **A Switch whose KV value is not JSON keeps updating.** A plain-text value
  such as `ON` stopped the switch reading its key, silently, until the page
  was reloaded.
- **A Switch toggle that is never confirmed stops showing "...".** If no state
  message matched within five seconds the switch stayed on "..." until one
  did. It now returns to the last state it knows.

## [0.10.0] - 2026-10-08

**pb-nats v0.3.0: an empty NATS permission list now grants nothing.** Until
now, a NATS role saved with a blank publish or subscribe list, held by a user
with no permissions of its own, was signed with `>`: everything in the
organization's account, including device command subjects and every KV bucket.
The account boundary held, so no other tenant was exposed. Now an empty
direction is signed as a deny of everything. See **Upgrading** before you
deploy.

Also: a Thing's page lists the NATS subjects it speaks on, a type's inventory
schema guides the metadata form without ever blocking a save, and the Thing
and Thing Type forms keep Save on screen. A device's credentials can be revoked
from its Thing page.

### Upgrading

Nothing changes when the new binary starts. No role or user is modified and no
credential is reissued. A user gets a JWT under the new rule the next time it
is reissued: a role or user edit, a regenerate, a revoke, or a reactivation.

- **Find roles with an empty Allow list.** Open **NATS → Roles** in the
  console, or `nats_roles` in `/_`, and look for a blank publish or subscribe
  list. Each one now grants nothing in that direction, unless the user has
  permissions of its own. The role page shows these as `None`, which is now
  accurate.
- **Write down what each one should grant.** For full access, enter `>` on
  publish and `>`, `_INBOX.>` on subscribe. Saving the role reissues its users'
  credentials. A role that sends requests needs `_INBOX.>` on subscribe.
- **Revoke where the old grant must stop now.** A credential minted before the
  upgrade still carries `>` and keeps working, because a reissue keeps the same
  key pair. Use **Revoke** on that NATS user, then deploy the new `.creds` to the
  device.
- **Re-enter Response Permissions on old deployments.** A database created
  before January 2026 had no `allow_response` fields on `nats_roles`, so the
  toggle on the role form saved nothing and every role read it as off. The
  fields now exist, but values set earlier were never stored. Turn it back on
  where it is needed.

pb-nats' own upgrade notes, including a SQL query that lists every affected
user, are in its `CHANGELOG.md`.

**The embedded NATS server is now v2.15.0** (it was v2.14.5). Read the
[2.15 upgrade guide](https://docs.nats.io/release-notes/upgrade-to-2.15) before
deploying. Two parts of it can affect a deployment:

- **A stream now allows at most 1000 consumers by default.** Every open KV view
  in the console and every dashboard widget that reads a stream holds a
  consumer on the hub. A busy tenant with many screens open can reach the
  limit. Once it is reached, new consumers are refused, and existing ones are
  never removed. Raise it with `max_consumers` on the stream or the account, or
  server-wide with `default_max_consumers` under `jetstream { limits { ... } }`
  in `nats.conf`.
- **If the Control Plane's server is one node of a cluster,** NATS recommends
  upgrading from v2.14.7 or later, and holding off stream scale and move
  operations until every node runs 2.15. A single embedded server needs neither.

**The edge agent is now a NATS micro service**, discoverable through
`$SRV.PING.stone-agent`, starting with its next release. Its NATS role needs
`$SRV.>` on subscribe. Without it the agent's commands still work, but the
agent does not appear in discovery and reports `degraded`. Behind a leaf node,
the gateway's own credential needs the grant too, because a request from the
hub has to cross that leaf connection.

### Security

- **Six Dependabot alerts in `ui/` are closed.** None was reachable from the
  console. `dompurify` 3.4.16 fixes two XSS advisories in `IN_PLACE` mode. The
  Markdown widget calls `sanitize()` on a string and never uses that mode.
  `vue` 3.5.43 brings `@vue/server-renderer` past an attribute-name XSS. The
  console never renders on the server. `source-map-js` and `brace-expansion`
  were refreshed in the lockfile. `postcss-selector-parser` is forced to 7.x
  under the held-back Tailwind 3. All 27 built CSS files are byte-identical
  with and without that override. `braces` still shows in `npm audit` because
  no fixed release exists. Like the others, it is a build-time dependency that
  parses only this repository's own globs.

### Added

- **A Subjects card on the Thing page.** It lists each operation of the
  Thing's type as the full subject it resolves to for this Thing, with its
  capability (`publish`, `subscribe`, `request`, `reply`). Types and operations
  are readable by every role, so members and viewers see it even where the NATS
  and Nebula details are locked. If a variable cannot be filled in, usually a
  missing location, the card says so instead of showing a subject the device
  cannot use. Each operation is one line, with the prefix the type's subjects
  share drawn quietly. A type with more than ten operations shows eight, with
  **Show all** and a filter.
- **Save stays on screen** on the Thing and Thing Type forms. Cancel and Save
  sit in a bar pinned to the bottom of the window, so a long form no longer
  hides Save at the end of the page.
- **Add a photo from the Thing or Location page.** Where there is no photo
  yet, anyone who can edit inventory sees a dashed **Add photo** plate in its
  place. It uploads and saves in one step, without opening the edit form.
  Viewers still see nothing there.
- **Revoke on the Thing page.** It sits beside `.creds` and Regenerate, as on
  the NATS user page: the current `.creds` file is rejected everywhere, and a
  new key and file are issued in the same step. Use it when a device's
  credentials leak. To take a device out of service, use Deactivate.

### Changed

- **A type's inventory schema is a form hint, not a rule.** Nothing on the
  server ever validated `metadata` against `metadata_schema`, and the form now
  agrees: required fields are marked and ranges are shown, but neither blocks a
  save. Keys the schema does not list appear as ordinary rows under **Other
  fields**, instead of being editable only in the JSON view.
- **The Thing edit form is laid out like the Thing page.** What the Thing is
  (Basic Information, Metadata) is on the left, and how it connects
  (Authentication, NATS, Nebula) is on the right. On a phone, inventory comes
  first. A member, who has no identity cards, gets one column instead of half
  an empty page.
- **The photo is edited where it is shown.** On the Thing and Location forms
  it moved out of its own card and into Basic Information, beside Name and
  Description, as on the detail pages.
- On the Thing page, "No NATS user linked" and "No Nebula host linked" offer
  owners and admins a link to attach one, instead of ending there.
- **The Thing Type form has one Subjects card.** It replaces "Subject &
  Capabilities" (the capabilities field it named was removed earlier) and the
  separate Operations card. It shows the prefix, the operations and the subjects
  they resolve to, updating as you edit.
- **Metadata opens expanded on wide screens.** It collapsed whenever a record
  had more than four fields. That is still the rule on a phone, where the page
  is one column, but on a desktop the space beside it was empty.
- The NATS role form says what an empty Allow list means. Its subscribe
  placeholder was `>`, which suggested a blank list meant everything. That was
  true before this release and is the opposite now.
- **nats-server v2.15.0 and nats.go v1.54.0.** See the note above for what the
  server upgrade can change.
- **The demo seed's `device` and `gateway` roles allow `$SRV.>` on subscribe**,
  so seeded agents appear in service discovery. Re-running `demo-seed` updates
  roles that already exist.

### Fixed

- **Response Permissions on a NATS role are stored.** `schema.json` now
  declares `allow_response`, `allow_response_max` and `allow_response_ttl`
  (migration `schema_update_role_response_fields`), and pb-nats v0.3.0 adds
  any missing role field at startup.
- **The Thing page described Regenerate wrongly.** Its dialog said the
  existing credentials would be invalidated immediately. They are not:
  Regenerate keeps the key, so every copy of the old file keeps working. The
  dialog now says so and points to Revoke.
- **The account key rotation dialog said users needed their credentials
  regenerated one by one.** pb-nats already reissues every active user's file
  after a rotation or a key removal, and leaves suspended users suspended. The
  work left is delivering the new files, and the dialog now says so.
- **Re-issue is no longer offered on a deactivated Nebula host.** A deactivated
  host is revoked by its certificate's fingerprint, and the blocklist is built
  from the stored certificate, so re-issuing one would un-revoke the
  certificate the device still holds the next time peer configs are rebuilt.
  Reactivating re-issues it anyway. **The API now refuses it too** (pb-nebula
  v0.3.3): setting `renew` on an inactive host returns a 400 that says why,
  whether it comes from a script, `stone`, or the PocketBase admin panel. One
  save that deactivates a host and changes its groups, hostname or overlay IP
  no longer re-signs it either, which had meant the deactivation revoked a
  fresh certificate rather than the one on the device. Such an edit is kept
  and takes effect when the host is reactivated.
- **The one-time password dialogs no longer close on a stray click** outside
  them, after creating a Thing or an organization. They already ignored
  Escape for the same reason.
- **A deactivated Thing's identities can no longer be brought back on their
  own.** Re-enable on the NATS user page, or the Active toggle on the Nebula
  host form, put the device back on NATS or the mesh while the Thing still
  said it was deactivated. Regenerate, Revoke and Renew did the same by
  minting a working credential. The server now refuses all of these while the
  Thing is deactivated, naming the Thing, and the console points at it
  instead. Reactivating the Thing brings both identities back, as before.
- **A deactivated Thing no longer offers credential actions.** Regenerate was
  still shown on one, and regenerating an inactive identity issues a credential
  that works, putting the device back on NATS while the page said it was cut
  off. Reactivate is the way back.

## [0.9.0] - 2026-10-06

**Two security fixes that any multi-user deployment should take.** A location
name could run script in the session of every owner or admin who opened a map,
and any role, `dashboard` included, could link its own membership to another
identity in the same organization and read that identity's NATS seed. Both are
closed, and both were confirmed live before the fix. See **Security**.

**Codes now name things, and locations know where they are.** A Thing or
Location saved without a code gets a generated one under its type's prefix,
codes are unique regardless of case, and every location carries a `path` of
codes from the root down. "Everything under BD-3" is one filter. ADR 0003 and
ADR 0004 in platform-docs.

**Charts draw time correctly.** Several series per chart on a real time axis, a
per-chart time window, a state timeline chart type, and messages stamped with
the time they happened rather than the time the browser saw them.

Also: `organizations.active` now suspends the tenant's NATS account (it used to
do nothing), every uploaded file needs a token to fetch, things and locations
can carry a photo, and new organizations get JetStream storage limits.

### Upgrading

Read this before `migrate up`. Four migrations can change behaviour you rely on.

- **Codes that differ only by case stop the migration.** It names the
  conflicting records and changes nothing. Rename one of each pair, then run it
  again.
- **An organization already marked inactive loses its NATS account at its next
  save.** Until now the flag did nothing, so an organization may carry
  `active = false` from an old click. Before you deploy, find them:

  ```sql
  SELECT id, name, code FROM organizations WHERE active = 0;
  ```

  Set `active` back on any that should stay connected. The operator and system
  organizations are exempt.
- **File URLs without a token now return 404.** Every file field is protected,
  existing deployments included. The console requests tokens itself. A file
  URL that you copied into another place, such as a wiki or an external
  dashboard, stops working.
- **A Thing Type with an empty subject prefix publishes on a different
  subject.** The default changed from `{thing_type_code}.{location}.{thing}` to
  `{thing_type_code}.{thing}`. If devices or rules depend on the old subject,
  set the prefix to the old pattern explicitly. See **Changed**.

The new JetStream and connection limits apply to organizations provisioned
after the upgrade. Existing accounts keep their limits until you edit the
`nats_accounts` record.

### Security

- **Map labels no longer execute stored HTML.** Leaflet assigns a string
  tooltip or popup to `innerHTML`, and every map label here is data that
  someone else wrote. Any `member` can name a location, so a name such as
  `<img src=x onerror=...>` ran script in the session of every owner or admin
  who opened the Locations map or a location's mini-map. That is a privilege
  escalation, with the PocketBase token and the NATS credentials in reach. The
  same sink took the location type and description in the mini-map popup, KV
  values on map-widget markers (which devices write), and static marker labels
  from imported dashboards. Labels are now set as text. A test reads the source
  and fails on any Leaflet content call that does not get a built element.
- **A member could read another identity's NATS credential in the same
  organization.** The self branch of `memberships.updateRule` let any role
  choose which NATS identity its membership links to, and `nats_users.viewRule`
  serves the `creds_file` of the linked identity. A `dashboard` login could
  link itself to a gateway or to the owner and read the seed.
  `relation_tenancy` refuses only another tenant's records, so it did not stop
  this. A member can now keep or clear its link. Only owner and admin can
  choose one.
- **An operator could create another operator.** The operator branch of
  `users.createRule` did not refuse `is_operator`. It does now, which matches
  `users.updateRule`: only a superuser or `bootstrap` grants operator status.
- **A suspended NATS identity could un-suspend itself.**
  `POST /api/me/nats-creds/rotate` did not check `nats_users.active`. A
  regenerate mints a JWT issued after the revocation cutoff, which NATS
  accepts, so the rotate button reconnected a suspended identity. The route now
  returns 403 for a suspended identity.
- **Every uploaded file is protected.** An unprotected PocketBase file URL is
  served to anyone, with no auth and no expiry. The URL was a bearer credential
  that could not be revoked and that leaked through Referer headers,
  screenshots and logs. Now a fetch needs a file token, and the collection's
  `viewRule` decides. The migration reads the live schema, so a file field that
  is added later is also protected on upgrade.
- **`maplibre-gl` 5.24.0 → 6.11.1, which closes GHSA-jrc7-96c5-q579.** The
  critical `DOM.sanitize()` bypass was fixed in 6.4.1 and never backported,
  so the v5 pin carried it with nothing to upgrade to. It was not reachable (its
  only sink, MapLibre's attribution control, is never constructed), but it was
  a critical line in every `npm audit`. `npm audit` now reports 0.

### Added

- **Generated Thing and Location codes** (ADR 0003 in platform-docs). A Thing
  or Location saved without a code gets one, `PFX-XXX-XXX` under its type's
  prefix or `XXX-XXX` without one, from an alphabet with `0 O 1 I 2 Z` removed.
  Random, so a mistyped code finds nothing where a sequential one finds the
  device next door. Installer codes are still accepted exactly as typed.
  `POST /api/org/things` no longer requires a code.
- **`prefix` on Thing Types and Location Types**: 1–4 capitals, copied into
  generated codes. Thing and Location prefixes are separate sets per
  organization.
- **The Scanner's filter accepts `{value:lower}`**, so
  `code:lower = "{value:lower}"` finds a code typed in the wrong case.
- **`path` on Locations** (ADR 0004 in platform-docs): the codes from the root
  down, `/KC/BD-3/RM-204/`, computed by the server on every save. Moving a
  location rewrites every path under it in the same transaction; a location
  cannot be moved under itself or its descendants. "Everything under BD-3" is
  one filter, `location.path ~ '/BD-3/'`. Existing locations are filled by the
  migration. The Location page shows it.
- **An inventory feed for the TSDB, in the demo** (`demo/inventory`).
  nats-auth-manager signs in as a seeded viewer (`inventory-feed@<org>.example`,
  one per demo organization), rule-router polls the list API every minute and
  republishes each record, and Telegraf writes `stone_thing_info` and
  `stone_location_info`. Dashboards join readings against them for location,
  name and type as they are now. No platform route.
- **Several series per chart, on a real time axis.** `chartConfig.series` is a
  list of `{label, path, subject?}`. The subject filter separates devices that
  publish the same payload shape. The x-axis was a list of time strings, which
  aligned series by array position. It is now a time axis, and a legend shows
  when there is more than one series. A chart without `series` draws from its
  old JSONPath, and the form converts it to a one-entry list on the next save.
- **A per-chart time window** (`chartConfig.window`, for example `30m`).
  Messages older than the window are dropped, and the window is also the
  JetStream replay window. It is optional: empty means the last N messages, as
  before.
- **A state timeline chart type.** One row per series, with equal consecutive
  values merged into one segment. Threshold rules give the colour and an
  optional label, for example `true` → "running".
- **Messages carry the time they happened.** The widget's `timestampPath` comes
  first, then the time JetStream stored the message, then the receive time. A
  JetStream replay no longer collapses onto the moment it arrived.
- **Hide system subjects on a wildcard subscription.** A console on `>` showed
  mostly the dashboard's own `$JS.API` and `_INBOX` traffic, which also pushed
  real messages out of its buffer. `dataSource.hideSystemSubjects` drops them,
  but only on a subscription whose first token is a wildcard. New console
  widgets turn it on. Saved dashboards are unchanged.
- **Suspending an organization withdraws its NATS account.** See
  **Upgrading**. Clearing `organizations.active` (operator only) removes the
  account claim, so every device, edge agent and browser in the tenant
  disconnects. This is reversible: no credential is revoked, and the same
  credentials connect again when the flag is set. It does not change Nebula,
  console sign-in or device tokens, and the form says so.
- **A photo on things and locations**, on their detail views. Click it to open
  the full image. The browser reduces the image before upload, so a phone photo
  fits under the 2 MiB limit. You add a Thing's photo when you edit the Thing,
  not when you create it.
- **JetStream storage limits per account**, 5 GiB disk and 64 MiB memory by
  default (`nats.default_limits`). Before, every organization had unlimited
  storage, so one tenant could fill a shared box.
- **The activity feed connects to the record.** Thing and Location detail
  views, and the three type forms, show when the record was created and last
  updated. Click an activity row to see its details and to open the record or
  filter the feed to that record's history.
- **Typed confirmation for deletes that you cannot undo.** Deleting a Thing,
  Location, Nebula host, Nebula network, NATS user or organization requires you
  to type its code or name. Delete moved off list rows to the detail view, in a
  Danger Zone section. Deleting a Thing does not revoke its credentials, so
  Deactivate is almost always the correct action.
- **The Locations map draws one pin per site.** A location gets a pin only when
  no ancestor has coordinates. Its rooms and floors are in the drawer. Nearby
  sites cluster.
- **Sorting on the KV bucket and stream lists.**
- **Users' avatars appear on Members, member detail and the audit log**, and
  settings has a control to remove an avatar.
- **The organization switcher shows each organization's logo.** The brand slot
  above it always shows the operator's brand.

### Changed

- **New organizations get higher connection and subscription limits**, 100 and
  5000 (were 10 and 50). The old values were less than what the console itself
  opens.
- **Pie and gauge chart types are removed.** Nothing in the UI could select
  them, and the Gauge widget exists. An imported chart with either draws as a
  line.
- **Widgets fed by JetStream show the stored time, not the arrival time.** The
  Status widget therefore reports a replayed message at its real age, and the
  Stream Table's "Received:" label is now "Time:".
- **QR labels print the organization's code, not the operator brand**, and the
  code size fits each label. The type is no longer printed.
- **The Revoke dialog describes revoke correctly.** It issues a working
  replacement credential on a new key pair. It never made the user inactive.

- **The default subject is `{thing_type_code}.{thing}`**, without
  `{location}`. A Thing Type with an empty subject prefix used to resolve to
  `{thing_type_code}.{location}.{thing}`, so moving a Thing moved every
  subject it published on. `{location}` remains available to a prefix that
  opts in. **Breaking** for any Thing Type relying on the empty default; every
  demo type sets its prefix explicitly and is unaffected.
- **Code uniqueness ignores case** on things, locations, thing_types and
  location_types. `cam-1` and `CAM-1` can no longer both exist in one
  organization. Stored case is kept, and subjects use it exactly. The
  migration refuses, naming them, if existing codes differ only by case.
- **A Thing's or Location's type is frozen once set.** A blank type may be
  set once; a wrong one is fixed by delete and recreate. The forms disable the
  type picker once a type is set, and show the code read-only when editing.
- **Demo readings carry `thing` and no location** (`demo/telegraf`). A
  `location` tag fixed at ingestion never follows a moved or corrected Thing;
  the inventory join does. The two subject parsers collapse to one, and
  `app_kind` goes with the second. **Breaking** for any saved query on the demo
  that groups readings by `location`.
- **The Thing form no longer derives the code from the name.** Left blank, the
  server generates it at save; the help text shows what one will look like for
  the selected type.
- **The v5 pin is gone because its reason had a fix.** v6 no longer inlines its
  tile-parsing worker, and after bundling it looks for a file the build never
  emitted, so the map drew only its background colour. `useLeafletMap.ts` now
  imports the worker with `?worker&url` and passes it to `setWorkerUrl()`. The
  suffix matters: the worker file imports `maplibre-gl-shared.mjs`, and a plain
  `?url` copies it as a lone asset whose import then fails inside the worker,
  just as quietly. Checked in a production build and in the dev server, in both
  styles (bright and fiord): water, roads, landuse and labels all render. With
  the call removed, the same page renders 0 features, so the check can fail.
- **Cost: the map payload goes from 285 kB to 416 kB gzipped** (272 kB for the
  main chunk, 144 kB for the worker). The worker bundle carries its own copy of
  MapLibre's shared code. It is still paid only on screens that show a map.
- **CI checks that the worker is emitted**, and now expects `maplibre-gl` 6.
  The major is still asserted even though it is no longer held back: a v7 that
  moves the worker again would fail the same way, with no error on the page.

### Fixed

- **A dashboard kept receiving the previous device after a variable change.**
  Unsubscribe used the current variable values, which had already changed, so
  it unsubscribed from the new device and left the old one running. A
  dashboard switch also left the old dashboard's subscriptions and JetStream
  consumers running. Widgets now unsubscribe from what they subscribed to.
- **A kept buffer mixed devices and doubled replays.** After a variable change
  a chart drew the old device's history and then the new device's readings as
  one series. When you came back to a dashboard, every JetStream message
  appeared twice. Both are fixed.
- **The Status widget in KV mode ignored its JSONPath**, and showed an old key
  as live after every page load.
- **The KV widget showed the read time as the update time.** It now shows when
  the value was written.
- **Saving a widget config changed valid zero and false values** to defaults:
  a slider at 0 became 50, a gauge maximum of 0 became 100, and a `false`
  switch payload became `{"state": "off"}`. A switch with a payload that is not
  valid JSON now shows an error instead of saving nothing.
- **Tables, console and stat read their buffers incorrectly.** A nanosecond
  timestamp blanked a whole table, "x ago" never updated on a quiet stream,
  the stream table ordered by arrival, the paused "missed" count read 0 once
  the buffer was full, and the stat card never showed a trend on a new card.
- **Text, stat and gauge show "—" for no data**, not "undefined", "NaN" or
  "0.00". Threshold rules with `>`, `>=`, `<` and `<=` compare numbers only.
  Before, `> 40` matched every word.
- **New charts hold 200 messages**, not 10.
- **The camera stayed on after the scanner closed** if it closed while the
  browser was asking for camera permission.
- **A map widget removed while it loaded** left a map and a WebGL context
  running.
- **The Publisher's `{org}` is the organization's code**, not its name. An
  organization with no code leaves `{org}` as is.
- **The organization detail page showed wrong counts.** The member and thing
  counts used the reader's organization, not the one on screen, so Things read
  0 for every other organization. They are removed. Two "Provision" buttons
  that every caller was refused are replaced with text that says who can act.
- **The Nebula certificate warning named the wrong window** for the CA, which
  is warned at 90 days, not 30.
- **Org-scoped reads on things and locations used no index**, so every list
  scanned every tenant. New indexes fix this.
- **Mobile and list layout.** Touch targets of at least 44px on card actions,
  the pager and the Thing connectivity controls. Modal button rows wrap instead of hiding a
  button off the left edge. Long names and locations take the full card row.
  Badges grow to fit their text. Descriptions are under the name on every
  list. Column widths no longer give the most space to the column with the
  least content. Search placeholders list every field the search matches.
- **The KV key browser** is a grid, so keys no longer wrap on a phone or on a
  desktop.
- **The location detail view** uses the shared pager.
- **A test that read a `.vue` file could not pass on a Windows checkout**, and
  a leaf-visibility test failed when the leaf answered before the hub.

## [0.8.0] - 2026-09-19

**A tenant can finally see who changed what.** `activity` is a new org-scoped
feed at `/activity` — actor, action, record, timestamp — readable by every role
in an organization. It is not the audit log, and the difference is the point:
`audit_logs` stays operator-only and carries full record snapshots, while this
carries none at all.

**It also fixes a regression that made 0.7.0 uninstallable from scratch.**
`bootstrap` died partway through on a fresh database. Existing deployments were
never affected — but if you tried 0.7.0 as a first install, this is the release
that works. See **Fixed**.

### Fixed

- **`bootstrap` could not complete on a fresh 0.7.0 install.** Tightening
  `hooks/relation_tenancy.go` in 0.7.0 so that moving a record between
  organizations re-checks the relations it keeps had a consequence nothing
  caught: adopting the pre-seeded `$SYS` records is exactly such a move, from
  blank to the System org. The NATS user was linked while its role was still
  unlinked, so the check compared a user now in the System org against a role
  that was still blank and refused it — `bootstrap` died with *"the role_id
  field must reference a record in the same organization"*, leaving an install
  with no NATS identity and no operator context.

  The guard was right; the order was wrong. Link what is pointed AT before what
  points at it: account, then role, then user.

  **Existing deployments were unaffected** — `linkSingleton` short-circuits on
  records that are already linked, so no re-check happens on an upgrade. Only a
  first-time `bootstrap` against 0.7.0 hit it.

  Nothing caught it because nothing ran the command: the Go suite never invokes
  `bootstrap`, and `scripts/test-authz.sh` stands its server up with
  `superuser upsert` + `migrate up` + `serve`. There is now a test.

### Added

- **A tenant activity feed.** `activity` answers "who on my team changed this
  device, and when" — org-scoped, readable by every role, and surfaced at
  `/activity` in the console. It records the actor, the action, the record and
  a snapshot of both labels. It records **no values at all**.

  It is deliberately not `audit_logs`, which stays operator-only. That is the
  forensic trail: full before/after snapshots, no organization column, and a
  read on it inherits the exposure of every collection in
  `auditSnapshotCollections` at once.

  **The invariant is that an entry is visible to exactly those who could read
  the record it describes.** A flat collection that mirrors other collections
  inherits none of their scoping, which is what `audit_logs` taught the hard
  way in 0.7.0. So the feed covers only the five tenant collections whose own
  reads are org-scoped with no role branch — things, locations, and the three
  type collections — and not memberships, invites, NATS roles or Nebula
  networks, whose reads stop at owner/admin. Adding to that list is an
  authorization change, and a test reads `schema.json` to say so.

  The feed is append-only by construction: all three write rules are nil, so
  nothing can forge or rewrite it through the API, and `actor` is a plain id
  rather than a relation so that deleting a user does not quietly rewrite every
  line that mentions them.

  Deliberately absent, each because it was drafted and cut for being more
  machinery than the feature earns: a changed-field list (pb-audit already
  computes one for these same writes), a retention cron (the row count is now a
  metric — measure first), and a transaction dance for the batch API (disabled
  by default; the cost if enabled is one phantom row in an observation log).

## [0.7.0] - 2026-09-19

**`audit_logs` was holding every credential this platform ever minted, in
plaintext.** Not a suspicion — creating one NATS identity wrote the full
`.creds` file, NKEY seed included, into two audit rows. This release closes
that, and the fix needs one manual step on any existing deployment (see
**Upgrading**).

The cause is two correct decisions meeting. pb-audit snapshotted
`Record.PublicExport()` into `before_changes`/`after_changes` — every field a
collection does not mark `hidden` — and this platform deliberately does not
hide `nats_users.creds_file` or `nebula_hosts.config_yaml`, because the
identity that owns them has to read them back, and **row scoping** is what
decides who sees which row. That reasoning is right for `nats_users`. It does
not transfer to `audit_logs`, which has no row scoping at all: one flat
collection holding a copy of every record. So a value protected by scoping was
not protected once it landed there — outside at-rest encryption, which covers
the `seed`/`private_key` columns rather than the credential files derived from
them, and never expiring, retention being off by default. It also outlived
rotation: the credential replaced *because* it leaked stayed in
`before_changes`.

Audit rows now record **`changed_fields`** — the names of the fields that
moved — and keep full values only for the eleven collections whose diffs a
human actually reads. "user X updated nats_users/abc123, fields: [creds_file,
jwt]" answers who, what and when without being the credential.

Also here: a cross-tenant relation could be created by moving a record's
`organization` rather than its relations, and a failure to provision an
organization's NATS account or Nebula CA was reported to nobody.

### Upgrading

**Existing audit rows still hold the credentials.** The migration adds the new
column and changes what is written from here on; it deliberately does not
delete anything. That is the audit trail, and clearing it is a decision with a
backup attached rather than something that should happen silently on deploy.

Either set `audit.retention` in `config.yaml` and let the rows age out, or,
once you have a backup and have decided the trail can lose those values:

```sql
UPDATE audit_logs SET before_changes = NULL, after_changes = NULL
 WHERE collection_name IN ('nats_users','nebula_hosts','nats_accounts',
                           'nebula_ca','invites');
```

Rotating afterwards is worth considering for anything in there. The NATS side
is cheap and central (`regenerate`, and the account JWT's revocation cutoff is
permanent). The Nebula side is not: there is no CRL, so an old `config_yaml`
holds a live host key until its certificate expires or its fingerprint reaches
every peer's `pki.blocklist`.

One behaviour change worth knowing before deploy: **creating an organization
now fails loudly if its NATS account or Nebula CA cannot be provisioned**,
where it previously returned success. If your deployment has been quietly
producing half-provisioned organizations, this is where you find out.

### Security

- **Audit snapshots no longer carry credentials.** As above. The collections
  that keep full values are listed in `auditSnapshotCollections` (`main.go`)
  and guarded by `audit_snapshots_test.go`, which reads `schema.json` and fails
  if a listed collection has an unhidden credential-bearing field — adding
  `nats_users` to that list would restore the archive in one line, with no
  visible symptom, so the guard is a test rather than a comment.

  `nats_roles` **is** on the list, deliberately: it holds the
  publish/subscribe permission templates, so its diff records someone changing
  what an identity may do on the bus, and it carries no secret.

- **A record could take its relations into another tenant.**
  `hooks/relation_tenancy.go` refuses a relation pointing into another
  organization's records, and skipped ids that had not changed on the grounds
  that they were checked once. That premise fails when the record's *own*
  `organization` moves: everything it keeps was checked against the
  organization it used to have. A `nats_users` row could be moved from org A to
  org B while keeping org A's `account_id`, and pb-nats signs the user JWT with
  whatever `account_id` names.

  Not reachable through the record API — every org-scoped update rule freezes
  `organization` — and reachable through exactly the two paths that guard binds
  model hooks to cover: a superuser editing in the PocketBase dashboard, and a
  route writing with `app.Save()`.

### Fixed

- **Organization provisioning failed silently.** A missing collection was
  skipped by an `if err == nil` with no else, and a failed save was a log line.
  Creating an organization whose NATS account could not be written returned
  success, and what you got was a tenant that can never issue a device
  credential — first noticed as a device that cannot connect, later, for no
  stated reason.

  Failures now reach the caller. The work still runs before `e.Next()` and only
  the error is deferred until after it: returning early would skip the handlers
  bound later and cost the owner their membership row, which is worse than the
  bug. Provisioning is also create-if-missing and bound to update as well as
  create, so **re-saving the organization retries it** — an error with no
  remedy is not a fix.

### Changed

- **pb-audit v0.1.0 → v0.2.1.** Adds `changed_fields`, makes value snapshots
  opt-in per collection, gives `update` success events a real before state (so
  a programmatic `app.Save()` produces a diff rather than only confirming a
  commit), and creates the audit collection with nil API rules instead of
  `@request.auth.type = 'admin'` — PocketBase v0.22 syntax that predates
  `_superusers`. That last one does not affect this platform, which defines
  `audit_logs` in its own `schema.json`.

- `audit_logs` gains a `changed_fields` column
  (`schema_update_audit_changed_fields.go`). Auth events do not carry one:
  there is no before state to compare.

- The "has `schema.json` been imported" check is now one list and one walk
  (`hooks/schema_fields.go`), shared by `bootstrap` and the `schema` readiness
  check. Both carried their own copy of an identical field list, which is the
  parallel-list failure this codebase has paid for before.

### Removed

- `internal/demoseed`'s unused `stamp` helper — the one genuinely unreachable
  function in the tree.

## [0.6.0] - 2026-09-17

**An edge site is a Thing.** The `leaf_nodes` collection, the `leaf-sync`
binary and the config mirror are gone, and the edge agent now lives in its own
repository at
[stone-age-io/agent](https://github.com/stone-age-io/agent). A site that runs a
NATS leaf node is an ordinary Thing whose agent bootstraps from one new route,
`GET /api/me/leaf-config`. That removed about 5,900 lines net and, more to the
point, removed the reason an edge identity needed read grants spread across the
inventory.

**This release is breaking twice, and both halves have an order.** Stand each
site's agent up against its Thing *before* upgrading the Control Plane — an
older `leaf-sync` keeps running on its generated `nats-leaf.conf` afterwards
but can no longer log in or re-fetch anything. And
`POST /api/tenancy/accept-invite` is now `POST /api/org/invites/accept`, which
matters to anything driving invitations outside the console.

The migration deliberately leaves each dropped leaf node's `nats_users` and
`nebula_hosts` rows **working**, and lists them on the way past. Those are live
credentials at real sites, and a migration that runs on deploy is not where a
fleet gets taken off the bus. Deactivate them from the console once each site
is running against its Thing — deactivate rather than delete, since revoking a
Nebula certificate needs the certificate in the database to fingerprint it.

Also here: pb-tenancy is absorbed into the platform, the invitation email is
editable in `/_` and six invitation bugs behind it are fixed, and a widget-form
validator that had been rejecting every NATS system subject — `$SYS.*`,
`$JS.API.*`, `$KV.*` — is corrected.

### Added

- **`GET /api/me/leaf-config`** — everything an agent needs to stand up a NATS
  leaf server, in ten named fields (`code`, `domain`, `creds`, `account_jwt`,
  `account_pub`, `operator_jwt`, `sys_account_jwt`, `sys_account_pub`,
  `hub_leaf_url`, `hub_domain`). Bound to `things` and taking no record id: the
  target is the caller's own authenticated record, like
  `POST /api/me/nats-creds/rotate`.

  There is deliberately no marker, flag or capability check on it. Everything it
  serves is either public trust material — the operator, account and `$SYS`
  account JWTs, which every server in the network validates anyway — or the
  caller's own credential, which it must already hold to connect at all. A Thing
  that will never run a leaf node can call it and learns nothing it could not
  already read. A gate would have been a permission over data that is not
  secret, and it would have needed a marker field to gate on.

  The JetStream domain is **computed from the Thing's code**, not stored. Two
  new config keys feed it: `nats.leaf_url` (where an edge box's leaf remote
  dials this hub — startup rejects anything not beginning `nats-leaf://` or
  `tls://`) and `nats.jetstream_domain` (this hub's own domain, default
  `hub`). Neither is derived from `nats.server_url`, for the same reason
  `nats.websocket_urls` is not: what this process dials says nothing about what
  an edge box can reach.

- **Site connectivity is a dashboard recipe.** Point a Publisher or Button
  widget at `$SYS.REQ.ACCOUNT.PING.CONNZ` with a `{}` payload: the reply lists
  this organization's leaf connections, each named by the leaf server's
  `server_name`, which the agent sets to the Thing's `code`. Both widgets
  already do request/reply against a free-text subject, so this needs no
  platform code and the operator can aim the same widget at `SUBSZ` or `JSZ`.
  The `console-readonly` demo role allow-lists `$SYS.REQ.ACCOUNT.PING.>` for it.

  A built-in badge on every Thing's detail page was written and then removed
  before release. Nothing in the schema marks which Things are gateways —
  `thing_types` has no such field, and "gateway" is a naming convention a tenant
  chooses — so the badge could not be gated, rendered on every device, and had
  to state "no leaf node attached" neutrally about temperature probes because it
  could not tell them from a site that was down. It also polled a whole
  account's connection list every 15 seconds to do it. A widget asks once, when
  someone wants to know. If a *board* of site status is wanted later, the thing
  to build is a `request` entry in `DataSourceType` so display widgets can poll,
  not a bespoke view.

  One caveat for a clustered hub: the widgets use `request()`, which takes the
  first reply, while CONNZ is answered by every server holding connections for
  the account. On the single-binary hub this platform ships, one reply is the
  complete answer.

- **The invitation email is editable in `/_`.** A new superuser-only
  `email_templates` collection holds the subject and body of every mail the
  platform composes for itself, rendered with `html/template` against the
  built-in copy as a fallback. Previously the invitation was a Go `const` in
  pb-tenancy, so changing one word of it meant editing a library, tagging it,
  `go get`, rebuild, redeploy.

  PocketBase's own editable templates are a closed set of five, all record flows
  on an auth collection, with no mechanism for registering a sixth — which is why
  anything the platform composes itself had nowhere to live but Go. Rows are
  seeded on first serve from the compiled-in values and never overwritten after
  that, so an operator's edit survives every upgrade; deactivating or breaking a
  row falls back to the built-in and logs it. The body is an HTML *fragment* —
  the document shell is added at send time, so `/_`'s rich-text editor is not
  fighting a `<!DOCTYPE>` it intends to strip.

### Changed

- **No demo role ships a `$SYS` publish deny any more, and adding one back is a
  regression.** `console-app` carried `$SYS.>` and `console-readonly` carried
  `$SYS.REQ.SERVER.>`; both are gone from `internal/demoseed/contract.go`.

  The operator-wide endpoints are served inside the `$SYS` **account**, and an
  account is a closed subject namespace — so a tenant publishing
  `$SYS.REQ.SERVER.PING.LEAFZ` reaches no responder whatever its permissions
  say. The new `TestTenantCannotReachServerEndpoints` proves it with a
  credential carrying no deny list at all. A deny therefore restated the account
  boundary somewhere strictly weaker, while carrying a real hazard to do it: in
  NATS a publish DENY beats a publish ALLOW, so the `$SYS.>` form silently kills
  the account-scoped endpoints a console session legitimately needs, and adding
  an allow beside it does not help. The symptom is a bare request timeout with
  the real reason arriving asynchronously on the connection's error handler.
  Allow-list the account endpoints; write no deny.
  `TestDenyingAllOfSysBlocksAccountMonitoring` pins all four shapes.

- **pb-tenancy absorbed into the platform.** `organizations`, `memberships` and
  `invites` are platform code now (`hooks/org_membership.go`,
  `hooks/invites.go`); the dependency is gone from `go.mod` and from
  `--version`.

  Only half the library ever ran here. `schema.json` has owned those three
  collections and every one of their API rules since the initial import, so
  `createCollections` and `setAPIRules` were dead code on this deployment — and
  the rules they would have written had long since diverged (organization
  creation is operator-only here, not "any authenticated user"), as had the
  roles, which gained `viewer` and `dashboard`. What came back in-tree is the
  half that did run: owner membership, the invitation lifecycle, and the accept
  endpoint.

- **`POST /api/tenancy/accept-invite` is now `POST /api/org/invites/accept`,**
  matching `/api/org/things`. The old path named a library that no longer
  exists. Invitation links already in someone's inbox are unaffected — they point
  at the console route `/accept-invite`, which posts to the API, not at the API
  directly.

- **`tenancy.log_to_console` is gone.** The one thing it did on this deployment
  was silence invitation-email failures. They go through the application logger
  unconditionally. An existing `config.yaml` carrying the key is unaffected;
  viper ignores it.

- **Resending an invitation always sent a dead link.** The console only offers
  Resend once an invitation has *expired* — `InvitationsView.vue` disables the
  button otherwise — and pb-tenancy's resend hook re-sent the mail without
  touching the token or the expiry. So every Resend mailed the link that had
  already lapsed, and redeeming it returned 410 and deleted the invitation.
  Resend now mints a fresh token and a fresh expiry before it mails anything,
  post-commit, so the link is durable before it is sent.

- **A failed invitation email produced no output anywhere.** The send error was
  swallowed behind the library's `LogToConsole` flag, which `config.yaml` set to
  `false`. The invite row was created, the console listed it as pending, and
  nothing had gone wrong as far as anyone could see. Failures are now logged at
  ERROR with the invite id, address and organization.

- **An invitation created outside a REST request got no token and no expiry.**
  Token and expiry were set on `OnRecordCreateRequest`, which fires for REST
  calls only — so an invitation written by a seed, a migration or a test landed
  with a blank token and a zero expiry, which the accept endpoint reads as
  expired and deletes. They are set on `OnRecordCreate` now. Same trap as the
  pb-nats trigger fields already documented in CLAUDE.md: if it has to happen on
  every path, it belongs on the model hook.

- **A hook bound after `app.Bootstrap()` on the `organizations`
  AfterCreateSuccess chain never ran.** pb-tenancy's handler returned without
  `e.Next()`, terminating the chain, and because it registered from inside its
  own `OnBootstrap` callback it was always last — so nothing downstream noticed.
  Anything binding later got silence: no handler, no error, no log.
  `RegisterManagedOrgExports` on an already-bootstrapped test app provisioned
  nothing. Guarded now by `TestOrgCreateDoesNotTerminateTheHookChain`, which
  binds on the bootstrapped app the harness hands out.

- **The invitation email interpolated a user-settable display name into HTML
  unescaped.** The template was parsed with `text/template`, not
  `html/template`, and `InviterName` comes from `users.name`.

- **The invitation link never carried the invitee's address.**
  `AcceptInviteView` reads an `email` query parameter to prefill the
  registration form an invitee without an account has to fill in first, and the
  template sent only the token — so that field was always blank and every
  invitee retyped an address the system already knew. Tokens are also unpadded
  base64url now, so they survive a query string without escaping.

- **New-device login alerts are off for `things`** (and, while it still existed
  in this release, `leaf_nodes`). Both are auth collections whose addresses are
  synthetic and undeliverable by
  construction — `hooks/thing_routes.go` mints `<code>@<org>.thing.local` so the
  `(organization, code)` join key has somewhere to live, not so anyone can be
  written to. The send is *blocking*: `apis/record_helpers.go` waits on it with a
  15-second timer before returning the auth response. With no SMTP configured
  PocketBase falls back to `mailer.Sendmail{}` and the runtime image has no
  sendmail binary, so every device auth from an unseen origin paid that wait.
  The fingerprint is `MD5(ip + user-agent)` and `maxAuthOrigins` is 5, so a
  device on a changing address kept regenerating origins and kept paying. Left
  enabled on `users` and `_superusers`, who are people with real addresses and
  can act on the alert.

### Fixed

- **Widget subject validation rejected every NATS system subject.**
  `validateSubject` carried a character allowlist with no `$`, so a Publisher or
  Button widget refused `$SYS.REQ.ACCOUNT.PING.CONNZ` — the site-connectivity
  recipe documented one release earlier — along with every JetStream
  (`$JS.API.*`) and KV (`$KV.*`) subject. All three are subjects a console
  session is explicitly allow-listed to publish to, so the form was refusing
  input the server would have accepted, and the message blamed the operator's
  characters rather than the rule.

  The allowlist is gone rather than extended by one character: it was a
  deny-list in the other costume, a guess at NATS's character set that could
  only fail silently and permanently. The validator now checks what NATS
  actually enforces — non-empty, no whitespace, no control characters, no empty
  tokens, `>` last and `*` alone in its token — and invents nothing else.

- **KV key validation had the opposite defect** and is corrected in the same
  pass. It named five forbidden characters and let everything else through, so
  `$`, `:`, `#` and `@` passed the form and were then refused by `@nats-io/kv`
  at write time, with the error arriving far from the field that caused it. It
  now mirrors the client's own rule (`/^[-/=.\w]+$/`, no leading or trailing
  dot). Wildcards stay rejected: every caller writes a concrete key, and the KV
  watcher builds its own filter internally.

  New `ui/src/composables/useValidation.spec.ts` — 49 cases, the file's first
  tests. Verified by reverting: reinstating the old allowlist fails nine of
  them, including all five system subjects.

- **The CA's 90-day expiry warning now reaches the console, which is the only
  surface that reaches anyone who can act on it.** 0.5.0 split the warning
  windows — 30 days for a renewable host certificate, 90 for a CA that can only
  be rotated — but did it in `hooks/cert_expiry.go` alone. The console kept one
  constant, so `NebulaCADetailView` badged a CA at 30 days and
  `CaRotationPanel` did not go urgent until then either.

  That is worse than an inconsistency between two screens. A Nebula CA belongs
  to a **tenant organization**, and only its owners and admins may rotate one
  (`POST /api/org/nebula-ca/rotate`) — deliberately, because the wait in the
  middle of a rotation belongs to whoever operates the devices. The 90-day
  window existed only on `/api/ready` and `/metrics`, which are the platform
  operator's surfaces, and the operator cannot rotate a tenant's CA. So the
  longer warning was delivered exclusively to the party unable to use it, while
  the party who could got 30 days — less than the procedure needs.

  `ui/src/utils/expiry.ts` gains `CA_EXPIRY_WARNING_DAYS` (90) beside
  `EXPIRY_WARNING_DAYS` (30), and `expiryState`/`expiryLabel` take the window as
  their second argument. New `ui/src/utils/expiry.spec.ts` covers both windows
  and fails if they are ever collapsed back into one constant — the first tests
  this module has had.

### Removed

- **`leaf_nodes`, `leaf-sync`, and the collection mirror.** An edge site is a
  Thing now. The `leaf_nodes` auth collection is dropped
  (`migrations/schema_update_drop_leaf_nodes.go`), along with `cmd/leaf-sync/`,
  `internal/leafsync/`, `hooks/leaf_node_provisioning.go`,
  `hooks/leaf_node_routes.go` (`GET /api/leaf/bootstrap` and its superseded
  `/api/leaf/operator-jwt` alias), the console's Leaf Nodes screens, and the
  `leaf-sync` release archive.

  **This is a breaking change and it has an order.** Stand each site's agent up
  against its Thing first — install
  [stone-age-io/agent](https://github.com/stone-age-io/agent), point it at the
  platform, run `agent -leaf-config` — and only then upgrade the Control Plane.
  An older `leaf-sync` keeps running afterwards against its already-generated
  `nats-leaf.conf`, but it can no longer log in or re-fetch anything.

  Three things went and each for its own reason:

  - **The mirror.** `leaf-sync` copied an organization's config collections
    into the edge's local JetStream KV so devices could read them offline.
    Nothing consumed the mirrored rows — no rule-router rule, no firmware — so
    it was moving data nobody asked for, and it was the reason a leaf node
    needed read grants spread across the inventory.
  - **The collection.** With the mirror gone, a leaf node was a Thing with a
    `domain` column and one server-provisioned NATS user. `thing_types` already
    says whether a device is a gateway, so the split was a second way to state
    something the schema stated once, and the `domain` column was a second copy
    of the code that could disagree with it.
  - **`leaf_status`.** The heartbeat bucket is gone and nothing replaced it on
    the platform side. A heartbeat travels over the very link whose failure it
    is meant to report, so a missing beat could not tell "edge box down" from
    "WAN down" from "agent crashed" — and the Control Plane could never read one
    anyway, holding the operator and `$SYS` and no credential inside any
    tenant's account. The hub always knows which leaves it is holding, so the
    console asks it.

  **Credentials are left working on purpose.** A leaf node's `nats_users` and
  `nebula_hosts` rows are non-cascade, so they survive the collection and stay
  live; the migration lists them rather than revoking them, because a migration
  that runs on deploy is not the place to take a fleet off the bus. Deactivate
  each from the console once its site is running against a Thing — and
  deactivate rather than delete, since revoking a Nebula certificate needs the
  certificate still in the database to fingerprint it.

  `stone_age_records{collection="leaf_nodes"}` and
  `stone_age_inactive_records{collection="leaf_nodes"}` are gone with it. The
  `leaf-sync` binary is no longer built or released from this repo; the agent
  releases on its own tags.

## [0.5.1] - 2026-09-13

One layout fix, shipped on its own because it is on the first screen of the two
most-used sections and it is worse on a phone than it sounds: the primary action
was off the edge of the viewport, not merely cramped.

Nothing else changed. No schema migration, no dependency bump, no API surface —
upgrading from 0.5.0 is replacing the binary or the image.

### Fixed

- **The New button on the Things and Locations lists overflowed the screen on
  mobile.** DaisyUI's `.btn` carries `flex-shrink: 0`, and the New button was
  `w-full sm:w-auto` — correct while it was the only thing in that flex row,
  wrong the moment the Labels button joined it in 0.5.0. It asked for 100% of a
  row it was now sharing, neither button could give any back, and the primary
  action rendered past the right edge of the viewport.

  Both are now `flex-1 sm:flex-initial`, which restores shrink over DaisyUI's
  zero and splits the row evenly. That is the idiom the Thing and Location
  DETAIL views already used for their action rows, added in the same commit
  that introduced these buttons — the list views simply kept the older
  single-button `w-full`. Reused rather than writing a second responsive
  pattern for the same problem two files away.

  Sixteen other views have a lone `btn ... w-full sm:w-auto` and are fine: one
  button owning its row is what that class pair is for. The bug is not the
  class, it is the class surviving the arrival of a sibling — which nothing
  here can catch, since `vue-tsc && vite build` has no opinion about layout
  and there is no visual test.

## [0.5.0] - 2026-09-13

Tenancy enforcement, and the discovery that the review question was wrong. Every
inventory read rule scoped on `organization = @request.auth.current_organization`,
both sides are TEXT columns whose zero value is the empty string, and in
PocketBase an empty string equals an empty string — so a record with a blank
organization was readable by any caller whose own context was blank. No role was
bypassed and no rule was mis-written; two sentinels compared equal. Both halves
were ordinary product states an owner could reach in two clicks. The question to
ask of a rule is not "does this name the right roles" but "what does this do when
both sides are the zero value".

The platform also learned to report on itself. `GET /api/ready` and `GET /metrics`
on the Control Plane, `/ready` and `/metrics` on `leaf-sync`, with one rule
behind every check: it must be answerable first-hand by the process running it.
That is the NATS account boundary restated, and it is why there are no per-org
labels and no platform credential inside a tenant's account. Nebula certificate
expiry is the one exception, and it earns it — those are certificates this
process signed itself and stores.

Nebula caught up with pb-nebula v0.3: CA rotation is a three-step route the
tenant owns, the `/32` certificate defect has an audit and a per-host re-issue,
and decommissioning finally closes the overlay door as well as the console and
NATS ones. It had been closing two of three.

And the console got a test runner, which it did not have. 179 tests over the pure
logic `vue-tsc && vite build` stays green while it breaks.

**Upgrading an existing database.** `migrate up` handles all of it, but four
changes are visible afterwards:

- **Orphaned records stop being readable through the API.** Anything left at a
  blank `organization` by an organization deleted under a previous version —
  things, locations, types, leaf nodes, `nats_accounts`, `nebula_ca` — no longer
  matches any tenant read rule. The rows are still there and a superuser still
  sees them in `/_/`. That is the fix working, but it means a console that could
  list those records before will not afterwards.
- **`message_schemas` is dropped**, along with `thing_type_operations.schema`
  and the dead `capabilities` / `nats_role` fields on `thing_types`. The
  migration also prunes `message_schemas` out of any leaf node's
  `synced_collections`, since the edge never synced it and a badge naming a
  collection that no longer exists tells the operator something untrue.
- **`leaf-sync` opens a loopback listener it did not open before.**
  `observability.addr` now defaults to `127.0.0.1:9100` instead of empty. Set it
  back to `""` to switch it off. The Control Plane's `/api/ready` and `/metrics`
  are routes on the existing server and open no new port — but `/metrics` is
  open by default there, so put `metrics.token` or a proxy in front of it if the
  server is exposed.
- **A `nebula_hosts` record created without an `active` field now lands ACTIVE**
  (pb-nebula v0.2.0+). A host born inactive is one every peer blocklists at
  birth. Anything creating hosts through the API and relying on the old default
  should set the field explicitly.

### Security

- **`locations.floorplan` is restricted to image mime types.** It was the only
  upload field on the platform with an empty `mimeTypes` list, so it accepted
  any file at all. The exposure was the thumbnail rather than the upload:
  PocketBase allows `?thumb=100x100` on any file field regardless of that
  field's own `thumbs` list (`defaultThumbSizes` is checked before
  `fileField.Thumbs` in `apis/file.go`), so `"thumbs": []` never meant "no
  thumb can be generated", and a thumb request runs the stored bytes through
  `imaging.Decode` + `Resize`. `disintegration/imaging` registers
  `golang.org/x/image/tiff` and panics on a crafted TIFF (CVE-2023-36308); it
  is unmaintained, v1.6.2 is the last release, and there is no patched version
  to upgrade to, so narrowing what reaches the decoder is the only lever
  available.

  Rated Low upstream and hardening rather than a fix here: the panic is
  recovered by `net/http` so the process survives, and the caller has to be an
  authenticated member of the organization requesting a thumb of a file they
  uploaded themselves. Existing files are unaffected — `mimeTypes` is validated
  on upload, not on read.

- **Documented why the `maplibre-gl` v5 pin does not carry
  GHSA-jrc7-96c5-q579.** The advisory is critical, its range covers every
  published 5.x, and the fix landed only in 6.4.1 — a line this repo holds back
  for the worker-splitting reason in CLAUDE.md, so there is nothing to upgrade
  to. The vulnerable `DOM.sanitize()` has exactly one sink, MapLibre's own
  attribution control, and that control is never constructed:
  `@maplibre/maplibre-gl-leaflet` hardcodes `attributionControl: false` when it
  builds the `maplibregl.Map`, `useLeafletMap.ts` passes the same, and it is
  the app's only MapLibre instance. The credit on screen is Leaflet's control,
  fed by a constant.

  No code changed. What changed is that `attributionControl: false` now says it
  is a security setting, because flipping it to render the OpenFreeMap credit
  through MapLibre would reintroduce a critical XSS with nothing to catch it.
  The comment also records the larger hazard: the Leaflet binding lifts a
  style's source `attribution` into Leaflet's attribution control, which
  assigns to `innerHTML` unsanitized, so making `STYLE_URLS` configurable would
  open a path upgrading maplibre does not close.

- **A blank organization no longer matches a blank organization context.** Every
  inventory read rule scoped on `organization = @request.auth.current_organization`.
  Both sides are TEXT columns whose zero value is the empty string, and in
  PocketBase an empty string equals an empty string — so a record with a blank
  `organization` was readable by any authenticated caller whose own context was
  also blank. No role check was bypassed and no rule was mis-written; two
  sentinels compared equal.

  Both halves were reachable through ordinary use. `organizations.deleteRule`
  permitted `owner = @request.auth.id`, and 16 of the 18 relations pointing at
  `organizations` are non-cascade *and* non-required — PocketBase blanks those
  rather than deleting the rows — so an owner deleting their organization
  orphaned every thing, location, type, leaf node, `nats_account` and
  `nebula_ca` at `organization = ''`. On the other side,
  `hooks/membership_lifecycle.go` blanks `current_organization` deliberately
  when a membership is removed, and it is also the default for a freshly
  registered invitee before acceptance. Chained, a deleted tenant's whole
  inventory, its NATS account record and its Nebula CA certificate became
  readable by a user sitting in the blank-context state in any other tenant.

  Signed credentials were never exposed: `nats_users` and `nebula_hosts` require
  a correlated membership with an owner/admin role, and `memberships.organization`
  is required and cascade so it can never be blank. That is the row-scoping
  design holding.

  The eight affected read rules now require a non-blank context **and** a
  correlated membership in the organization being claimed — the same clause
  every *write* rule already carried, which is why only the reads were exposed.
  The `leaf_nodes` branches needed the identical treatment on
  `@request.auth.organization`, which an organization delete blanks for the same
  reason: a leaf node whose organization was deleted would otherwise have
  matched every orphaned record on the platform. Reads remain org-scoped rather
  than role-scoped, which is deliberate and unchanged.

- **`current_organization` is no longer settable at registration.**
  `users.updateRule` froze the field to organizations the caller holds a
  membership in; `users.createRule` did not mention it, so an invited registrant
  could name any organization id at signup and then read that tenant's
  inventory, because the read rules scope on exactly that field. The anonymous
  create branch cannot check membership even in principle, so it now refuses the
  field; `accept-invite` fills it in from the invite once the account exists.

- **Deleting an organization is a platform-operator action.** It was available to
  the organization's owner, which is what manufactured the orphaned records
  above. Every console route that touches this collection was already
  operator-gated, so nothing regresses.


### Fixed

- **The inventory-fields builder silently stripped every field's `title`.**
  `title` is the human label — it is what turns `dock_doors` into "Dock doors"
  on the form a member fills in, and both `JsonSchemaForm` and
  `MetadataEditor`'s read-only view render it. `schemaFields.ts` never had a
  `title` on its internal `Field`, so `schemaToFields` did not read the
  keyword and `fieldsToSchema` did not write it back. Opening a thing type or
  location type on the Form tab and changing anything at all rewrote the schema
  without it.

  There was no warning, because `isFormCompatible` — which decides the "switch
  to JSON view" banner — knows about `$ref` and the combinators and nothing
  about which keywords survive the round trip. Every type in the demo seed uses
  `title` on every property and none uses `description`, so the first edit to a
  seeded type reverted its whole form to raw key names. The builder now has a
  Title input beside Name, and `schemaFields.spec.ts` asserts the round trip
  against a copy of the seeded `warehouse` fixture.

- **A schema built in the form could not be reopened in the form.** The builder's
  nesting cap was enforced in two places that disagreed by exactly one level:
  `isFormCompatible` accepted four levels of nested properties, while
  `SchemaFieldEditor`'s `depth < maxDepth` let you author five. Nest five deep,
  save, reload, and the Form tab refused its own output with "nesting deeper
  than 4 levels. Switch to JSON view." (Arrays were inconsistent with objects on
  top of that — `isPropCompatible` charged array-of-object an extra level that
  the editor did not.)

  The cap is gone rather than corrected. Everything else that predicate rejects
  is a fact about what the builder can *represent* — there is no form equivalent
  of `$ref` or `anyOf` — whereas a depth limit is a rendering preference, and
  mixing the two kinds of judgement in one function is what produced the
  off-by-one. The recursion terminates on the data either way, and nothing in
  the product nests past one level.

- **A numeric `enum` stored its selection as a string.** The enum `<select>` in
  `JsonSchemaForm` emitted `event.target.value` verbatim, which is always a
  string, while the builder happily authors `{"type": "integer", "enum": [1, 2,
  3]}`. Picking `3` wrote `"3"` into `metadata`. That document is read back off
  the bus by firmware and rule-router, so this was a type mismatch at the far end
  of the wire rather than a display bug. It now casts by the declared type, the
  same way the free-text input already did.

- **A `number` field blocked the form it was on.** `JsonSchemaForm`'s numeric
  input set no `step`, and `<input type="number">` defaults to `step=1` — so a
  schema-declared `number` rejected `20.5` as invalid and the surrounding thing
  or location form would not submit. `MetadataEditor`'s free-form number row
  already carried `step="any"` for this reason. The schema-driven one now sets
  `any` for `number` and `1` for `integer`, and passes `minimum`/`maximum`
  through as `min`/`max` — the builder had been authoring bounds that nothing
  enforced.

- **"Infer from sample" could hand back a schema the form then refused.** A
  `null` in the pasted sample inferred `{"type": "null"}`, which is not a type
  the builder has, so the incompatible banner appeared in the same click that
  toasted "review before saving". A null in a sample means "this key exists and
  was empty when I looked", not "this key may only ever be null", so it now
  infers `string`. A mixed-type array still yields `anyOf` and still trips the
  banner; that one is genuinely outside what the form can express.

- **The host detail view's "Regenerate Certificate" button did nothing, and said
  it had.** It sent `{ regenerate: true }`. There is no `regenerate` field on
  `nebula_hosts` and there never has been; PocketBase drops unknown keys from an
  update body without complaint, so the request returned 200, the console
  toasted "Certificate regenerated", and the certificate on screen afterwards was
  the same certificate. It now sends `renew`, pb-nebula's actual action field.

- **A CA now gets 90 days' warning rather than 30.** `certExpiryWindow` was
  shared between host certificates and the CA. A host certificate is renewable —
  pb-nebula re-issues one automatically — so 30 days is ample. A CA cannot be
  renewed at all: the only remedy is rotation, and rotation needs long enough in
  the middle for every host to fetch a config nobody told it to fetch. Nebula's
  own guide asks you to begin two to three months out. Thirty days' notice on a
  CA is notice that the remedy no longer fits. pb-nebula warns at 90 too, but on
  a log line this deployment never sees, because `nebula.log_to_console` is
  false here.

- **`ConfirmDialog` is now an actual dialog.** It is the gate in front of every
  destructive action in the console — deleting a Thing, revoking a credential,
  decommissioning a device — and it was a plain `<div>`: no `role="dialog"`, no
  `aria-modal`, no labelling, no Escape handler, no focus trap, and `autofocus`
  on the **destructive** button, so Enter on a dialog nobody had read deleted the
  thing.

  It now announces itself as a modal, labels and describes itself from the title
  and message it already renders, hides the decorative emoji from assistive
  technology, cancels on Escape, traps Tab, and returns focus to whatever opened
  it — tolerating that element being gone, since the confirmed action has often
  removed the row whose button opened the dialog. Focus lands on the dialog
  container rather than a button, so nothing is pre-selected and Enter cannot
  confirm by accident; the first Tab reaches Cancel because it comes first in the
  DOM. Also a visible `:focus-visible` ring on the buttons, and the animations
  respect `prefers-reduced-motion`.

  Fourteen tests cover it, and they are the one place in this suite that mounts
  a component — what is under test there *is* the DOM contract. Writing them
  caught a bug in the implementation: the focus trap filtered candidates on
  `offsetParent !== null`, which is null for every element under jsdom and for
  anything inside a `position: fixed` subtree in some engines, so the trap was
  silently a no-op.

- **`leaf-sync` no longer goes deaf when the local NATS server restarts.**
  `nats.Connect` was called with no reconnect options, so nats.go's defaults
  applied: 60 attempts at 2s, after which the connection is **closed
  permanently**. `Run` loops until its context is cancelled, so about two
  minutes after the local bus went away the agent became a zombie — the ticker
  kept firing, every KV write failed, the heartbeat failed, the twin relay
  failed, and nothing ever reconnected or exited for a supervisor to act on.

  This landed on the default topology (a separately supervised `nats-server`)
  and on the documented setup flow, where `leaf-sync config` writes
  `nats-leaf.conf` and the next step restarts the server that reads it. An
  islanded site is precisely when the agent has to keep trying, so the
  connection now retries indefinitely, with disconnect, reconnect and
  closed handlers so the state is visible in the log rather than silent.

  The **initial** dial still fails fast, deliberately and unchanged: without
  `--nats` the bus is a separate process that should already be running, and a
  hard error at startup is how an operator learns the creds path or URL is
  wrong. The options now live in a named function so
  `TestLocalConnectRetriesForever` can assert the invariant that was missing —
  it fails against the previous behaviour with `MaxReconnect = 60`.

- **The twin relay now retries a failed hub write instead of dropping it.** A
  failed write was logged and discarded, on the stated grounds that the key
  would be "re-offered by the next watcher restart's replay". It was not: the
  watcher runs on the *local* bucket, which does not die when the hub or the WAN
  does, and the supervisor only restarts the pump when the *watcher* fails. So a
  reported value that changed during an outage, failed its hub write, and then
  never changed again was absent from the hub **permanently and silently** — in
  the one direction the platform takes responsibility for delivering.

  Failed keys are now held and retried on a ticker. The value is re-read from
  the local bucket at retry time rather than remembered from the failed
  attempt, so a retry can never write a stale reading over a newer one; a key
  deleted locally during the outage is relayed as a delete. Holding and retrying
  is deliberately preferred over returning an error and letting the supervisor
  replay: one key the hub will never accept would otherwise tear down the
  watcher on every replay and block every other key behind it, forever.

  The existing partition test only ever covered convergence via a relay
  *restart*, which is the path that always worked. `twin_retry_test.go` drives a
  live relay against a failing destination, and waits on an observed write
  failure rather than a timer — an earlier version cleared the fault on a poll
  and passed against a deliberately broken build without the retry path running
  at all.

- **A short fetch no longer purges the edge mirror.** `syncCollection` paged
  without a sort order, so a record inserted or deleted between two page
  requests could shift the window and make the walk skip a record — and the
  deletion pass then read that record's absence as an upstream delete and
  removed it from the edge. The existing empty-fetch guard only caught a *total*
  failure; a partial walk is the dangerous case, because one record short of a
  400-record collection silently deletes one live config row.

  Two changes: `pbclient.List` now requests `sort=id`, because a paginated walk
  without a stable total order is wrong for any caller and the hazard belongs to
  pagination rather than to one use of it; and the walk compares what it
  collected against the `totalItems` it was promised, skipping the purge when it
  came up short. A record legitimately deleted mid-walk also trips this, which
  is a false positive worth having — the purge waits one cycle, which is the
  safe direction to be wrong in. Records the short walk *did* return are still
  upserted; only the deletion pass is skipped.

  Multi-page reconcile had no test at all: the existing fake always reported
  `TotalPages: 1` and its comment pointed at pbclient, which only ever parsed a
  single page envelope.

- **Decommissioning a device now closes the Nebula door too.**
  `hooks/active_flag.go` refreshed the PocketBase token key and mirrored
  `active` onto the linked `nats_user`, and touched `things.nebula_host` not at
  all. A decommissioned device therefore kept valid overlay-network membership
  until its certificate expired: the console door and the NATS door closed, the
  mesh door stayed open. The flag is now mirrored onto `nebula_hosts` as well,
  which is what pb-nebula writes into every other host's `pki.blocklist`.

  The two cascades are independent. The previous code returned early when
  `nats_user` was empty, which would have skipped the Nebula half entirely for
  any device holding only a certificate.

  Two properties of Nebula revocation are worth knowing rather than being
  surprised by. It has **no CRL**, so revocation is a fingerprint carried in
  every *peer's* config and takes effect when that config is redeployed and the
  process reloads — the platform's job ends when the material it hands out
  refuses the certificate, the same boundary as minting a NATS credential and
  not policing what connects with it. And fingerprinting a certificate requires
  the certificate to still be in the database, so **deactivate to revoke; do
  not delete**. Deleting a host leaves its certificate trusted until expiry.

  This needs pb-nebula v0.2.0, which is now pinned (see **Changed** below).
  Against v0.1.0 the flag was mirrored correctly and no blocklist was ever
  produced, so the platform half was inert but harmless.

  `CLAUDE.md` also described this hook as setting `revoke` on the linked NATS
  user. It never did, and the hook's own comment explains at length why it must
  not: pb-nats treats `revoke` as "these credentials leaked", rotating the key
  pair and handing back a *working* replacement, and it checks that flag before
  the active edge and returns early — so setting both in one save silently
  re-credentials the device you just disabled.

- **The test harness now agrees with the binary about what a write does.**
  `internal/testutil` bound 5 of the 13 hooks `main.go` registers, while its own
  comment insisted the ordering was "equivalent to main.go". The two missing
  record hooks were not neutral: `RegisterActiveFlag` forces `active = true` on
  every `things`/`leaf_nodes` create (PocketBase bools have no schema default and
  the authRule is `active = true`), so a test could create an inactive device and
  assert on it happily while the real binary overwrote the flag.

  That is precisely what had happened. `demo-seed` asked for decommissioned
  Things at create time, the harness allowed it, and `./stone-age demo-seed` on a
  real install produced **zero** inactive devices — with the fixture-count tests
  passing throughout. Binding the hook made the existing test fail immediately
  with "no inactive things — the decommissioned state is unrepresented".

  The six route registrars and `RegisterObservability` are still not bound, now
  with the reason written down: they bind only `OnServe`, and this harness never
  serves. Every hook that changes what a *write* does is bound; nothing that only
  answers HTTP is.

- **`demo-seed` produces decommissioned devices again, and revokes them
  properly.** Two bugs, one call site. Deactivation moved from create-time (where
  the hook overwrote it) to an update, which is the only edge
  `hooks/active_flag.go` triggers on. And the seeder no longer reaches into the
  `nats_users` record to set `revoke` alongside `active = false`: pb-nats checks
  `revoke` first and returns early, so the suspend branch never ran — and
  `revoke` means "these credentials leaked", rotating the key pair and writing
  back a fresh **working** creds file. Every "decommissioned" demo Thing was
  therefore holding a live NATS credential, which is the exact failure
  `active_flag.go` warns about at length.

  The record is re-read before the flip, which is load-bearing: a record created
  in memory and saved carries an empty `Original()` snapshot, so `active` reads
  false on both sides, the hook sees no edge, and nothing cascades.

  `TestDecommissionedThingsHaveTheirCredentialRevoked` now asserts the *effect*
  rather than the flag — the user's public key appearing in the owning account's
  revocation list, plus the linked Nebula host being inactive. It previously
  checked only the field the seeder had just written itself, so it could not tell
  "pb-nats suspended the user" from "pb-nats did nothing", and it called
  `t.Skip` when there were no inactive things — so during the bug it did not run
  at all.

- **`ensure` no longer treats a database error as "record not found".** A
  transient failure created a duplicate of a record that already existed; for
  `things` that means a second row with the same code, which the
  `UNIQUE (organization, code)` index then rejects on a later run — a seeder
  failing for a reason with no visible connection to the outage that caused it.

- **The at-rest encryption boundary is now stated instead of implied.**
  `nats.encryption_key` / `nebula.encryption_key` protect the material needed to
  *mint* identities — the operator seed, account seeds and signing keys, the
  Nebula CA key. They do not protect `nats_users.creds_file` or
  `nebula_hosts.config_yaml`, and cannot usefully: a `.creds` file *contains* the
  user seed by construction, Nebula requires the host key inline, and the browser
  reads `creds_file` straight from the API to open its own NATS connection — so
  encrypting that column would force every read through a decrypting route.

  So a stolen `pb_data/data.db`, with the key held separately, yields **no
  ability to mint new identities** and **every existing credential**. That is the
  line the feature defends, and the two halves cost very different amounts to
  remediate: the NATS side is a central, scriptable `regenerate` with a permanent
  revocation cutoff; the Nebula side has no CRL, so it needs re-issue plus a
  blocklist entry in every peer plus redelivery.

  No code changes beyond the `encryption_at_rest` readiness check, which reported
  a bare "enabled for NATS and Nebula" — accurate about the config and misleading
  about the guarantee. It now names what it covers. The at-rest threat is
  answered by disk encryption, encrypted backups, and single-tenant deployments,
  which is where `SECURITY.md` now points.

- **CI now runs the checks that already existed.** `scripts/check-sort-fields.sh`
  was written, worked, and was called by nothing — guarding a failure mode that
  had already killed the Members and Invitations screens for every caller, since
  an unknown `sort` field is a 400 raised before any rule is evaluated, names no
  field, and fails for superusers too. It runs on every pull request now.

- **The pinned-major guard covers `maplibre-gl`.** It checked Tailwind, daisyUI
  and TypeScript, and omitted the one of the four whose failure is completely
  silent: v6 splits its tile-parsing worker out of the bundle and resolves it as
  a sibling file that Vite never emits, so nothing throws, nothing reaches the
  console, and the map renders as a flat sheet of theme colour that reads as a
  design choice.

- **`gofmt` is now a gate, which it could not previously be.** Two migrations
  carried `''` inside a doc comment, and gofmt rewrites that into a typographic
  quote — so running it would have corrupted the comment's meaning, which is why
  the project's notes said not to add this check. Those comments were reworded to
  avoid the construct rather than accepting the rewrite, and an import ordering
  slip in `observe_test.go` was fixed, so every tracked Go file is clean and the
  gate is safe.

- **`go test -count=1`**, because `setup-go` caches the build cache between runs
  and a cached pass is a memory of a result from some other commit. Plus
  `go mod tidy -diff`, which was clean and unguarded.

- **A guard on the `pb_public/index.html` placeholder.** It is tracked so
  `go build` can satisfy its `//go:embed` on a fresh clone with no Node
  installed, and `npm run build` overwrites it — so a stray `git commit -a`
  silently commits the built console into the placeholder's slot, and the next
  fresh clone embeds a stale hashed-asset reference. Checked before the build
  step, since afterwards the file legitimately differs.

- **`HEALTHCHECK` honours `STONE_AGE_HTTP_PORT`.** It hardcoded 8090 while
  `docker-entrypoint.sh` made the port configurable, so setting that variable
  produced a permanently unhealthy container that was serving correctly.

- **Every API-rule rejection was counted as a server error.**
  `stone_age_http_requests_total` bucketed by status class, and PocketBase's
  router runs its error handler *after* the middleware chain unwinds — so a
  handler that returns an error leaves the tracked status at 0 when the metrics
  middleware sees it. That case returned `5xx`, and *every* authorization
  rejection arrives that way: 400 on a denied create, 404 on a denied update,
  401/403 from `RequireAuth`. The 4xx bucket sat near-empty while a `5xx` alert
  fired on a platform doing exactly its job. The status is now resolved through
  `router.ToApiError`, which is what the error handler itself calls before
  writing the header.

  Split into a pure `statusClassFor(status, err)` so it can be asserted at all —
  the bug was invisible partly because nothing could construct a
  `core.RequestEvent` to test it.

- **A second widget-defaults function was silently reverting the first.**
  `createWidget` called `createDefaultWidget` and then `applyWidgetDefaults`,
  which ran afterwards and won every conflict — so the newer defaults in
  `types/dashboard.ts` were being overwritten by an older copy that had drifted:
  `kvtable` lost its reported-state twin bucket for an empty one (making the
  `TWIN_BUCKET` import and its "reads reported state" comment dead), and
  `button`, `switch` and `slider` lost their `cmd.thing.*` / `twin_desired`
  subjects for older placeholders. It also had no `scanner` case at all — 15
  branches for 16 types — surviving only because the other function ran first.

  `createDefaultWidget` is now the only source. The titles and `$.value` JSON
  paths the second function contributed were carried across, so what a new
  widget gets is unchanged apart from the reverted values being restored; net
  −94 lines. The file also carried a literal `// ... rest of file unchanged ...`
  placeholder, which went with it.

- **`configComponents` is typed `Record<WidgetType, Component>`.** It was
  `Record<string, Component>`, so a widget type with no config component was a
  modal that opened onto nothing — no error anywhere, at build time or runtime.
  It is now a compile error, verified by removing an entry and watching
  `vue-tsc` report `TS2741: Property 'scanner' is missing`.

- **`WIDGET_TYPES` is a runtime list, with `WidgetType` derived from it.** The
  union existed only at compile time, so nothing could iterate the types and
  every "is every type handled" question needed a second, hand-maintained copy
  of the list. `Record<WidgetType, …>` still fails to compile when a type is
  missing, and tests can now walk all sixteen.

- **`nats export --output` wrote nothing when combined with `--config`** (pb-nats
  bumped to v0.2.1). pb-nats registered a bool flag named `config` on the export
  subcommand, and this binary defines `--config <path>` as a persistent root flag.
  Cobra let the subcommand's local bool shadow the root's string, so

  ```
  ./stone-age --config ./config.yaml nats export -o ./nats-config
  ```

  set pb-nats's *preview* flag, swallowed the config path as a positional
  argument, printed `nats.conf` to stdout, created no directory, and exited zero.
  The `--config` global is documented on every command, so the failure was easy to
  hit and gave no sign it had happened.

  Two things follow from the fix. The preview flag is now `--nats-conf`, so any
  script using `nats export --config` needs updating — though in this binary that
  script was never doing what it looked like. And because the export resolves
  paths against its output directory, the generated config now carries **absolute**
  paths: `serve --nats` and an external `nats-server -c` no longer have to be
  started from the export directory.

  `readiness.go` and `natsd.go` both tell operators to run
  `nats export --output ./nats-config/`; that advice was correct all along and now
  works as written.

- **The managed organization's NATS export and import are read-only in the
  console.** Flagging an org `managed` provisions a `helpdesk-events` export on
  its account and a matching import on the operator hub, and `ensureManagedExports`
  reconciles them on every save of that organization. The console offered Edit
  and Delete on both, so a change to the subject was accepted, re-signed into the
  account JWT by pb-nats, and then silently reverted on the next org save;
  deleting one had it reappear.

  Both now show a **Managed** badge with View instead of Edit or Delete, and a
  banner naming the fields that actually get rewritten and pointing at the real
  control — clearing `managed` on the organization, which removes the pair
  together. Not a permission: an owner still has write access to the collection.
  The banner names `subject`, `type` and `description` rather than claiming the
  record is frozen, because `token_req`, `advertise` and `allow_trace` are
  create-only and an edit to those would persist.

- **Seeded `device` and `gateway` NATS roles could not carry the contracts their
  own thing types declare.** Four separate gaps, all invisible in the console —
  every screen renders correctly and the JWT signs cleanly; the permission is
  simply absent from it.

  - `acc.>` was on neither role, so a seeded door could not publish the decision
    its type declares and a controller could not receive the taps it exists to
    answer. The stone-access thing types were added pointing at the stock roles
    without checking that the stock roles reached `acc.`.
  - The subscribe lists carried only `cmd.>` and `config.>`, on the assumption
    that inbound traffic arrives on a command root. Nothing in the fixture works
    that way — a reefer takes its setpoint on `asset.{location}.{thing}.setpoint`,
    a line controller its mode on `line.…mode`, a turbine its curtailment on
    `turbine.…curtail` — so three types shipped unable to receive the instructions
    they declare, and the `.echo` half of each pair had nothing to echo. The two
    lists now cover the same subtrees.
  - `_INBOX.>` was on subscribe only, which is the *requester's* half of
    request/reply. Three types declaring `reply_diagnostics` could not answer one.
  - `$KV.>` was missing from `gateway`, and is **not** covered by `$JS.API.>`.
    Reading a KV bucket goes through the JetStream API, but a write is a plain
    publish to `$KV.{bucket}.{key}`. An access controller authenticating as its
    own seeded Thing booted clean, synced its entire policy graph, armed every
    portal, and then failed on the first status write with a permissions
    violation. A box that starts fine and cannot report state is worse than one
    that refuses to start.

  The first three are now checked structurally:
  `TestEveryThingTypeCanSpeakItsOwnContract` composes every operation's subject
  and asserts the type's default role permits it, in the direction the capability
  implies — `reply` needs the subject on subscribe *and* an inbox on publish, and
  `request` needs the mirror image. The fourth cannot be derived from a thing
  type, so `TestGatewayRoleCanRunAnEdgeService` names the three permissions an
  edge service needs and why each one's absence looks like someone else's bug.

  All four were found by running the thing: four access-controllers against a
  `serve --nats` deployment, each authenticating as its own seeded Thing.

- **Deep links and browser refresh worked on `/` and `/settings` only.**
  `app.use(router)` starts resolving the initial navigation the moment the router
  is installed — before `main.ts` reaches the auth hydration it deliberately
  awaits before mounting. `user` is set synchronously from the stored token, so
  `isAuthenticated` passed and nobody was sent to `/login`; `memberships` arrive
  over the network, so **every capability read false on that first pass and every
  capability-gated route redirected to the dashboard.** Clicking a sidebar link
  worked, because by then the store was populated — which is what made this
  look like anything other than a bug: the sidebar showed the link you had just
  been refused.

  Hydration is now memoized in the auth store and awaited by the guard.
  Deliberately not "call it earlier in `main.ts`": an ordering convention between
  two files is exactly what broke. The guard also carries the intended path
  through as `?redirect=`, so following a deep link while signed out now lands
  where you were going; `LoginView` accepts that value only when it is a
  relative in-app path, since it arrives in a URL someone else can send you.

### Changed

- **pb-nebula bumped to v0.2.0**, which is what makes the Nebula half of
  decommissioning above actually do something. Against v0.1.0 `active` was
  mirrored onto `nebula_hosts` correctly and no `pki.blocklist` was ever
  produced, so that half was inert. No platform code changed: pb-nebula's
  `options.go`, `nebula.go` and `errors.go` are untouched between the two tags
  and the whole feature lives under its `internal/`, so this is a go.mod bump.

  It does change one behaviour that is not the platform's own. A `nebula_hosts`
  record created **without** an `active` field now lands active, because
  pb-nebula forces the flag on create — PocketBase bools have no schema default,
  and an inactive host is one whose certificate every peer blocklists, so a host
  born inactive would be refused by the whole network from the moment it was
  signed. Nothing in this platform relied on the old behaviour: both
  `POST /api/org/things` and the console's Nebula host form always sent
  `active` explicitly. `scripts/test-authz.sh` now pins the contract anyway
  (176 checks), because it is a dependency's guarantee rather than one of our
  rules, and a downgrade would otherwise be silent.

- **A documentation truth pass**, in this repo and in `platform-docs`. The
  headline feature list still sold message schemas — "versioned JSON Schema" —
  which is the worst place for a stale claim, since a buyer demos the thing they
  were sold. The widget table listed a **PocketBase** widget that has no
  component behind it (sixteen types, none of them `pocketbase`), the role count
  said four, the agent's binary was called `stone-age-agent` where its own
  install snippet says `agent`, and this file said bootstrap is three commands
  where it is four — `nats export` is required by `serve --nats` and cannot run
  before `bootstrap`, which is why `docker-entrypoint.sh` does all four.

  The authorization check count was wrong in two places and is now correct in
  both. `README.md` also described operations as carrying "an optional schema"
  and the console as having an infer-from-sample tool for it; both went with
  `message_schemas`.

  ADR 0002 was **amended rather than rewritten**, since an ADR records what was
  decided: the org-code pattern now permits a leading digit, and the option that
  would have reserved `system` and `operator` is marked as not what shipped.

  Two claims a technical buyer would break are gone: "hundreds of clients using
  a single deployment", which sat three pages from "the Control Plane scales
  vertically" on a single-writer SQLite database, and an unsupportable
  superlative about security that traditional platforms "simply cannot match".
  Both are replaced with the mechanism, and with an explicit note that there are
  no production deployments to quote figures from.

  `demo-seed` is now in the getting-started guide, having been documented only
  here despite being the fastest path from a fresh install to something legible.

- **`observability.addr` defaults to `127.0.0.1:9100`** instead of empty. A
  stock edge box previously served neither `/ready` nor `/metrics`, so the one
  place per-site health is actually visible was off unless someone opted in —
  which is why the `nats_local` check that would have caught the reconnect bug
  above had no consumer. Binding was already non-fatal by design, so if the
  port is taken (node_exporter's default is the same one) leaf-sync logs a
  warning and carries on syncing. Set it to `""` to serve neither.

- `scripts/test-authz.sh` covers 172 behaviours, up from 155. The new checks
  exercise the blank-context read path on both the user and leaf-node branches,
  cross-tenant *reads* (previously almost untested — the suite used the
  second-tenant token exactly once, for a write), registration-time
  `current_organization` injection, and organization deletion. They were each
  verified to fail against the pre-fix rules, not merely to pass against the
  fixed ones. The suite now also exercises an **admin** token: every
  owner/admin rule in the platform had been proven for `owner` only, so an
  allowlist that had lost its `admin` term would have passed the entire suite.

### Removed

- **`migrations/widen_capabilities.go`, which could never have run.** Migrations
  sort by filename, so `schema_update_drop_message_schemas.go` — which removes
  `thing_types.capabilities` — runs before `widen_capabilities.go`, which
  rewrites it. `GetStringSlice("capabilities")` was empty for every row on fresh
  and upgraded databases alike, forever, and `remapCapabilities` was dead code. A
  file whose stated job is impossible is worse than no file: it is the
  counter-example to the migration discipline the rest of the package documents
  carefully.

- **Two dead writes in the demo seeder.** `seedThingTypes` still set
  `capabilities` and `nats_role` on `thing_types`, both of which were dropped
  with the contract layer — and PocketBase silently discards a write to a field
  that does not exist, so this looked like it was seeding data nobody could find.
  The `Capabilities` fixture field went with them (23 initializers). The role
  *lookup* stays as a fixture check, because `roleForThingType` still uses
  `tt.Role` to pick the identity for each device of that type, and a fixture
  naming a role that does not exist should fail there rather than at the first
  device.


- **`message_schemas`, and the two dead fields on `thing_types`.** The Thing Type
  "contract layer" was three collections; only two of them did anything. A
  message schema was never validated against — there is no JSON Schema
  validator anywhere in the platform, so an invalid schema document saved fine
  and silently rendered zero fields — and its only reader was the Publisher
  widget's payload form. It was mirrored into every edge node's local KV, where
  `rule-router` and `agent` have no reference to it at all.

  Gone with it: `thing_types.capabilities`, a hand-maintained union of its
  operations' capabilities that nothing sorted, filtered or derived anything
  from, and which could disagree with those operations with no warning
  (`migrations/widen_capabilities.go` exists purely to have kept its vocabulary
  in step — a data migration maintaining a cache with no readers); and
  `thing_types.nats_role`, a relation read by zero lines of Go and zero lines of
  TypeScript, added as the intended bridge from a contract to a NATS permission
  set and never wired to one.

  **`thing_type_operations` stays a collection.** Folding it into a JSON array on
  `thing_types` was considered and rejected: an operation is a fixed four-key
  shape, nothing validates a PocketBase JSON field, and adding a fifth key later
  would move schema evolution from PocketBase to a hand-written data migration.
  A fixed shape belongs in columns; a freeform document (`metadata_schema`)
  belongs in JSON. Subject resolution — the one thing here that was earning its
  keep — is untouched.

- **The PocketBase widget.** A dashboard widget that listed collection records,
  overlapping the inventory list views entirely and losing to them on
  pagination, server-side search and sortable columns. Its distinctive use in the
  config dropdown was `audit_logs`, which is operator-only, so it rendered empty
  for every tenant. 17 widget types are now 16.

### Added

- **A Title field in the inventory-fields builder**, beside Name. Name is the key
  stored in `metadata` and read back off the bus; Title is the label a member
  sees on the record form, falling back to the name when blank. Until now the
  only way to set one was the JSON tab, and the Form tab deleted it on the next
  edit.

- **A duplicate property-name warning in the builder**, at every nesting level
  including array item properties. `fieldsToSchema` writes into a plain object,
  so two properties sharing a name silently collapse to one and the field typed
  first disappears on save. `MetadataEditor` already warned about exactly this
  for free-form keys; the schema builder now says the same thing, in the same
  words, and marks the colliding input.

- **Specs for `schemaFields.ts` and `inferSchema.ts`.** Both are pure functions
  that `vue-tsc && vite build` stays green over while they silently lose data —
  the `title` bug above is what a round-trip assertion is for. `schemaFields`
  pins the `schemaToFields ∘ fieldsToSchema` identity over titles, formats,
  enums, bounds, nested objects and array-of-object, and pins that there is no
  depth at which the form stops accepting its own output. `inferSchema` pins the
  invariant that what it produces stays editable in the builder.

- **Nebula CA rotation, from the console.** `POST /api/org/nebula-ca/rotate`
  (owner/admin) drives pb-nebula's three steps — `prepare`, `commit`, `finish` —
  and the CA detail view presents them as a three-step panel with the state it
  derives from the certificates themselves.

  It is a route rather than a rule branch because `nebula_ca.updateRule` is
  operator-only, and its comment has said since the authz hardening pass: "There
  is no tenant-triggered CA rotation today because there is no trigger field for
  one. If that changes, add a route rather than a branch here." pb-nebula v0.3.0
  added the trigger field. A branch would have to deny-list ten fields and would
  silently re-open every field added afterwards — the same deny-list shape this
  repo has already been bitten by twice, on the record holding the trust anchor
  for a tenant's whole mesh.

  Three steps and not one because Nebula verification is mutual and config
  distribution is pull-based: a single write carrying both the new trust bundle
  and the new certificate splits the mesh, since a host that has fetched presents
  a new-CA certificate to one that has not and the handshake fails in *both*
  directions. `prepare` publishes trust and moves no issuance, so it is fully
  reversible. `commit` swaps issuance and re-signs every active host. `finish`
  drops the outgoing CA and is refused while any active host still holds a
  certificate signed by it.

  The tenant owns the lever because the dangerous part of rotating a CA is the
  **wait** in the middle, and the wait belongs to whoever operates the devices.

- **A certificate audit for the `/32` defect**, at `GET /api/org/nebula/cert-audit`
  (owner/admin), surfaced as a "Wrong mask" badge on the host list and a banner
  with a re-issue button on host detail.

  pb-nebula signed host certificates at `/32` until v0.3.0. Nebula does not read
  a certificate's network as "this host's address" — it puts the prefix straight
  onto the tun device and installs a link route for it, so the mask in the
  certificate **is** the host's route to the overlay. A `/32` gives a host a
  route covering only itself: the certificate verifies, the config renders, the
  host starts, the handshake completes, and no packet ever crosses the mesh.
  Nothing errors anywhere, which is why it survived from that library's first
  commit.

  Existing hosts are **not** re-signed automatically. Re-signing moves a
  certificate's fingerprint, and a fingerprint is what `pki.blocklist` revokes,
  so a sweep would rewrite every peer config in the mesh on the strength of a
  dependency bump. The audit names the affected hosts and the console offers a
  per-host re-issue instead. Inactive hosts are excluded: they are revoked, and
  re-signing one would publish a new fingerprint while the old certificate
  stayed valid.

  It is a route because answering it means parsing a Nebula certificate, which
  the browser cannot do.

- **The rest of pb-nebula v0.3's host surface, in the console.** Relay
  (`is_relay`, with the `public_host_port` a relay needs or it listens on an
  ephemeral port while peers hold its overlay IP), gateway routing
  (`unsafe_networks` on the provider, `unsafe_routes` on the consumer — two
  halves on two different hosts, neither derived from the other),
  `preferred_ranges` for underlay path selection, and per-host `mtu` and
  `tun_device` overrides. The host list now badges lighthouse and relay
  independently, because a host can be both.

- **126 frontend unit tests**, across the five places most dangerous to change
  blind. All pure logic, no component mounting:

  - **`twinDrift`** — twenty lines the documentation spends several hundred words
    specifying: subset semantics for objects, exact for arrays and scalars, and
    no operators, ever. None of it was pinned, and the function is typed
    `(any, any)`, so a well-meaning change to make a range work would have
    compiled, passed the build, and quietly redefined what every desired value
    on every deployment means. One test asserts that an operator-shaped desired
    value is compared as a plain value — if it ever starts passing, someone has
    begun building a rules engine inside a KV browser.
  - **`useSubscriptionManager`** — the module singleton every live value flows
    through, previously untested: refcounted listeners, a shared key per core
    subject, and close-on-last-leave. Driven by a fake connection.
  - **The `can` map** — the console's entire authorization surface, mirrored from
    `schema.json` by hand with nothing checking the mirror. The full 5×8
    role/capability matrix from `CLAUDE.md`, transcribed, plus the fail-closed
    cases: no membership is `null` rather than a role, a membership in a
    *different* organization grants nothing, and `dashboard` holds nothing at
    all.
  - **Dashboard import/export** — a round trip, new ids on import, the storage
    location stripped, malformed entries skipped rather than thrown, and the
    limit enforced *before* anything is written. The `replace` strategy clears
    every local dashboard first, so a partial import is how a user loses work.
  - **`createDefaultWidget`** — all sixteen types (added with the runner).

  Two real defects fell out of writing them: `extractJsonPath` was typed
  `path: string` while every caller passes a possibly-undefined `jsonPath`, and
  the `manageDefinitions` comment still listed message schemas.

- **A frontend test runner.** Vitest, Node environment, no component mounting —
  the highest-risk logic in the console is pure (widget defaults, the capability
  map, dashboard import/export, twin drift) and all of it was previously
  unguarded, since `vue-tsc && vite build` stays green while any of it is wrong.
  `npm test` runs it, and CI runs it before the bundle so a logic regression
  fails fast. The first suite pins `createDefaultWidget` across all sixteen
  widget types, which is what made the defaults merge above safe to attempt.


- **"Infer from sample" on a type's inventory fields.** Paste one example record
  as JSON on the Thing Type or Location Type form and every key becomes a typed
  field to review. The helper came from `MessageSchemaFormView`; it was never
  specific to that collection, so it moved to `ui/utils/inferSchema.ts` and
  `MetadataSchemaCard` rather than being deleted with its old home.

- **Two tests pinning what a schema migration can and cannot do.**
  `migrations/field_removal_test.go` proves against the real importer that a
  `schema.json` re-import with `deleteMissing=false` CANNOT remove a field — it
  re-adds every live field the import did not carry by id — and that an explicit
  `Fields.RemoveById` drops both the definition and the SQLite column. Every
  `schema_update_*.go` in this repo is "re-import schema.json", so that gap
  silently made a whole class of migration a no-op.
  `migrations/drop_contract_layer_test.go` then runs the removal against a
  database restored to the OLD schema, because a fresh one imports the thinned
  `schema.json` and reaches the migration with nothing left to remove — a green
  `migrate up` proves nothing about a removal. It also pins the step ordering:
  PocketBase refuses to delete a collection while a relation still points at it.

- **`demo-seed` — a deployment worth looking at, in one command.** A fresh
  bootstrap leaves an empty console, and most of what this platform does is only
  legible once there is something in it: the location map, the floor-plan
  positioning drawer, the thing-type contract screens, the KV browser. The two
  applications built on the platform each had a seeder; the platform itself, the
  thing both depend on, did not.

  `./stone-age demo-seed --confirm` seeds three fictional tenants — Northwind
  Traders (cold chain), Ironbridge Manufacturing, Galewind Energy — each with
  mapped locations, a type taxonomy carrying JSON Schemas, versioned message
  schemas and operations, things spanning **devices, gateways, applications and
  unattended screens**, NATS roles and signed identities, a Nebula network with a
  lighthouse, edge sites, and members holding all five console roles. Default 120
  things; `--things N` to change it.

  Three properties worth stating, because each was a decision:

  - It runs **through the provisioning hooks, not around them**. An organization
    gets its NATS account and Nebula CA from `RegisterOrgProvisioning`; a leaf
    node gets its NATS user from `RegisterLeafNodeProvisioning`. A seeded
    deployment is indistinguishable from one built by hand in the console, and a
    hook that breaks breaks the seed.
  - It needs **no NATS server**. Keys are generated and JWTs signed locally; the
    claim publish queues in `nats_publish_queue` and drains whenever a server
    appears.
  - It is **idempotent**, keyed on the `code` that ADR 0002 already made unique.
    Re-running tops up rather than duplicating, a run that dies partway heals on
    the next one, and `fill` only runs on create — so hand-edits to demo data
    survive a re-seed.

  The three organization codes are the same ones the helpdesk's `seed-demo` marks
  as platform organizations, so the two demos join on `organizations.code` exactly
  as ADR 0002 intends. Two of the three are `managed`, which wires the
  `helpdesk.>` export into the operator hub remapped to `helpdesk.<code>.>` when
  an operator org exists — and warns, rather than failing, when it does not.

  The seeded read-only console roles (`viewer`, `dashboard`) are paired with a
  genuinely read-only NATS role. A console role is **not** a NATS role and nothing
  enforces the pairing, so a demo that shipped a "read-only" auditor holding
  publish `>` would teach the trap rather than the practice.

  `--confirm` is required. This ships in the binary an operator runs in
  production, and the command writes signed NATS credentials and Nebula
  certificates.

- **The stone-access estate in Northwind's inventory.** `demo-seed` now also
  writes the physical access-control hardware for the Northwind organization:
  three thing types (`access-controller`, `access-door`, `access-gate`), four
  message schemas describing what a controller actually publishes, seven
  operations, four controllers and ten doors and gates.

  Every one of those device codes is *also* a record in the
  [access-control](https://github.com/stone-age-io/access-control) repository —
  a `controllers` or `portals` row with the identical code — and the three site
  codes go the other way, from here into that app's `locations`. Two Go modules
  cannot import each other's fixtures, so the code list in
  `TestTheAccessControlEstateIsPresentAndJoinable` is the contract on this side;
  its mirror is `TestSiteCodesMatchThePlatformDemo` over there.

  The direction of each half is deliberate. A site code is minted HERE, because
  the platform is the inventory system of record for sites. A controller or
  portal code is minted THERE, because those appear in NATS subjects
  (`acc.{location}.{type}.{thing}`) and belong in subject-token form. Whichever
  app first puts an object on the wire names it; the other follows. That is why
  the access codes are lowercase where the rest of the inventory is not.

  Only the controllers carry a Nebula host. A door is I/O on a controller's
  terminal block rather than a network participant, and a test asserts both
  halves of that — a controller without a mesh certificate is a missing
  management path, a door with one misrepresents the topology.

- **`demo/rules/` — live telemetry for the seeded inventory.** `demo-seed` fills
  the console with records, which is what it should do and is not enough to make
  a dashboard move: a chart needs a stream of readings. Three
  [rule-router](https://github.com/stone-age-io) scheduler rule sets — one per
  seeded organization — publish on the exact subjects each thing type declares,
  composed as `subject_prefix` + `subject_suffix` the way the Thing Type screen
  renders them.

  **One directory per organization, run as one rule-router process each**, because
  in operator mode the NATS account *is* the tenant boundary and a connection
  authenticated into one cannot publish into another. Pointing `--rules` at the
  parent loads all three and two thirds of them fail authorization.

  Two constraints are documented in the files rather than worked around: cron
  floors at one minute, and a rule's payload is fixed, so a single rule draws a
  flat line on a chart. Each file gives its one showcase signal a handful of
  phase-shifted rules to produce a waveform, and says why.

  Each ends with a separable block writing **reported** state into the `twin` KV
  bucket — never `twin_desired`, because these rules stand in for devices and one
  writer per bucket is the whole safety property. rule-router has no KV action, so
  they publish to `$KV.{bucket}.{key}`, which is what `nats kv put` does.

  A companion set in the access-control repo drives the same Northwind account
  with real credential presentations at the ten seeded doors.

- **`internal/testutil` — a shared PocketBase test harness.** A real app against
  a throwaway data dir, with the four embedded libraries set up, every migration
  applied, and the platform's provisioning hooks bound. `SetupApp(t)` for a
  per-test app; `NewApp(dir)` for a `TestMain` that wants one app shared across a
  package's read-only tests, which is the difference between a 53-second package
  and a four-minute one.

  It pushes pb-nats's debounce (3s) and publish-queue (30s) timers past the life
  of any test. Neither is tied to the app's lifecycle, so a timer firing after
  `ResetBootstrapState` panics with a nil dereference inside
  `core.BaseApp.RecordQuery` — invisible to a long-lived server, which outlives
  every timer.

- **Nebula certificate expiry is reported without anyone logging in.** The list
  badges only helped someone already on the right screen, and a CA minted with a
  ten-year validity lapses long after everyone who knew about it stopped
  thinking about it — taking every host in the mesh with it, and taking away
  the out-of-band path you would have used to fix it.

  `GET /api/ready` gains a `nebula_cert_expiry` check, and `GET /metrics` gains
  `stone_age_certificate_expiry_seconds{kind}` plus `stone_age_certificates`,
  `_expired` and `_expiring` counts. Three decisions worth knowing: the check
  **warns and never fails**, because readiness failing means "stop sending this
  node traffic" and a lapsed *device* certificate is no reason to pull the
  console out of a load balancer; the gauge is an **absolute Unix timestamp, not
  a countdown**, so the horizon lives in the alert
  (`expiry - time() < 30 * 86400`) rather than being frozen into the exporter
  and going stale in every retained sample; and it reports the **soonest per
  kind, not one series per certificate**, because a per-host series would need an
  identifying label, which is a per-tenant device inventory on an endpoint that
  is open by default. Host certificates count `active = true` rows only.

  This is the one expiring credential the Control Plane can check first-hand —
  it signed these certificates and stores them. The check and the collector share
  one scan function, so a green tick can never sit beside a metric reporting an
  expiry.

## [0.4.0] - 2026-08-30

The organization code, and the two things that needed one. `organizations.code`
is now the ecosystem's single *globally* unique identifier: the managed-org
subject rewrite roots at it rather than at a PocketBase id, and QR labels print
it. Everything below an organization stays unique only within it. Codes are
immutable once set, which is the property that makes them safe to sign into an
account JWT and to put on a sticker.

Basemaps moved too, for an unrelated reason: CARTO put its raster tiles behind
an API key and is retiring them, so both themes now render OpenFreeMap vector
tiles through MapLibre GL. That requires WebGL and costs 285 kB gzipped on map
screens.

**Upgrading an existing database.** `migrate up` backfills
`organizations.code` from each organization's name, and aborts rather than
guessing when a name yields nothing valid or two names collide — an invented
code would be permanent, printed on labels and baked into signed JWTs. If it
stops, rename the organization so a valid code derives, run `migrate up` again,
and rename it back afterwards: `name` stays mutable, `code` freezes only once
it has a value. PocketBase runs the whole migration list inside one transaction,
so a refusal leaves nothing half-applied — and no `code` column to fill in by
hand in the meantime.

### Added

- **`organizations.code` — the ecosystem's namespace root.** Optional, unique
  when set (partial index), matching `^[a-z0-9][a-z0-9-]{1,30}$`, derived from the
  organization name on create when one isn't supplied. It is the single
  *globally* unique identifier in the ecosystem; everything below it is unique
  only within its organization, which the existing
  `UNIQUE (organization, code) WHERE code != ''` indexes already enforce. The
  rule is **ids for storage, codes for addressing** — relation columns are
  untouched and stay PocketBase ids. Rationale and rejected alternatives: ADR
  0002 in `platform-docs`.

  Derivation **refuses on collision instead of auto-suffixing**. An invented
  `acme-2` would be printed onto labels and baked into a signed account JWT
  before anyone noticed it named the wrong tenant, so the operator is asked to
  choose. Bootstrap reserves `system` and `operator`, matching the existing
  `is_system_org` / `is_operator_org` special cases.

- **QR labels for things and locations.** Printable, operator-branded, from the
  record detail views, and from the Things and Locations lists, where a
  `Labels (n)` button prints the whole result set of the current filter rather
  than the current page — the search box is the selection mechanism, so there are
  no row checkboxes and no selection state. The modal takes a **list** — a detail
  view passes a list of one — so a batch and a single sticker are the same code
  path; records without a code are skipped and named rather than dropped
  silently. The
  payload is the **bare code** — no host, no organization, no kind token —
  because a sticker in a public hallway is something a stranger can replace,
  and a URL payload would let a forged label send a person to arbitrary
  content. Sized in millimetres to real thermal stock (2″ × 1″ and 4″ × 2″).
  The existing scanner widget reads them with no changes, since a bare code was
  always what its `{value}` placeholder expected.

### Changed

- **Basemaps moved to OpenFreeMap, and now render as vector tiles.** CARTO put
  its raster basemaps behind an API key and is retiring them, so the dark
  theme's tiles began serving a watermark. Light mode had the quieter version of
  the same problem: it called `tile.openstreetmap.org` directly, which the OSMF
  tile usage policy does not permit for a product. Both themes now use
  OpenFreeMap — `bright` for light, `fiord` for dark — which requires no key,
  sets no request cap, permits commercial use, and can be self-hosted.

  OpenFreeMap publishes no raster endpoint, so this is a rendering change rather
  than a URL swap. The basemap draws through `L.maplibreGL` onto a WebGL canvas
  instead of `L.tileLayer`, and consequently **requires WebGL**. Markers,
  clustering, popups and the `CRS.Simple` floor-plan overlay are unchanged
  Leaflet on top of it, and no consuming component needed edits. The dark-mode
  brightness filter that CARTO's `dark_all` required is gone: `fiord` is a
  designed dark style, and the GL canvas lands in the same `.leaflet-tile-pane`
  the old rule targeted, so keeping it would have washed the basemap out.

  Cost: the lazily-loaded map chunk goes from 10.8 kB to 285 kB gzipped, paid on
  map screens only rather than at app load. Verified on desktop, iPad and
  iPhone, and under Chrome throttling at every speed.

  maplibre-gl is pinned to v5 — see the held-back dependencies note in
  `CLAUDE.md`. v6 loads its tile-parsing worker as a sibling file that no
  bundler emits, which renders the basemap as a flat sheet of colour with
  nothing in the console.

- **An organization code may start with a digit.** The pattern went from
  `^[a-z][a-z0-9-]{1,30}$` to `^[a-z0-9][a-z0-9-]{1,30}$`. The leading-letter
  rule blocked an operator org named `816tech` from migrating at all, and
  nothing downstream justified it — NATS subject tokens, JetStream domains
  (always prefixed `edge-`), KV bucket names and RFC 1123 hostname labels all
  permit a leading digit. RFC 952 did not, but RFC 1123 obsoleted that in 1989.

- **Bootstrap derives the system and operator org codes from their names**
  instead of pinning `system` / `operator`, which are now only the fallback for
  a name nothing valid can be derived from. The two paths that assign an org
  code — `bootstrap.go` and the backfill in `schema_update_org_code.go` — used
  to disagree, so the same deployment got a different operator org code
  depending on whether it had been installed fresh or migrated. The code is
  immutable and gets printed on labels, so that is not a difference worth
  keeping. Consequence: the two strings are no longer reserved by construction
  and an org named "Operator" can take `operator`. Nothing resolves an org by
  those values — they were written and never read — and the unique index still
  prevents two orgs sharing a code.

- **The managed-org subject rewrite roots at the organization code, not the
  PocketBase organization id.** The hub-side import is now
  `helpdesk.{code}.>`. Both directions of the boundary — inbound machine
  tickets and outbound helpdesk events — now name a tenant by the same handle,
  so a consumer can join the two without a mapping table only one database
  could produce. The security property is unchanged: the rewrite is still
  operator-signed, so the token is still unforgeable.

  Consumers were updated **before** this (readers before writers). The helpdesk
  acks an unresolved organization rather than retrying it, so switching the
  emitter first would have dropped every machine-filed ticket with nothing but
  a log line to show for it.

- **`code` is now immutable** on `organizations`, `things`, `locations`,
  `thing_types` and `location_types` (`@request.body.code:changed = false`,
  matching `leaf_nodes`, which was already frozen). Mutability — not
  optionality — was what disqualified the alternative designs. Note this binds
  the record API and **not** a superuser editing in the PocketBase dashboard.

### Fixed

- **`ensureManagedExports` now reconciles an existing import instead of only
  creating a missing one.** It previously backfilled the `organization` stamp
  and never touched `local_subject`, so a change to the routing token would
  have left the signed import pointing at the old one — and the consumer's
  `helpdesk.*.tickets.>` wildcard filter hid it, because traffic still
  *matched* the filter while never arriving. Latent before this release;
  load-bearing now that the token is derived from a code.

- **`orgSlugFor` returns `organizations.code` instead of slugifying the
  organization's name.** The name is mutable, so every route built from it
  changed silently when someone corrected a typo in a display name. Same defect
  as the subject token, found separately.

- **pb-nats upgraded to v0.2.0, which repairs operators that have no usable
  signing key.** Every account JWT is signed with the operator's most recent
  signing key, and the publisher refuses to start without one — so an operator
  whose key list is empty fails every account save and sits in bootstrap mode for
  the life of the process. It is silent while it lasts: a NATS server whose
  resolver directory is already populated keeps authenticating every client, so
  the deployment looks healthy until somebody edits an account.

  Databases created before pb-nats had signing keys are in that state. The
  migration adopts the operator's own *identity* key as signing key #1 rather
  than generating a fresh one, because a new key is absent from the operator JWT
  baked into every running server's `nats.conf` — that list is never published
  over `$SYS` — so signing accounts with it would reject them all until a
  re-export and a fleet restart. The identity key is already trusted and already
  signed those accounts, so adopting it is invisible to a running server: no
  re-export, no NATS restart, no downtime, nothing to do by hand. It is the same
  migration `nsc reissue operator --convert-to-signing-key` performs.

  Upgraded deployments now log a warning on every boot saying identity and
  signing key are the same key. That state works and needs no urgent action, but
  it blocks keeping the identity key offline and blocks
  `strict_signing_key_usage`, both of which assume the identity key signs nothing
  but the operator JWT. Separating them is a deliberate ceremony —
  `add_signing_key` on the operator, `nats export`, restart NATS, re-save every
  account, then `remove_signing_key` for the old key — not something a library
  upgrade should do behind an operator's back.

  Fresh installs are unaffected: they have always generated a distinct signing
  key, and the migration skips any operator that already has one.

- **`nats_system_operator.private_key` and `.seed` are no longer required.**
  Same trap as the legacy signing columns in 0.2.0: PocketBase validates the
  whole record on every save, so a blank required column fails the next write to
  the operator for an unrelated reason — and because pb-nats initializes from
  `OnBootstrap`, which fires for every command, an operator save it cannot
  complete takes down `migrate up` as well as `serve`, leaving no in-band way to
  relax the flag. Nothing clears these fields today; this keeps the door open.

  It has to be done here as well as in pb-nats. `nats_system_operator` is
  declared twice — pb-nats builds it, and `schema.json` carries a dump of it —
  and on a collection that already exists the schema import wins, so relaxing it
  in the library alone would be undone by the next re-import.

Two further pb-nats fixes in v0.2.0 do not affect this deployment but are worth
recording: at-rest encryption silently loaded *zero* signing keys for the
operator and every account (`nats.encryption_key` is unset here), and
`$SYS.REQ.CLAIMS.DELETE` was signed with the operator identity key, which breaks
under `strict_signing_key_usage` (not enabled here).

## [0.3.1] - 2026-08-24

The container image, which 0.3.1 exists to publish: 0.3.0 shipped its binaries
and then failed on the image, so `ghcr.io/stone-age-io/platform:0.3.0` was never
pushed and `:latest` stayed on 0.2.0. Nothing else about 0.3.0 was wrong, and its
archives are still the ones to download if you do not want the container.

### Fixed

- **The container build no longer builds the console under emulation.** The `ui`
  and Go stages now run on the builder's own architecture
  (`--platform=$BUILDPLATFORM`), with the Go stage cross-compiling via buildx's
  `TARGETOS`/`TARGETARCH` instead of running an emulated compiler. Vite output is
  byte-identical whatever the target is, and `CGO_ENABLED=0` cross-compiles for
  free, so both stages were paying QEMU for nothing: `npm ci` alone took 2m
  emulated against 12s native.

  It was also a correctness problem, not just a slow one. On the arm64 leg npm
  installed 207 packages against amd64's 208 — silently, because a platform
  binding is `optional: true` and npm treats a failed fetch as a shrug — and the
  build died four minutes later on `Cannot find module
  '../lightningcss.linux-arm64-musl.node'`, naming a file rather than the package
  that was never installed. Same base-image digest and same lockfile had built
  clean two days earlier, so it was a flake; but only the emulated leg could ever
  hit it. Now only the runtime stage is emulated, and all it does is `apk add`.

### Added

- **CI builds the container image**, amd64 only and without pushing. Nothing
  outside the release workflow built it before, so the Dockerfile's first
  exercise was always a tag push — which is why the 0.3.0 failure could not have
  been caught earlier than the release it broke. Roughly a minute, no QEMU, and
  it runs after the authorization suite so that result never waits behind it.

## [0.3.0] - 2026-08-24

Readiness and metrics endpoints on both binaries — and the schema fixes that
shipping them turned up. `GET /api/ready` immediately reported two migrations
the binary did not know, which led to diffing a running install against
`schema.json` for the first time. That found the Members and Invitations
screens returning 400 for every caller, and 25 field definitions that could
never have been applied to any database. A check earning its keep before it had
a single production alert wired to it.

**Upgrading.** The new `schema_version` check compares the `_migrations` table
against the migrations compiled into the binary, so an install carrying
automigrate files that were never committed will report unready and answer 503
on `/api/ready` the moment it starts. `Automigrate` writes those files under
`go run`, so any database that has ever been pointed at a dev build can have
them. `./stone-age migrate history-sync --dir <pb_data>`, with the server
stopped, deletes exactly the rows the check names — it derives its list from
the same place. Diff the running schema against `schema.json` before you run
it, though: the rows are the only evidence the drift existed, and once they are
gone there is nothing left to tell you what those migrations changed.

### Added

- **Readiness endpoint: `GET /api/ready`.** PocketBase's `/api/health` reports
  that the HTTP server is listening, which is true of every failure worth
  catching here. This returns 503 while the operator is unseeded, the schema was
  never imported, or — the one that is otherwise invisible — the NATS server
  does not trust this platform's operator, so every account claim it publishes
  is rejected, no organization's account ever reaches the bus, and the console
  looks fine. Warnings (at-rest encryption off, no browser-facing WebSocket URL)
  still answer 200; a probe can only restart or de-register, and neither fixes a
  note. Unauthenticated — the callers are orchestrators and uptime checkers that
  hold no session — and every check carries a `detail` plus, when unhappy, a
  suggested `fix`, with the same text in the log. Checks run on a background
  interval and the endpoint serves the cached answer, so a probe never triggers
  a NATS dial.

- **Prometheus metrics: `GET /metrics`.** The readiness checks as a state set,
  this process's HTTP traffic by matched route pattern, row counts from its own
  database, SQLite size on disk, and — only with `serve --nats` — the embedded
  bus's own counters. Open by default; `metrics.token` closes it and is accepted
  as `Authorization: Bearer` or as HTTP Basic with any username, covering every
  scraper in common use. PocketBase's own auth is deliberately not used: its
  tokens expire and no scraper has a refresh flow.

  Nothing is per-organization. This process holds the NATS operator and the
  `$SYS` account and has no credential inside any tenant's account, so it cannot
  see what is in one. `stone_age_records{collection="leaf_nodes"}` counts leaf
  nodes **configured** — it is not availability, and an alert on it can never
  fire.

- **`leaf-sync` exports the health the platform cannot see.** `/ready` and
  `/metrics` behind `observability.addr` (off by default — opening a port on an
  edge appliance should be a decision): sync-cycle freshness, per-collection
  mirrored counts, per-collection errors, whether the uplink to the hub is
  attached, JetStream bytes, and devices actually connected at the site. The
  server-derived numbers come from the leaf's loopback monitoring port, so the
  edge reads its own server without ever holding a `$SYS` credential. An
  islanded site warns rather than fails and still answers 200: local NATS keeps
  working and devices keep running against the mirrored config, which is the
  entire reason a leaf node exists.

  This is not the `leaf_status` heartbeat. That is a tenant-facing feature the
  console renders, delivered over the very link that breaks, so it goes quiet
  during exactly the outage you want detail about. These endpoints are scraped
  locally and keep answering with the WAN down.

- **`HEALTHCHECK` in the container image**, wired to `/api/ready`. It marks the
  container unhealthy rather than restarting it, which is right: most of what
  the endpoint reports is not fixed by a restart.

### Fixed

- **`schema.json` described two collections it could never actually change.**
  `nats_account_exports` and `nats_account_imports` carried hand-written field
  ids (`text_export_name`) while every running install has PocketBase's
  deterministic ones (`text1579384326`), because pb-nats creates those
  collections at bootstrap. `core.ImportCollections` keeps the LIVE field
  whenever the name matches and the id does not — `FieldsList.add` replaces the
  imported field with the existing one — so all 25 of those definitions were
  inert, and a re-import migration touching them would have logged success and
  done nothing. Harmless while they happened to agree; a silent no-op the first
  time anyone widened a field or added a select value. The ids are now aligned
  to what the install has, the same fix `e72557f` applied to `account_id`.
  These are not throwaway collections: pb-nats sets all their rules to `nil`,
  so their org-scoped owner/admin rules come from `schema.json` and are load
  bearing. Changing an id cannot lose data — PocketBase reuses the existing
  field object precisely to avoid recreating the column.

- **`schema.json` now describes pb-nats's `system_account_id`.** The library's
  own migration adds it to `nats_system_operator`; leaving it undescribed meant
  every schema comparison reported it as drift, which buries real findings in
  known noise. Same precedent as `99bf217`.

- **The Members and Invitations screens answered 400 for everyone.** Both
  sorted by `created`, and `memberships` and `invites` were the only two
  collections in `schema.json` without it — the other sixteen have carried
  `created`/`updated` from the beginning. PocketBase rejects an unknown sort
  term while *parsing* the query, before any API rule is evaluated, so the
  failure was total (superusers included) and the response said only
  "Something went wrong while processing your request." Fixed by adding the
  autodate pair to both collections rather than by dropping the sort, which
  also leaves the database able to answer when a member joined and when an
  invite was sent — it could not before.

  The bug was latent from the first commit and only became total in the
  release: before it, MembersView's loader sent `sort: role` and only the
  pager buttons sent `role,-created`, so page one worked and page two 400'd,
  which is invisible on a member list under twenty rows. Consolidating both
  onto one options object — correct, and necessary so page two keeps the
  search filter — moved the bad term onto first paint. That change verified
  every generated *filter* field against `schema.json`; sort terms were not
  checked, and are now, across all 47 in the console.

  Existing rows keep an empty `created` and therefore sort last, deliberately.
  An autodate only fills on write and nothing in the database records when
  those rows were made — PocketBase ids are random, not time-ordered — so a
  backfill would be an invented date, which downstream readers cannot tell
  from a real one.

- **`internal/natsd` claimed clustering the Control Plane was "deliberately not
  supported". It was never true.** `Start` hands the parsed config straight to
  `nats-server` — that is the package's stated design, "no embedded-only mode,
  no options derived in Go" — so a `cluster` block has always been honoured like
  any other directive, and `serve --nats` can be one node of a cluster whose
  other nodes are plain `nats-server` processes. The comment contradicted its
  own package doc three paragraphs above it. `TestEmbeddedServerClustersWithAPeer`
  now pins the behaviour with two real peered servers, and
  `stone_age_nats_cluster_routes` reports the peers. The real cost of the
  topology is unchanged and now stated where the claim used to be: the bus dies
  with the Control Plane process, so restarting the platform takes a cluster
  node with it.

### Changed

- `github.com/prometheus/client_golang` is now a direct dependency. It was
  already in the module graph via `slackhq/nebula`, so the binary does not grow.
  Preferred over hand-writing the text format for the same reason the generated
  leaf config is validated by `nats-server` itself: nothing in CI scrapes this,
  so a malformed exposition would look fine in a terminal and be silently
  unusable. The tests parse it with Prometheus's own parser and run promlint.

## [0.2.0] - 2026-08-22

Two fixes for installs that had not gone wrong yet, and real versions for the
four pb-* libraries this binary is built from.

### Fixed

- **A fresh install could not repair itself.**
  `nats_system_operator.signing_public_key`, `signing_private_key` and
  `signing_seed` were declared required but are never written. pb-nats moved to
  a list in `signing_keys` / `signing_keys_private` and stopped declaring the
  scalars; they survived here only because `schema.json` is a dump taken while it
  still did. pb-nats creates the operator record *before* this schema is
  imported, so on a fresh install the three columns arrive empty and required,
  and the next save of that record fails with `signing_private_key: cannot be
  blank`. Nothing re-saves the operator in normal operation — every path that
  does is a repair (resolving the system account, regenerating the operator JWT)
  — so the trap was armed for the moment something had already gone wrong. It was
  also unrecoverable in place: pb-nats initializes from `OnBootstrap`, which
  fires for *every* command, so an operator save it cannot complete takes down
  `migrate up` as well as `serve`, leaving the binary unable to reach the
  migration that would relax the flag.
  `migrations/schema_update_operator_legacy_signing_optional.go` makes the three
  optional. This protects installs going forward; a database already in that
  state stays stuck.
- **A Control Plane that never left bootstrap mode.** An operator collection
  created before `system_account_id` existed never acquired the field, and
  PocketBase discards writes to undeclared fields silently — so pb-nats's own
  repair path saved the id on every boot while persisting nothing. The symptom is
  a process that logs queued publish operations every 30s while making zero
  connection attempts. Nothing looks wrong until the NATS resolver directory is
  empty — a rebuilt server, or a restore onto a new host — at which point no
  account JWT is ever published and every client fails with `fetching jwt timed
  out`, because `ReconcileAccounts` is what repopulates the resolver on boot and
  is exactly what cannot run. Fixed by the pb-nats migration that adds the field.

### Added

- `--version` now names the pb-* libraries as well as PocketBase. That is where
  NATS credential minting, Nebula CA issuance, the tenancy collections and the
  audit trail actually live, so "which pb-nats is this" is the second fact any
  credential or authorization bug report needs. A Go library cannot be stamped
  with ldflags, so these are read from the build info — which is why the tags
  below matter:

  ```
  stone-age version v0.2.0
    pocketbase  v0.39.11
    pb-nats     v0.1.0
    pb-nebula   v0.1.0
    pb-tenancy  v0.1.0
    pb-audit    v0.1.0
  ```

### Changed

- **The pb-* libraries are pinned to `v0.1.0` instead of pseudo-versions.** All
  four are now tagged and released, so `go.mod` names releases rather than
  commits and this binary can be upgraded deliberately. No behaviour comes with
  the change: diffing each tag against the pseudo-version it replaced, the only
  non-tooling commits are two `gofmt` passes.
- Each of the four libraries also gained a release pipeline and, where it was
  missing, CI — so a future bump refers to something a reader can find.

## [0.1.0] - 2026-08-21

First tagged release. The platform has been in development and in use for
several months; this tag marks the point at which it is packaged for other
people to run, not the point at which it started working.

### Added

Summarising the state at first tag rather than the path to it:

- **Control plane for NATS and Nebula.** Single Go binary extending PocketBase,
  with the compiled Vue console embedded in it. SQLite for storage, via a pure-Go
  driver, so cross-compilation needs no C toolchain.
- **Multi-tenancy and roles.** Organizations, memberships, invitations, and five
  roles (`owner`, `admin`, `member`, `viewer`, `dashboard`) enforced entirely by
  PocketBase API rules in `schema.json`.
- **NATS operator-mode management.** Operator, account and user JWT provisioning;
  per-organization accounts; roles as permission templates; self-service
  credential rotation; account signing-key management; revocation that actually
  disconnects.
- **Nebula overlay management.** Certificate authorities, networks, lighthouses
  and host certificates, issued per organization.
- **Inventory as identity.** A Thing is simultaneously an inventory record, a
  login, a NATS identity and a mesh node. Deactivating one takes all four away in
  a single operation.
- **Edge nodes.** A `leaf_nodes` identity, the `leaf-sync` agent that mirrors an
  organization's configuration into a NATS leaf node's local JetStream KV, an
  optional in-process leaf node (`leaf-sync run --nats`), and liveness
  heartbeats surfaced in the console.
- **Digital twin.** Two KV buckets per organization with one writer each —
  `twin` for reported state flowing edge-to-hub, `twin_desired` for desired state
  flowing hub-to-edge — with drift shown as the values themselves rather than a
  status word.
- **Dashboards.** Grid-based dashboards with 17 widget types, three data-source
  kinds (subscription, consumer, KV), variable substitution, and a live NATS
  WebSocket connection from the browser.
- **Audit logging** across the tenancy, NATS and Nebula collections, with a
  searchable viewer.
- **Operator branding overlay**, so a deployment can be rebranded without
  rebuilding the frontend.

Added while preparing this tag, and therefore part of it:

- **`UNIQUE (organization, code)`** on `things`, `locations`, `thing_types`,
  `location_types` and `leaf_nodes`. `code` was documented as unique and used as
  one — as a NATS KV key at the edge, as a digital-twin key prefix, as the
  argument to `stone thing get` — while nothing enforced it. The migration sweeps
  for existing duplicates first and refuses with them listed rather than dying on
  a bare "UNIQUE constraint failed". The index is partial, so blank codes are
  still allowed, and it is scoped per organization, because two tenants both
  calling a site "HQ" is the tenancy model working.
- `--version` on the `stone-age` binary, reporting the stamped build version and
  the PocketBase module version it was built against. Both binaries now share one
  version variable (`internal/version.Version`), so one `-ldflags -X` stamps both.
- A CI workflow that builds the console, builds and tests the Go side, and runs
  the authorization suite on every pull request. It also asserts the deliberately
  pinned dependency majors (Tailwind 3, daisyUI 4, TypeScript 6), which had no
  automated guard at all — there is no frontend test runner, so `vue-tsc && vite
  build` stays green while the console renders wrong.
- A Dockerfile and a first-boot entrypoint: one container that seeds itself and
  runs the NATS server in the same process. No compose file, because `serve
  --nats` is why the flag exists.
- A goreleaser config and a release workflow: cross-compiled binaries for both
  commands on linux, darwin and windows (amd64 and arm64), plus a multi-arch
  image on GHCR. `modernc.org/sqlite` is pure Go, so none of this needs a C
  toolchain.
- MIT license, a security policy, and this changelog.

### Fixed

Found by reading the codebase against its own documentation before making the
repository public. Each of these was reproduced before being fixed.

- **A user removed from an organization kept reading that organization's
  inventory.** Every read rule on the inventory collections is
  `organization = @request.auth.current_organization` with no membership branch,
  and nothing cleared `current_organization` when the membership behind it was
  deleted. Their writes stopped (every write branch names a role) but their reads
  did not, and because `users` has no `authRule` they could log out and back in
  and land in the same organization again. `hooks/membership_lifecycle.go` now
  clears the context as part of the membership delete, and
  `scripts/test-authz.sh` reproduces the original exposure.
- **Search looked at the page you were on, not the collection.** Sixteen list
  views filtered the twenty records already on screen, so a match on page three
  answered "No results found". Worst in the audit log, where a false negative has
  consequences. All sixteen now filter server-side, debounced, resetting to page
  one, with the filter reaching the pager buttons too.
- **`userRole` defaulted to `member` when no membership resolved**, which handed
  member capabilities to someone with no organization context and made the
  console offer controls the API refused. It is `null` now.
- **`nats_username` uniqueness was checked globally**, so the second tenant who
  wanted `gateway-01` was refused. A NATS user name only has to be unique within
  its account.
- An organization-name slug collision ("Acme Inc" and "Acme, Inc." both shorten
  to `acme-inc`) surfaced as a generic "failed to create thing". It now says what
  happened and what to do about it.
- `leaf_nodes.code` is frozen after creation, matching how `organization` already
  was — it is the JetStream domain suffix and the KV key prefix the edge has
  already written under, so changing it centrally orphaned the site silently. The
  docs already claimed it was immutable.
- `leaf-sync` now logs when it falls back to keying a record by id, naming the
  duplicated handle. The fallback keeps the mirror correct, which is exactly why
  the underlying data problem was invisible.

### Changed

- `pb_public/index.html` is now tracked as a placeholder, so `go build`,
  `go vet` and `go test` work on a fresh clone without installing Node and
  building the frontend first. `npm run build` overwrites it.
- The README leads with the install rather than the architecture. Measured on a
  clean clone: about two minutes of machine time from `git clone` to a serving
  console with the bus up.
- `scripts/test-authz.sh` grew from 135 to 147 checks, covering the membership
  lifecycle, the code uniqueness constraint, and the frozen leaf-node code.

[Unreleased]: https://github.com/stone-age-io/platform/compare/v0.39.0...HEAD
[0.39.0]: https://github.com/stone-age-io/platform/compare/v0.38.1...v0.39.0
[0.38.1]: https://github.com/stone-age-io/platform/compare/v0.38.0...v0.38.1
[0.38.0]: https://github.com/stone-age-io/platform/compare/v0.37.0...v0.38.0
[0.37.0]: https://github.com/stone-age-io/platform/compare/v0.36.0...v0.37.0
[0.36.0]: https://github.com/stone-age-io/platform/compare/v0.35.0...v0.36.0
[0.35.0]: https://github.com/stone-age-io/platform/compare/v0.34.0...v0.35.0
[0.34.0]: https://github.com/stone-age-io/platform/compare/v0.33.0...v0.34.0
[0.33.0]: https://github.com/stone-age-io/platform/compare/v0.32.0...v0.33.0
[0.32.0]: https://github.com/stone-age-io/platform/compare/v0.31.0...v0.32.0
[0.31.0]: https://github.com/stone-age-io/platform/compare/v0.30.0...v0.31.0
[0.30.0]: https://github.com/stone-age-io/platform/compare/v0.29.0...v0.30.0
[0.29.0]: https://github.com/stone-age-io/platform/compare/v0.28.0...v0.29.0
[0.28.0]: https://github.com/stone-age-io/platform/compare/v0.27.0...v0.28.0
[0.27.0]: https://github.com/stone-age-io/platform/compare/v0.26.0...v0.27.0
[0.26.0]: https://github.com/stone-age-io/platform/compare/v0.25.0...v0.26.0
[0.25.0]: https://github.com/stone-age-io/platform/compare/v0.24.0...v0.25.0
[0.24.0]: https://github.com/stone-age-io/platform/compare/v0.23.0...v0.24.0
[0.23.0]: https://github.com/stone-age-io/platform/compare/v0.22.0...v0.23.0
[0.22.0]: https://github.com/stone-age-io/platform/compare/v0.21.0...v0.22.0
[0.21.0]: https://github.com/stone-age-io/platform/compare/v0.20.2...v0.21.0
[0.20.2]: https://github.com/stone-age-io/platform/compare/v0.20.1...v0.20.2
[0.20.1]: https://github.com/stone-age-io/platform/compare/v0.20.0...v0.20.1
[0.20.0]: https://github.com/stone-age-io/platform/compare/v0.19.1...v0.20.0
[0.19.1]: https://github.com/stone-age-io/platform/compare/v0.19.0...v0.19.1
[0.19.0]: https://github.com/stone-age-io/platform/compare/v0.18.1...v0.19.0
[0.18.1]: https://github.com/stone-age-io/platform/compare/v0.18.0...v0.18.1
[0.18.0]: https://github.com/stone-age-io/platform/compare/v0.17.0...v0.18.0
[0.17.0]: https://github.com/stone-age-io/platform/compare/v0.16.0...v0.17.0
[0.16.0]: https://github.com/stone-age-io/platform/compare/v0.15.0...v0.16.0
[0.15.0]: https://github.com/stone-age-io/platform/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/stone-age-io/platform/compare/v0.13.1...v0.14.0
[0.13.1]: https://github.com/stone-age-io/platform/compare/v0.13.0...v0.13.1
[0.13.0]: https://github.com/stone-age-io/platform/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/stone-age-io/platform/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/stone-age-io/platform/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/stone-age-io/platform/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/stone-age-io/platform/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/stone-age-io/platform/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/stone-age-io/platform/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/stone-age-io/platform/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/stone-age-io/platform/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/stone-age-io/platform/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/stone-age-io/platform/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/stone-age-io/platform/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/stone-age-io/platform/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/stone-age-io/platform/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/stone-age-io/platform/releases/tag/v0.1.0
