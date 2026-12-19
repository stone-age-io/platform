# The whole demo, from one script

`up.sh` sets everything up, and `run.sh` starts it. Between them they do
what the other READMEs under `demo/` describe step by step, for the platform
and Northwind. Ironbridge, Galewind and the helpdesk come next
([plans/demo-env.md](../../plans/demo-env.md), Phase 2).

```bash
demo/env/up.sh             # downloads, seeds, credentials, streams, Things
demo/env/run.sh            # starts 12 processes; Ctrl-C stops them all
demo/env/run.sh --check    # starts them, checks end to end, stops
```

Linux on amd64 only: a VM, a box over SSH, or WSL. It needs `curl`, `tar`,
`git`, `jq`, `sha256sum`, `sha1sum` and Go. The first run downloads about
700 MB, most of it Grafana.

## What you get

| | | Sign in as |
|---|---|---|
| Console | <http://127.0.0.1:8090> | `dana@northwind.example` / `demo1234` |
| accessd | <http://127.0.0.1:8091> | `admin@local.dev` / `demo1234` |
| Grafana | <http://127.0.0.1:3000> | `admin` / `demo1234` |
| History | <http://127.0.0.1:8080/api/ready> | |

Every seeded login uses `demo1234`. So does the platform's admin,
`admin@demo.local`, who owns System and the operator organization `MSP`.

Everything listens on 127.0.0.1, because those passwords are public. From
another machine, forward the ports:

```bash
ssh -L 8090:127.0.0.1:8090 -L 9222:127.0.0.1:9222 -L 8091:127.0.0.1:8091 \
    -L 3000:127.0.0.1:3000 demo-box
```

9222 is NATS over WebSocket, for the console's live widgets.

## Where things are

Everything up.sh makes is under `demo-env/` at the repository root
(gitignored). One folder per organization, because an organization is a NATS
account:

```
demo-env/
  bin/          every binary, pinned in versions.lock
  platform/     pb_data, nats.conf
  orgs/northwind/
    console-dana.creds        the rule-routers' credential
    HIST-01.identity, ACCESS-01.identity
    rules/telemetry -> demo/rules/northwind
    rules/access    -> access-control's demo/rules
    access/         accessd's data and creds, one folder per controller
    history/        creds, VictoriaMetrics, VictoriaLogs, Grafana data
  secrets/      Thing passwords, until each service's first start
  logs/
```

**To start again, `rm -rf demo-env`.** Nothing in the scripts deletes data.

## How it is put together

- **`up.sh` is safe to run again.** Each step checks first and skips what is
  done.
- **`proc.sh` says how every process is configured**, by environment variable
  over the config files the repositories already commit. Nothing edits a
  config file. `run.sh` only writes a Procfile of `exec proc.sh <name>` lines.
- **Each service signs in as its own Thing.** history is `HIST-01` and accessd
  is `ACCESS-01`, provisioned by up.sh with their repositories' contracts.
  Each Thing's password is used on its first start only. The controllers use
  the credentials demo-seed gave their Things, and the rule-routers use
  Dana's console credential.
- **The rules are links**, so an edit in `demo/rules/northwind` is what runs
  on the next start.

## Building from a checkout

By default every binary is the release pinned in `versions.lock`, verified
against its sum. Set a repository's variable to build it from a checkout
instead:

```bash
RULE_ROUTER_SRC=../rule-router SERVICES_SRC=../services demo/env/up.sh
```

| Variable | Builds |
|---|---|
| `PLATFORM_SRC` | `stone-age`, console included (needs npm) |
| `STONE_CLI_SRC` | `stone` |
| `RULE_ROUTER_SRC` | `rule-router` |
| `ACCESS_CONTROL_SRC` | `accessd`, `access-controller`, and the contract and rules |
| `SERVICES_SRC` | `history`, and its contract |

To move a pin, change its line in `versions.lock` with the sum from the
release's own checksums file, and commit it.

## The check

`run.sh --check` proves the pieces work together:

- The platform and accessd are ready.
- `temp-probe.TP-001.telemetry.temperature` is heard.
- All four controllers heartbeat.
- History reads its streams and an inventory of 60 Things.
- VictoriaMetrics holds `thing_celsius` and VictoriaLogs holds events.
- History answers on `history.HIST-01.cmd.metrics.query`.
- Grafana is up.

It does not wait for a badge tap: the access rules tap only in business hours,
Chicago time.
