# Plan: the whole demo, end to end, from one script

Status: **Phases 1 to 3 done** (`demo/env/`): Phase 3 is the demo-env
workflow, on every push to main, and the README pointers.
Phases 1 and 2 cover the platform, all three
tenant organizations, and the helpdesk in MSP. On a fresh Ubuntu 24.04 box
(2 CPUs, 3 GB), from an empty `demo-env` with downloads cached, `up.sh`
takes 1m44s, and `run.sh --check` starts fifteen processes and passes all
fourteen checks in 1m56s. Phase 0 is half
done: stone-cli v0.14.0 has `stone thing update <code> --reads-inventory`,
and `thing provision` still has no JSON output. The helpdesk's operator
customer is made by `up.sh` instead (Phase 0).

**Changed in implementation:**
- **`proc.sh` replaced `Procfile.tmpl`.** It is one `case` per process, holding
  all of that process's settings. The Procfile `run.sh` writes is only
  `exec proc.sh <name>` lines. Each process waits for the platform and NATS
  before it starts, so starting everything at once cannot stop the runner on
  a refused connection.
- **The rules are linked, not copied**, from `orgs/northwind/rules/` to their
  repositories. An edit is what runs on the next start.
- **goreman comes from `go install`**, because its releases publish no
  checksums. Go's checksum database verifies it instead.
- **The platform comes from its release by default.** A checkout build without
  Node has only the placeholder console page, so `PLATFORM_SRC` also builds
  the console.
- **Everything listens on 127.0.0.1**, because the demo's passwords are public.
  Reach it from another machine with `ssh -L` (`demo/env/README.md`).
- **The check looks for controller heartbeats, not a badge tap.** The access
  rules tap only in business hours, Chicago time, and a run at any other
  time falls outside them.

## The problem

The demo works, but bringing it up is a runbook spread across four READMEs
in three repositories: `demo/rules`, `demo/history`, and access-control's
`demo/` and `demo/rules`. For Northwind alone it is about fifteen steps:

init, seed, `serve --nats`, sign in as Dana, download a creds file from the
console, create the `twin` bucket, create COLDCHAIN, provision HIST-01, tick
**Can read the inventory**, start two Victoria stores, start history, unpack a
Grafana plugin, start Grafana, seed accessd, start accessd and four
controllers (each with its own Thing's creds), start two rule-routers.

Nobody does that twice, so in practice only part of the demo ever runs. And a
cross-repo break goes unnoticed until someone runs it by hand. The 19 December
releases are an example: helpdesk and accessd renamed their Thing Types to
`*-server`, history moved its endpoints under its Thing code, and the
platform's demo README had to follow. No single repository's tests run the
pieces together.

## The shape

Two scripts and a lockfile in `demo/env/`. They are bash, for Linux (WSL or a
VM on a Windows machine), and use only `curl`, `tar`, `sha256sum` and `stone`.

```
demo/env/
  up.sh            one-shot: fetch, lay out, seed, credentials, streams, buckets
  run.sh           writes the Procfile and starts it under a process runner
  proc.sh          how each process is configured, one case per process
  lib.sh           paths, ports and helpers the three share
  versions.lock    tag, asset and sum for every download
```

**`up.sh` is safe to re-run and never wipes anything.** It checks before each
step and skips what is done. Everything it makes is under one directory,
`demo-env/` at the repository root (gitignored), so tearing the demo down is
`rm -rf demo-env`. It never deletes anything itself.

**`run.sh` starts processes and nothing else.** It writes `demo-env/Procfile`
from the template and execs a Procfile runner (`goreman`, which is one Go
binary, pinned in `versions.lock` like everything else). Process supervision
in bash (restarts, log prefixes, killing a process tree on Ctrl-C) is where
scripts like this go wrong, and a runner already does it.

### The layout follows the account boundary

```
demo-env/
  bin/                      every binary, pinned, checksummed
  .config/                  XDG_CONFIG_HOME for stone and nats-cli contexts
  platform/                 pb_data, nats.conf
  orgs/
    northwind/
      console-dana.creds    the two rule-routers only
      rules/                demo/rules/northwind + access-control's demo/rules
      access/               accessd data and creds, four controller creds
      history/              creds, session, vm/, vl/, grafana/
    ironbridge/
      console-marcus.creds
      rules/
    galewind/
      console-sofia.creds
      rules/
    msp/                    the operator org (init --operator-org "MSP")
      helpdesk/             helpdesk data, creds, session
  Procfile
  logs/
```

An organization is a NATS account, so it is also a directory. A process that
starts under `orgs/northwind/` holds a Northwind credential and nothing else.
The rule that `demo/rules/README.md` states in bold (point `--rules` at one
organization's directory, never at the parent) holds automatically here.

The operator org is named `MSP`, so its code is `msp` (`orgCodeFor` in
`bootstrap.go` slugs the name). That matches the helpdesk's staff and Casey,
who are all `@msp.example`.

### Configs read the environment; the script never edits them

Every component already takes its settings from the environment:
rule-router `RR_*`, accessd and the controllers `SA_*`, helpdesk
`HELPDESK_*`, and history plain variables (`services/docs/history.md`). The
configs stay as the files already committed in each repository. `run.sh` only
sets variables on each Procfile line. If the script rewrote YAML with `sed`,
the README and the config that actually runs would drift apart, and the next
person would debug the wrong one.

`demo/history/northwind.env` becomes the defaults for the history line, with
`NATS_CREDS` moved under `demo-env/`.

### Who holds which credential

There are three kinds of process, and each gets its credential a different
way:

| Process | Identity | How |
|---|---|---|
| history, accessd, helpdesk | **its own Thing**, which keeps its creds current from the platform (ADR 0009) | `stone apply --template <repo>/contract/`, `stone thing provision`, then the first start with the password |
| the four access controllers | **their seeded Things** (`ctrl-kc-dc1-1` and the others) | as Dana, read `creds_file` of the `nats_users` row named after the Thing's code, into a file |
| the rule-routers | **the owner's console identity** (`console-dana` and the others) | `stone auth login`, `stone org switch`, `stone nats sync-context`, then copy from `$XDG_CONFIG_HOME/stone/creds/` |

- **Server processes are Things.** accessd used to borrow `console-dana`, and
  access-control's README called that a gap. Its contract now has
  `access-server` and the `accessd` role, and accessd syncs as its own Thing
  (`SA_PLATFORM_*`, access-control `docs/configuration.md` §2.1). The demo
  uses that. `demo-seed` seeds neither the `access-server` type nor the
  `accessd` role, so the contract is applied first.
- **Controllers use a static file.** `demo-seed` gives each controller Thing a
  random password that nobody knows. Reading the creds is enough for a demo,
  and no password reset is needed.
- **rule-router stands in for many devices.** No device role covers all the
  subjects, so it uses the broad `console-operator` identity, which is still
  bounded by the account (`demo/rules/README.md`).

The Things it provisions are `HIST-01` and `ACCESS-01` in Northwind and
`HD-01` in MSP. HIST-01 also gets `stone thing update hist-01
--reads-inventory`.

`XDG_CONFIG_HOME=demo-env/.config` for every `stone` call. On Linux both
`stone`'s own context and the nats-cli context it writes go there
(stone-cli `internal/natsx/paths.go`), so the demo never touches the user's
real `~/.config`.

Each provisioned Thing's password is shown once. `up.sh` writes it to a 0600
file beside the Thing's creds, `run.sh` passes it on the first start only, and
`up.sh` deletes it once the process has saved its session. Only an owner or
admin ever knows a Thing's password (root `CLAUDE.md`), and here the owner is
the script.

### Releases are pinned, and a sibling checkout can stand in

Every component now publishes a Linux tarball with a goreleaser
`checksums.txt`. As of 23 December 2026:

| Component | Repository | Tag | Asset |
|---|---|---|---|
| stone-age | stone-age-io/platform | v0.30.0 | `stone-age_0.30.0_linux_amd64.tar.gz` |
| stone | stone-age-io/stone-cli | v0.14.1 | `stone_0.14.1_linux_amd64.tar.gz` |
| rule-router | skeeeon/rule-router | v0.26.0 | `rule-router_0.26.0_linux_amd64.tar.gz` |
| accessd, access-controller | stone-age-io/access-control | v0.6.1 | `accessd_…`, `access-controller_0.6.1_linux_amd64.tar.gz` |
| helpdesk | stone-age-io/helpdesk | v0.4.2 | `helpdesk_0.4.2_linux_amd64.tar.gz` |
| history | stone-age-io/services | v0.7.0 | `history_0.7.0_linux_amd64.tar.gz` |
| VictoriaMetrics, VictoriaLogs | VictoriaMetrics | v1.151.0, v1.56.0 | the versions services' CI tests against |
| Grafana OSS | grafana | 13.4.0 | tried in `demo/history/README.md` |
| VictoriaLogs data source | VictoriaMetrics/victorialogs-datasource | v0.36.1 | as above |
| goreman | mattn/goreman | latest at Phase 1 | |

`versions.lock` records the sha256 of each asset, not only the tag, so a
re-tagged release is refused. Updating the lock is a commit, like a `go.mod`
bump.

**The platform comes from its release by default, and from this checkout in
the workflow.** The fixtures in `demo/` and the `demo-seed` in the binary
should come from the same commit, but a checkout build needs Node for the
console. So by hand the pinned release is the default and `PLATFORM_SRC=.`
builds this commit, and the workflow always sets it, so it tests the pushed
commit.

For development, an environment variable per component builds it from a
sibling checkout instead:

```bash
RULE_ROUTER_SRC=../rule-router HISTORY_SRC=../services ./demo/env/up.sh
```

`go build -C "$SRC" -o demo-env/bin/<name> ./cmd/<name>`. Without this the
script can only test released code, and testing an unreleased change across
repositories is most of its value.

### Ports

Every PocketBase app listens on 8090 by default. Each takes
`serve --http=<addr>`, so the Procfile sets it:

| | |
|---|---|
| platform | 8090, NATS 4222 / WS 9222 / leaf 7422 |
| accessd | 8091 (its `/metrics` is on the same listener) |
| helpdesk | 8092 |
| history | 8080 (`HTTP_ADDR`) |
| VictoriaMetrics, VictoriaLogs | 8428, 9428 |
| Grafana | 3000 |
| controllers | `SA_METRICS_ENABLED=false`. The example config puts all four on `:2114` |
| rule-routers | metrics off, as `demo/rules/rule-router.yaml` already has it |

## `up.sh`, in order

1. **Fetch.** Download into `demo-env/bin/` and verify each against the
   lockfile. Refuse on a mismatch. Build the platform and anything with a
   `*_SRC` override.
2. **Platform.** `stone-age init --email admin@demo.local --operator-org MSP`
   (password from `STONE_AGE_BOOTSTRAP_PASSWORD`, default `demo1234`). The
   `init` admin is an owner of both System and MSP (`bootstrap.go`,
   `ensureOwnerMembership`). Then `demo-seed --confirm`. Start
   `serve --nats` in the background for the rest of the script.
3. **Wait for the accounts, by polling, never by sleeping.** For up to 30s
   after `serve --nats` starts, pb-nats is in bootstrap mode and no account
   reaches NATS (`plans/e2e-suite.md`, "Found in Phase 0"). Poll a
   `stone nats pub` as Dana until it succeeds, with a 60s limit.
4. **Per organization.** Sign in as its owner, write the rule-router creds,
   copy its rules, create `twin` (`stone kv bucket create twin`).
5. **Northwind's extras.**
   - COLDCHAIN: `stone js stream create COLDCHAIN --config demo/history/coldchain.json`.
   - The services and access-control contracts, then HIST-01 and ACCESS-01,
     and `--reads-inventory` on HIST-01.
   - The four controller creds files.
   - `accessd migrate up`, `accessd demo-seed --confirm`.
   - The store directories and the Grafana plugin.
6. **MSP.** Sign in as the `init` admin. The helpdesk contract and the
   demo's own `msp-console` role (`demo/env/msp/`), a `console-admin`
   identity linked to the admin's membership, HD-01,
   `helpdesk seed-demo --confirm`, and the `msp` customer through the
   helpdesk API as Maya, from a helpdesk started without NATS for it.
7. **Stop `serve`**, write the Procfile, and print what `run.sh` will start
   and the logins.

Nothing here needs the `nats` CLI: `stone js stream create --config` takes
the same JSON, and `stone kv bucket create` makes the bucket.

## `run.sh` and the check

`run.sh` starts: platform, one rule-router per tenant organization and the
access rule-router, accessd, four controllers, VictoriaMetrics, VictoriaLogs,
history, Grafana and the helpdesk. That is fifteen processes.

The access rule-router uses `demo/rules/rule-router.yaml` from this
repository. Access-control's demo pages name `config/rule-scheduler.yaml`,
which is rule-router's own example config, in rule-router's repository. They
now say so, with a path to a rule-router checkout beside access-control.

`run.sh --check` starts them, then waits for each of these, and exits non-zero
on any miss:

- `/api/ready` on the platform and accessd
- each organization's rule-router, in its own account:
  `temp-probe.TP-001.telemetry.temperature`, `power-meter.PM-001.heartbeat`
  and `turbine-ctl.TC-114.telemetry.generation`. PM-001's readings follow the
  shift, so a weekend afternoon has none; its heartbeat runs at all hours
- heartbeats from all four controllers
- history's `/api/ready`: every check `ok`, and an inventory with as many
  Things as `stone thing ls` shows Dana. That is 61, not the 60 in
  `demo/history/README.md`, because up.sh also provisions ACCESS-01. It is
  counted rather than written down, because the seed's count moves.
- `thing_celsius` in VictoriaMetrics, and events in VictoriaLogs
- an answer on `history.HIST-01.cmd.metrics.query` (the subject moved under
  the Thing code in services v0.7.0)
- Grafana's `/api/health`
- the helpdesk's `/api/ready`, with `nats_ingest` `ok`
- a ticket Dana publishes on `helpdesk.cmd.tickets.create` in Northwind
  crosses the managed-org export into MSP and is filed under `northwind`
- a ticket the admin publishes in MSP is filed under `msp`

Each ticket check publishes again on each try, with a `dedupe_key`, so a
repeat counts on the first ticket rather than opening another.

Not a badge tap: the access rules tap only in business hours, Chicago time.

### Found in Phase 1

- **`stone js bucket` is not a command, and stone exited 0 for it.** The
  bucket commands are `stone kv bucket`. Cobra prints a group's help and
  returns nil for an unknown word below the root, so `up.sh` took
  `js bucket info twin` for "the bucket exists" and never made it. Fixed in
  stone-cli v0.14.1: an unknown word under a group exits 1.
- **rule-router finds no rules through a link.** It walks `--rules` without
  following a symbolic link at its root. `proc.sh` passes the link resolved.
- **history's credential keeper does not create its directory**, and retries
  every 30s with `no such file or directory`. accessd creates its own.
  `up.sh` makes `history/creds/` with mode 700. Fixed in services (unreleased):
  history and the watchdog make their own directories, as accessd does.
  creds-keeper still makes none, on purpose, because it writes credentials for
  another program. `up.sh` keeps its line until the lock pins that release.
- **goreman keeps running when one process exits.** A rule-router that died at
  start left the other ten running, and only the check noticed.

### Found in Phase 2

- **The fourth account got no JetStream, and only the platform's log said
  so.** The platform gives every account a 5 GiB JetStream ceiling, and
  nats-server reserves each account's ceiling from its own, which is 75% of
  the free disk. The box had 22 GB free, so 16.5 GB: three tenants took
  15 GiB, and `msp` was refused with `insufficient storage resources
  available`. The helpdesk saw `no responders`. `lib.sh` sets
  `STONE_AGE_NATS_DEFAULT_LIMITS_MAX_JETSTREAM_DISK_STORAGE` to 2 GiB, which
  applies when an account is made. For the platform itself: a host with
  little disk and many organizations hits this silently. The readiness
  check `nats_jetstream_reservations` (v0.29.0) now warns when the
  accounts' ceilings add up to more than the server's. Platform v0.30.0
  lowers the default to 1 GiB, so `lib.sh` no longer sets it. `COLDCHAIN`
  went from 1 GiB to 256 MiB with it: NATS takes a stream's whole
  `max_bytes` from the account's limit, so at 1 GiB no other stream or
  bucket fitted beside it.
- **The helpdesk set up its streams once and never again**, and reported
  `nats_ingest` `ok` while no ticket could arrive. Fixed in helpdesk
  v0.4.1, which the demo pins: it retries each setup until it succeeds, and `nats_ingest`
  warns while connected with no ticket consumer. Tested against a
  nats-server restarted with JetStream on: v0.4.0 never recovered, the fix
  did in 6s. The demo's check asks for `nats_ingest` `ok`.
- **The platform makes no NATS identity for the init admin** in the operator
  org. demo-seed makes one for each tenant owner. `up.sh` makes
  `console-admin` with `msp-console`: subscribe `helpdesk.>`, publish only
  `helpdesk.cmd.tickets.>`, because in the operator org a publish on
  `helpdesk.*.cmd.>` files a ticket as any managed organization (the
  helpdesk contract's README). `stone nats-user create` makes an identity
  inactive unless given `--active=true`.
- **`stone auth login` sets up the NATS context only for a membership that
  already has an identity.** The admin's is linked after it, so `up.sh` runs
  `nats sync-context` before it waits on the account.
- **A core publish refused for permissions still exits 0**, because NATS
  reports the refusal asynchronously. The account wait proves a connection
  and nothing more, so it publishes on `_INBOX.`, which every role here has.
- **`stone org get` is not a command**, and v0.14.0 exits 0 for it (fixed in
  stone-cli v0.14.1). `up.sh` reads `org ls -o json`.

That is the cross-repo test. It is what keeps the script from rotting: if it
does not run on its own, it will be broken by the next ADR and nobody will
know. It is `.github/workflows/demo-env.yml` (Phase 3), on every push to
main, beside CI rather than inside its 11 minutes.

**Not nightly.** Phase 3 first ran it on a schedule. But every input is
pinned, so the only thing that changes between runs is a commit here, and a
nightly run only tested those commits hours later. A schedule earns its place
only by building the other repositories from their `main` branches, which a
push here cannot see. Add that if cross-repo breaks keep reaching releases.

## Deliberately not built

- **Ansible.** It is for many hosts. This is one laptop or one VM.
- **A Go program.** A binary to version and release, for what is a sequence
  of commands. Reconsider only if `up.sh` grows real logic: retries, JSON
  parsing, branching on versions.
- **Docker Compose.** Every process here is already a single static binary
  with a release, so containers add an image per component and nothing else.
- **Cameras.** They need a real DVR. They stay a README.
- **Ironbridge and Galewind history.** `demo/history/README.md` keeps it to
  Northwind, and so does this. Add it when someone asks.
- **Platform sync for the controllers.** Their seeded passwords are random,
  and a static creds file is enough for a demo.
- **A reset command.** `rm -rf demo-env` is the reset, and it should stay
  something you type on purpose.
- **Windows parity.** No PowerShell version.

## The READMEs

Each README keeps its manual steps, under a first line that says `up.sh`
does them. The manual steps explain what happens. The script is what you run.
Where the two disagree, the script is right, because it is the one that runs
on every push.

## Phases

0. **Prerequisites in the sibling repositories**, each its own commit there:
   - ~~stone-cli: `reads_inventory` as a `things` field.~~ Done in v0.14.0.
   - stone-cli: `-o json` on `stone thing provision`, so the script reads the
     password without parsing the human output. Until then, `up.sh` reads the
     `password:` line.
   - ~~helpdesk: a `customers` row for the operator org.~~ `up.sh` makes it
     through the helpdesk API as a staff admin, which needs no helpdesk
     release. A `seed-demo --operator-code msp` flag would drop about fifteen
     lines from `up.sh`, if wanted later.
   - ~~access-control: the `config/rule-scheduler.yaml` reference in
     `demo/rules/README.md`.~~ Not missing: it is rule-router's own config.
     The demo pages now say whose file it is (Phase 3).
1. **Northwind end to end.** Platform, rules, `twin`, COLDCHAIN, history,
   Victoria, Grafana, accessd and its controllers. This is the hardest
   organization, and the other two are a subset of it.
2. **Ironbridge, Galewind, MSP and the helpdesk.** Done. The first two are
   only creds plus rules.
3. **`--check` and the workflow.** Done. `.github/workflows/demo-env.yml`
   runs `up.sh` and `run.sh --check` on a fresh runner for every push to
   main, with the platform built from the pushed commit and the download
   cache keyed on `versions.lock`. The four demo READMEs, here and in access-control, open
   by saying the script does their steps.

## Answered

Checked against the code on 19 December 2026, after pulling every repository.

- **Does history have a release?** Yes. services v0.7.0 publishes `history`
  (and `watchdog`, `creds-keeper`) for linux amd64 and arm64, with
  `checksums.txt`. `HISTORY_SRC` is optional.
- **Who owns the operator org after `init`?** The `init` admin, as `owner`.
  `bootstrap.go` calls `ensureOwnerMembership` for System and for the operator
  org, and sets the operator org as the admin's current organization. Casey is
  `is_operator` and a member of the three tenant orgs, not of the operator org.
- **Can Dana read the controllers' `creds_file`?** Yes. Branch 1 of the
  `nats_users` list and view rules gives an owner or admin every row in the
  active organization, and `creds_file` is not hidden. A Thing's NATS
  username is its code (`internal/demoseed/seed.go`, `natsUser`).
- **Ports.** accessd and helpdesk are PocketBase apps and take
  `serve --http`. Two collisions the note did not foresee: the controllers'
  metrics port, and the missing access rule-router config (both above).

- **The order of first starts.** None is needed. history tries a missing
  stream again every `RetryDelay` and reports it in its `streams` check
  (services `history/ingest.go`, `consume`). So history may start before
  accessd has created `ACC_EVENTS`, and `--check` only waits.
- **Does access-control's contract agree with what `demo-seed` wrote?** Yes.
  The dry run on a fresh seed: "would create 3, would update 0, unchanged
  15". The three are the `access-server` type and the `accessd` and
  `access-controller` roles, which the seed does not carry. `up.sh` keeps the
  dry run in `logs/up-apply.log`, so a future drift shows there.
