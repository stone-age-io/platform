# Phones on a map (OwnTracks and rule-router)

Four simulated drivers around Kansas City, on a dashboard with their trails,
battery levels, arrivals and departures. They publish what the
[OwnTracks](https://owntracks.org) app publishes, so a real phone needs no other
rule and no other dashboard.

```
phones.yaml  --owntracks.<user>.<device>-->  locations.yaml  --$KV.owntracks.<user>-->  map, table
             --owntracks.<user>.<device>.event-->  arrivals and departures
```

The people are invented. Do not put a real phone in a demo that others can see:
it shows where its owner lives.

## Running it

The rules need one stream and two buckets, which `nats` creates with the same
credential. Run this from the repository's root, in Bash:

```bash
export NATS_URL=nats://localhost:4222 NATS_CREDS=/path/to/console-dana.creds

nats stream add OWNTRACKS --subjects 'owntracks.>' --max-age 24h --max-bytes 16MiB --defaults
nats kv add owntracks --history 64 --max-bucket-size 16MiB
nats kv add demo_routes --max-bucket-size 1MiB
for driver in maria theo priya wes; do
  nats kv put demo_routes $driver < demo/owntracks/routes/$driver.json
done

RR_NATS_CREDSFILE=$NATS_CREDS \
  rule-router --config demo/owntracks/rule-router.yaml --rules demo/owntracks/rules
```

Then import [../dashboards/owntracks.json](../dashboards/owntracks.json). All
four drivers are on the map after one minute, and the trails are an hour long
after an hour.

- **rule-router v0.28.0 or later, and a console newer than v0.30.0.** An older
  console shows plain pins with no trails.
- **The history of 64 is the trail.** With the default of 1 there is none until
  the dashboard has been open for a while.
- **The sizes count against the organization's JetStream limit** as soon as the
  stream and buckets exist.

## How the drivers move

Each driver repeats a one-hour loop. `routes/<driver>.json` has 60 points, one
for each minute of the clock, and a rule publishes the current one with
`{@kv.demo_routes.maria:{@time.minute}.lat}`. To change a route, edit the file
and put it in the bucket again; the rules do not change.

The routes follow real roads, from OpenStreetMap data (© OpenStreetMap
contributors, ODbL). The customers are only points on the map.

## With your own phone

Bridge the app's MQTT topics into your own organization's account: NATS turns
`owntracks/<user>/<device>` into `owntracks.<user>.<device>`. Leave out
`rules/phones.yaml` and the `demo_routes` bucket, in `rule-router.yaml` too.

- **Copy only the fields you want to show.** `locations.yaml` copies the whole
  message, which on iOS includes the name and address of your Wi-Fi access point.
  Replace `passthrough: true` with a payload:

  ```yaml
  payload: |
    {
      "lat": {lat},
      "lon": {lon},
      "batt": "{batt}",
      "vel": "{vel}",
      "acc": "{acc}",
      "inregions": ["{inregions.0}"]
    }
  ```
- **Raise the stale time** in the map's settings from 3 minutes to about 2 hours.
  A phone that does not move sends little.
- **Give your regions a colour** in the same settings. The names have to match
  the app's, capitals included.
- **Set the battery chart's subject** to your phone's, with one series.
