# History for the Northwind demo

[`demo/env/up.sh`](../env/README.md) and `run.sh` do every step on this page,
on one Linux box, with the rest of the demo. This page says what those steps
are and why. Where the two disagree, the script is right: it runs on every push.

Keeps Northwind's readings, events and twin values, so a chart can reach back
further than a stream holds and a report can group by location. It is one
stream, one VictoriaMetrics, one VictoriaLogs and one history service, all for
Northwind, and a Grafana that reads both stores. Ironbridge and Galewind have
none here. Each would get its own set.

```
coldchain.json   the stream: telemetry and events of the cold-chain kinds
scrape.yaml      VictoriaMetrics scrapes history's /inventory and /metrics
northwind.env    the history service's settings
grafana/         Grafana's data sources and two dashboards (step 5)
```

```
rules ──► COLDCHAIN ──┐                      ┌──► VictoriaMetrics :8428 ◄── scrapes /inventory
                      ├──► history :8080 ────┤
twin bucket ──────────┘                      └──► VictoriaLogs :9428
```

What the service stores and the endpoints it answers on are in
[docs/history.md](https://github.com/stone-age-io/services/blob/main/docs/history.md)
in the services repository. Why it works this way is in
[ADR 0010](https://github.com/stone-age-io/platform-docs/blob/main/docs/decisions/0010-history-service.md).

## What has to be running

The platform with `serve --nats` on a fresh `demo-seed`, the Northwind rules,
and the `twin` bucket, as in [../rules](../rules/README.md). Run the commands
below from the platform repository root, with the services repository beside
it. They use `console-dana.creds` (../rules, "Which credential") and the
`stone` CLI signed in as `dana@northwind.example`.

## Run it

**1. The stream.**

```bash
nats stream add --config demo/history/coldchain.json --creds console-dana.creds
```

It holds `telemetry` and `evt` for the kinds the Northwind rules publish. It
never holds `heartbeat` or `cmd`: a stream on a `cmd` subject answers every
request with its own ack, ahead of the device. Its seven-day `max_age` is how
long a store can be down before the history has a gap. The rules put about 55
messages a minute in it, about 80 MB over seven days. Its `max_bytes` is
256 MiB, and NATS takes all of it from the organization's JetStream limit
(1 GiB by default) when the stream is created.

**2. The history Thing.** The services contract adds the `history` Thing Type
and NATS role. Then provision the Thing:

```bash
stone org switch northwind
stone apply --template ../services/contract/
stone thing provision --code HIST-01 --name History --type history --nats-mode auto --nats-role history
```

`provision` prints the Thing's password once. Keep it for step 4. Then, as
Dana in the console, open HIST-01's edit page and tick **Can read the
inventory**. Without it the platform refuses the inventory call, and the
service's `inventory` check fails.

**3. The stores**, each with its own data folder:

```bash
victoria-metrics-prod -storageDataPath=history-data/northwind/vm -retentionPeriod=13M \
  -dedup.minScrapeInterval=1ms -promscrape.config=demo/history/scrape.yaml
victoria-logs-prod -storageDataPath=history-data/northwind/vl -retentionPeriod=90d
```

`-dedup.minScrapeInterval=1ms` is required. A batch that the service writes
twice after a crash is then stored once. To remove Northwind's history, stop
both and delete `history-data/northwind`.

**4. The service**, built from the services repository:

```bash
go build -C ../services -o "$PWD/history" ./cmd/history
set -a; . demo/history/northwind.env; set +a
PLATFORM_PASSWORD='<from step 2>' ./history
```

The first start signs in as HIST-01, writes its creds and its session beside
`NATS_CREDS`, and reads each stream from its first message. Later starts need
no password.

```bash
curl -s localhost:8080/api/ready
```

Every check is `ok` within a few seconds, and `inventory` reports 60 things
and 11 locations.

`/inventory` and `/metrics` are open here. Outside a laptop, set
`METRICS_TOKEN` on the service and add it to `scrape.yaml`.

**5. Grafana**, with the VictoriaLogs data source plugin. Grafana's own
Prometheus data source reads VictoriaMetrics. Unpack the plugin into a folder
of its own, under `history-data` so that git ignores it:

```bash
curl -sL -o history-data/vl-plugin.zip \
  https://github.com/VictoriaMetrics/victorialogs-datasource/releases/download/v0.36.1/victoriametrics-logs-datasource-v0.36.1.zip
unzip -q history-data/vl-plugin.zip -d history-data/grafana-plugins
```

Then start Grafana with this folder's provisioning:

```bash
GF_PATHS_PROVISIONING="$PWD/demo/history/grafana" \
GF_PATHS_DATA="$PWD/history-data/northwind/grafana" \
GF_PATHS_PLUGINS="$PWD/history-data/grafana-plugins" \
  grafana server --homepath <where Grafana is installed>
```

Open <http://localhost:3000> and sign in as `admin` with the password
`admin`. Grafana then asks for a new one. Both dashboards are in the
**Northwind** folder. Tried with Grafana OSS 13.4.0 and the plugin v0.36.1.
At start Grafana logs two errors, for the `plugins` and `alerting` folders
that `grafana/` does not have. Both are harmless.

## What you should see

The VictoriaMetrics UI is at <http://localhost:8428/vmui/>, and the
VictoriaLogs UI is at <http://localhost:9428/select/vmui/>.

### Readings

```
thing_celsius
```

Eleven series: nine probes and both reefers. TP-005 adds a twelfth, its
excursion, every 47 minutes.

```
thing_celsius - thing_setpoint_c
```

Drift from setpoint puts freezers and chillers on one line. Each probe
publishes its setpoint beside its reading.

```
thing_percent < 25
```

One series: TP-005, at 18 to 20%.

### By location

A reading carries `org`, `kind` and `thing`. The inventory carries the rest, in
one `stone_thing_info` series per Thing. Join on `(org, thing)`:

```
avg by (location) (
  thing_celsius
    * on(org, thing) group_left(name, location, location_path)
      default_rollup(stone_thing_info[2m] @ now())
)
```

Six locations: four zones and two trailers. `@ now()` joins on where each Thing
is now, so a Thing that moved shows its whole history under its new place.
`[2m]` is two inventory scrapes. Without it, a graph whose step is under a
minute finds no inventory and draws nothing.

Everything under one site:

```
thing_celsius
  * on(org, thing) group_left(name, location)
    default_rollup(stone_thing_info{location_path=~".*/KC-DC1/.*"}[2m] @ now())
```

### Twin values

```
twin_setpoint
```

The reefers' setpoints in force. A value that is not a number, such as
GW-KC-01's `status`, is an event instead: `kind:twin prop:status`.

### Events

LogsQL, in the VictoriaLogs UI:

```
kind:door-sensor
kind:wms-connector event:loaded
kind:reefer-unit
kind:twin prop:status
```

A record is the payload plus `kind`, `code`, `org`, `subject` and `msg_id`.

### In Grafana

**Northwind readings** charts temperature, the average by location, drift from
setpoint and battery, and lists the Things under the picked **Location**. Pick
`/KC-DC1/` for the Kansas City site and everything under it. Each chart joins
as above, on what is under that path now:

```
thing_celsius
  * on(org, thing) group_left(name)
    default_rollup(stone_thing_info{location_path=~"$path.*"}[2m] @ now())
```

**Northwind events** shows the events of everything under the picked location.
VictoriaLogs cannot join, so two hidden variables list the Thing codes and the
location codes under it, from the inventory in VictoriaMetrics, and the events
query filters by them:

```
(code:in($things) or code:in($locations)) $filter
```

Pick `/TRL-1180/` and only REEFER-1180's events are left. **Filter**
takes more LogsQL, such as `kind:door-sensor`. The bar chart counts each event
once, by `msg_id` and time, because a redelivered event is stored twice.

The dashboards are files: Grafana reads this folder again within seconds, and
does not save changes made in its editor.

### Over NATS

Anything whose NATS role allows it asks the service the same questions over
NATS, such as a script, a rule or a wall screen:

```bash
nats req --creds console-dana.creds history.HIST-01.cmd.metrics.query '{"query": "thing_celsius{thing=\"TP-001\"}"}'
nats req --creds console-dana.creds history.HIST-01.cmd.events.query \
  "{\"query\": \"kind:door-sensor\", \"start\": \"$(date -u -d '-1 hour' +%FT%TZ)\", \"limit\": 20}"
```

## What is not kept

- **Heartbeats**, never ([ADR 0008](https://github.com/stone-age-io/platform-docs/blob/main/docs/decisions/0008-application-namespace.md)).
  Liveness is the watchdog's job, in the services repository.
- **Commands and replies**, such as the diagnostics requests.
- **Text in telemetry**, such as a probe's `probe` field. Text never becomes a
  label.
- **Ironbridge and Galewind**, which have no stream and no history here.

## More than one person

Here both data sources and both dashboards are in Grafana's first
organization, for one person. Grafana reads the stores over HTTP, so no NATS
role limits it
([ADR 0010 rule 6](https://github.com/stone-age-io/platform-docs/blob/main/docs/decisions/0010-history-service.md#6-reading-history-is-a-nats-permission-in-two-halves)).
Grafana's open-source edition gives a data source to a whole organization, not
to some of its users. So for more people:

- **Everyone who may see readings:** a Grafana organization with the
  `Northwind metrics` data source and the `Northwind readings` dashboard.
- **Only the people you would give `history.*.cmd.events.>`:** a second
  organization with the `Northwind events` data source, its own copy of
  `Northwind metrics` (the events dashboard lists its codes from it), and the
  `Northwind events` dashboard.

Each data source and each dashboard provider in `grafana/` takes an `orgId`.
Create the second organization in Grafana first. The stores here have no login
of their own, so keep them where only Grafana and the history service reach
them.

## What this replaced

The Telegraf config in `demo/telegraf` and the inventory feed in
`demo/inventory` (ADR 0004). The history service reads streams instead of
subjects, reads the inventory from the platform as its own Thing, and stores
events in VictoriaLogs instead of as counters. The access-control repository's
Telegraf config went too: its demo adds `ACC_EVENTS` to this service's
`STREAMS`
([Demo Data](https://github.com/stone-age-io/access-control/blob/main/demo/README.md#5-history)).
