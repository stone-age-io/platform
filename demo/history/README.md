# History for the Northwind demo

Keeps Northwind's readings, events and twin values, so a chart can reach back
further than a stream holds and a report can group by location. It is one
stream, one VictoriaMetrics, one VictoriaLogs and one history service, all for
Northwind. Ironbridge and Galewind have none here. Each would get its own set.

```
coldchain.json   the stream: telemetry and events of the cold-chain kinds
scrape.yaml      VictoriaMetrics scrapes history's /inventory and /metrics
northwind.env    the history service's settings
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
messages a minute in it, about 80 MB over seven days.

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

## What you should see

The VictoriaMetrics UI is at <http://localhost:8428/vmui/>, and the
VictoriaLogs UI is at <http://localhost:9428/select/vmui/>.

### Readings

```
thing_celsius
```

Eleven series: ten probes and both reefers. TP-005 adds its excursion every
47 minutes.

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
      (stone_thing_info @ now())
)
```

Six locations: four zones and two trailers. `@ now()` joins on where each Thing
is now, so a Thing that moved shows its whole history under its new place.

Everything under one site:

```
thing_celsius
  * on(org, thing) group_left(name, location)
    (stone_thing_info{location_path=~".*/KC-DC1/.*"} @ now())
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

### Over NATS

The console asks the service the same questions over NATS:

```bash
nats req --creds console-dana.creds history.cmd.metrics.query '{"query": "thing_celsius{thing=\"TP-001\"}"}'
nats req --creds console-dana.creds history.cmd.events.query \
  "{\"query\": \"kind:door-sensor\", \"start\": \"$(date -u -d '-1 hour' +%FT%TZ)\", \"limit\": 20}"
```

## What is not kept

- **Heartbeats**, never ([ADR 0008](https://github.com/stone-age-io/platform-docs/blob/main/docs/decisions/0008-application-namespace.md)).
  Liveness is the watchdog's job, in the services repository.
- **Commands and replies**, such as the diagnostics requests.
- **Text in telemetry**, such as a probe's `probe` field. Text never becomes a
  label.
- **Ironbridge and Galewind**, which have no stream and no history here.

## What this replaced

The Telegraf config in `demo/telegraf` and the inventory feed in
`demo/inventory` (ADR 0004). The history service reads streams instead of
subjects, reads the inventory from the platform as its own Thing, and stores
events in VictoriaLogs instead of as counters. The access-control repository's
Telegraf config went too: its demo adds `ACC_EVENTS` to this service's
`STREAMS`
([Demo Data](https://github.com/stone-age-io/access-control/blob/main/demo/README.md#5-history)).
