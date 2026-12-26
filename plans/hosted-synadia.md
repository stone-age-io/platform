# Plan: Synadia Cloud as the NATS backend

Status, 2026-12-26: **phase 0 done**, every check of the spike passes against the
real service (`pb-synadia/spike`, free plan). **Phase 1 built** in pb-nats, not
released. **Phase 2 built** in the platform, not released: it needs the pb-nats
release first. **Phase 3 built** for the platform's part. All are tested against
a fake API only. Phase 4: the trial steps are written, not
run. The container start script was run for both backends; the image build was
not (it needs Docker, and pb-nats released).

## Why

Someone who wants to try the platform, or run it for one company, should not
have to run a NATS server first. With Synadia Cloud as the backend, setup is a
token and a system ID.

There will be two flavors of one product:

| | Self-operated (today) | Hosted |
|---|---|---|
| Who runs NATS | you | Synadia |
| Good for | MSPs, large fleets that connect directly | getting started, one company, a few organizations |
| Limits | your hardware | the Synadia plan |

**One NATS account per organization in both.** One organization is the small
case of the same design.

## The shape

**One library, pb-nats, with two ways to push account state.** pb-synadia is
retired.

A user JWT needs only an account signing key, and pb-nats already signs user
JWTs locally. Only changes to an *account* have to reach the server. So:

| | Self-operated | Hosted |
|---|---|---|
| Operator, `$SYS` account and user records | made at first boot | the same, used for edge sites only |
| Account key and signing key | made locally | made by Synadia. We store the public key and the signing key's seed |
| User JWTs, roles, creds, device-held keys | pb-nats | **the same code** |
| `nats_accounts.jwt` | signed by our operator, pushed to the server | signed by our operator, served to edge sites, never pushed |
| Push a revocation | the account JWT, over `$SYS` | one API call for each revoked key |
| Suspend an organization | withdraw the account | disable its signing key |
| Delete an account | withdraw the account | delete it at Synadia |
| Retry | the publish queue | the publish queue |

**The local operator stays.** This is what keeps the change small. Synadia does
not give out its operator JWT, but a leaf does not need it. The leaf trusts our
operator, whose copy of the account JWT names the same account key, signing key
and revocations. So `bootstrap`, `GET /api/me/leaf-config`,
`GET /api/me/account-jwt` and the agent should not change.

**Suspending an organization behaves as it does today.** It disconnects from the
hub, the same credentials work again afterwards, and an edge site keeps working
locally, because the copy we sign does not change.

## What the spike proved

On the free plan, 2026-12-26:

- A user signed locally with an unscoped, programmatic signing key connects, and
  its permissions are enforced.
- Synadia makes the signing key and returns the seed once. It ignores a seed we
  send.
- Revoking one user disconnects it within about a second and does not affect
  others.
- Disabling the signing key disconnects everyone in 200 ms. Enabling it brings
  the same credentials back, and a revoked user stays out.
- Updating the account with a `*` revocation is accepted and cuts nobody off. Do
  not use it.
- A leaf that trusts our own operator links to the hub, messages cross both
  ways, and a device logs in at the leaf.
- A WebSocket client logs in at `wss://connect.ngs.global` with another site's
  `Origin` header. It was a Go client, so the console in a real browser is still
  to be tried (phase 4).
- Twins sync over the leaf link: the site creates both hub buckets, mirrors
  `twin_desired` down and writes `twin` up. The hub's JetStream domain is `ngs`.
- The hub reaches the leaf's own JetStream by its domain.
- `$SYS.REQ.ACCOUNT.PING.CONNZ` answers inside the account and lists the leaf by
  its name, so site liveness works.
- Account limits come from the plan. A higher value is refused, and so are the
  flat JetStream limits that pb-nats uses.
- Every stream and bucket must set max bytes (error 10113 without it).
- The account seed cannot be exported (403).

## Decisions

1. **The backend is chosen for the whole install, at first setup.** Not per
   organization, and not switchable. pb-nats refuses to start when the setting
   and the stored accounts disagree.
2. **Hosted may do less, but it never does the same thing differently.**
3. **Hosted pushes no limits.** The plan sets them. The `max_*` fields still
   count at edge sites, whose leaf preloads the account JWT signed here.
4. **An account that Synadia refuses is not created here either.** The operator
   sees Synadia's message, for example that the plan is full. Saving the
   organization again retries, as it does today.
5. **All Synadia code is in one pb-nats folder**, the only importer of their SDK.
   Their API is marked beta.

### Not in the first version

Hosted refuses these with a clear error, and the console hides them:

- Managed organizations (`helpdesk.>`), and any account export or import. These
  need Synadia's own export API and activation tokens.
- Rotating, adding or removing an account signing key. **`rotate_keys` is the
  first follow-up:** after a stolen database it is the only way to cut off a
  copied signing key and still have a working organization.
- `nats export` and `serve --nats`. There is no server to configure.

Not planned: auth callout, a change of backend on an existing install, and
per-organization limits.

## Still open

What one account gets on Starter: connections, subscriptions, streams and leaf
nodes. Read it from an account on that plan, or ask Synadia. It decides which
plan we recommend, not whether to build this.

## Phases

### Phase 0: finish the spike (done)

The browser login, the twins and the site status were added to the spike and
passed. Results above.

### Phase 1: pb-nats (built, not released)

Differences from the text below, and what phase 2 needs:

- The two Synadia ids on `nats_accounts` cannot be written, in both flavors. A
  tenant that could edit them could suspend another organization's account.
- `pbnats.CheckSynadia(ctx, options)` is the readiness check, and
  `CommandOptions.Synadia` makes `nats export` refuse. Pass it.
- An account must not be created inside a database transaction: the API calls
  would hold the write lock.
- A failed create deletes the Synadia account at once. If that fails too, the error
  names the account to delete by hand.
- Two calls it makes were never tried against the real service: reading a key
  group and reading the system. The live test in phase 4 must cover both.


- **Options**: `Synadia { SystemID, APIToken, BaseURL }`. Set means hosted.
- **New `internal/synadia`**: create and delete an account, create the key group,
  enable or disable it, list and add revocations, read the system.
- **New fields**: `synadia_account_id` and `synadia_key_group_id` on
  `nats_accounts`, and `synadia_account_id` on `nats_publish_queue`, because a
  queued delete outlives its account row. Each needs its `ensure*Fields` pass in
  the same commit.
- **Create** happens in `OnRecordCreate`, before the row is saved, so a refusal
  stops the save. If the key group or the save then fails, delete the Synadia
  account again. Do not leave one behind using a plan slot.
- **Publish** (`processQueueRecord`, the branch point): an active account gets
  its key enabled and its missing revocations added. An inactive one gets its
  key disabled. A deleted one is deleted at Synadia.
- **An outage must not use up the ten attempts.** Self-operated waits in
  bootstrap mode while NATS is down. Hosted has no such state, so ten failures
  at 30 seconds would drop a pending revocation after five minutes. Treat no
  answer, a 429 and a 5xx as "wait", and count only real refusals.
- **Do not start** the `$SYS` connection.
- **Refuse** the key triggers, exports and imports listed above.
- **Tests**: the spike's fake API moves here. It is a real nats-server behind a
  few endpoints. Cover create refused, create half done, revoke, suspend and
  restore, delete, and an outage longer than ten attempts.

Every existing test must pass unchanged. That is the check that self-operated
installs are not affected.

### Phase 2: platform (built, not released)

Differences from the text below:

- The shipped `config.yaml` now leaves the addresses empty, and empty means the
  default for the backend. A `hub` that is still set gets a warning at start.
- `init` marks itself done with a file in the data directory. An existing
  operator user was not proof: `bootstrap` creates it before the step that a full
  plan stops.
- `demo-seed` is refused too, because its organizations are managed.
- `nats_reachable` stays, as a warning.
- **`go.mod` still names pb-nats v0.5.4, so the platform does not build until
  pb-nats is released.** Until then, build with a `go.work` outside the
  repository that uses both folders. Do not commit the platform part to `main`
  before that.
- It found two faults in phase 1, both fixed in pb-nats: it did not build with
  the platform's PocketBase 0.43, and it sent the local system account to
  Synadia.

- **Config**: `nats.synadia.system_id` and `nats.synadia.api_token`, with the
  usual `STONE_AGE_*` overrides. The token controls the operator's whole Synadia
  team, so document the environment variable and never log it.
- **Default addresses** when hosted and not set: `nats.server_url`
  `tls://connect.ngs.global`, `nats.websocket_urls` `wss://connect.ngs.global`,
  `nats.leaf_url` `tls://connect.ngs.global:7422` and `nats.jetstream_domain`
  `ngs`. The shipped `config.yaml` already sets `jetstream_domain: "hub"`, so
  "not set" is not enough there: twins would fail with the wrong domain.
- **Migration** for the two `nats_accounts` fields. They are hidden, and no API
  rule changes.
- **`init`**: skip `nats export`. Hosted has no `nats.conf`, so an existing
  operator user means "already initialized". Say that a separate operator
  organization uses up one account.
- **Refuse `managed`** on an organization, and `serve --nats`.
- **Readiness**: a check that the API answers with this token replaces
  `nats_trust` and `nats_jetstream_reservations`.
- **`GET /api/client-config`** says which backend this is. The console hides
  managed organizations, exports, imports and account limits, and says that
  deleting an account also deletes its streams.
- **Docs**: a hosted setup page, and a table of what differs.

### Phase 3: stream sizes (platform part built, other repos open)

In the platform: `ui/src/utils/maxBytes.ts`. The twin buckets get 256 MiB when
the account asks for a size, and the forms say what to fill in. Checked on a real
nats-server with `max_bytes_required`, and on one without: there, nothing gets a
size. It found that the console never offered to create a missing twin bucket,
hosted or not, because the NATS client's `open()` does not ask the server.

Synadia refuses a stream or bucket without max bytes. These create one:

| Repo | What |
|---|---|
| platform | the twin buckets (`useNatsKv.ts`), and the stream and bucket forms when the size is blank |
| access-control | the policy bucket and the event stream (`natsx.go`) |
| rule-router | the rules bucket (`rule_kv_manager.go`) and `rule-cli` |
| helpdesk | its streams (`streams.go`) |
| services | the watchdog bucket (`store.go`) |
| stone CLI | the twin buckets, which it can create too. Not checked yet |
| kiosk | its stream and buckets (`consumer.go`, `kvx.go`) |

**Do not add a default size for everyone.** Several of these use
`CreateOrUpdate`, so a new default would also cap streams that exist today, and a
capped stream deletes its oldest messages.

Instead: try as today, and on error 10113 try again with a size. If the stream
already exists, use the size it has. Self-operated installs never reach the
second attempt. The forms only need to show the reason and ask for a size.

The agent needs nothing here. It also tries to create the two twin buckets at the
hub, sends no size and is refused, then retries every minute. So the console must
make both: Initialize Bucket does, and so does saving a desired value.

Only the platform's part is needed for the first release. The others can follow
when someone uses them on hosted.

### Phase 4: try it for real, then release

**Steps: `hosted-synadia-trial.md`.** Rehearsed end to end on 2026-12-26 against
a stand-in with a real nats-server, edge site included. Not yet run on Synadia.

On a real plan: a fresh `init`, the console in a browser, one directly connected
device, one edge site with twins, then suspend and restore the organization.
Release pb-nats first, then the platform. Archive pb-synadia.

## Upkeep

- Normal CI uses the fake API and needs no Synadia account.
- **Run `TestSynadiaLive` in pb-nats before each release that touches this code.**
  It replaces the spike, which tested its own copy of the API calls; this drives
  pb-nats itself. It needs a token and one free account slot, and cleans up after
  itself. CI runs the same checks against the fake API.
- A new account feature starts with one question: does hosted support it, or
  refuse it? Never leave it silently doing nothing.

## Costs to be honest about

- **The plan limits are real.** One account on the free plan got 5 connections,
  50 subscriptions, 5 streams and 1 leaf node. That is a trial, not a site.
- **Leaving hosted means new credentials for every device**, because the account
  key stays with Synadia. Ask them whether a paid plan or another token
  permission changes the 403.
- **Deleting a hosted account deletes its data.** Self-operated only withdraws
  the account.
- While Synadia's API is down, no organization can be created, and revocations
  wait. Connected devices, and new users in existing accounts, are not affected.

## Effort

| Phase | New code | Claude's time |
|---|---:|---:|
| 1. pb-nats | ~600 lines with tests | ~40 min |
| 2. Platform | ~400 lines with tests | ~50 min with the full test runs |
| 3. Stream sizes, platform only | ~60 lines | ~10 min |
| 3. Stream sizes, the other five repos | ~150 lines | ~30 min |

These are estimates. They leave out review, and the trial in phase 4, which
needs a person with a real device and an edge site.
