# Camera pictures over NATS (rule-router)

Shows a camera on a dashboard without the browser ever reaching the camera or
its recorder. [rule-router](https://github.com/skeeeon/rule-router) fetches a
JPEG every five seconds and publishes those bytes on `camera.<CODE>.frame`. The
console's **Image** widget draws the newest one.

```
DVR  --HTTP-->  rule-router  --camera.CAM-01.frame-->  NATS  -->  Image widget
```

The viewer needs only the console's own NATS connection, so this works on a
phone and in the installed PWA, and the DVR's password stays on the server.
These are stills, not video. For live video, link to the recorder.

## Running it

```bash
export DVR_URL=http://192.168.1.20:8090
export DVR_BASIC=$(printf '%s' 'user:password' | base64)   # a DVR user that can only view
RR_NATS_CREDSFILE=/path/to/user.creds \
  rule-router --config demo/cameras/rule-router.yaml --rules demo/cameras/rules
```

Then import [../dashboards/cameras.json](../dashboards/cameras.json), or add an
**Image** widget on `camera.CAM-01.frame`.

- **The NATS identity** needs to publish `camera.*.frame`. Viewers need to
  subscribe to it, and anyone who can sees the cameras.
- **The account needs one JetStream stream**, of any kind. rule-router exits at
  startup without one, although these rules never use it. The `twin` bucket
  counts.
- **The codes are yours.** `CAM-01` is the example; use each camera's Thing code.

## From the KV rule store

A rule-router that loads its rules from KV refuses `${DVR_URL}` and
`${DVR_BASIC}`. In a copy of [rules/cameras.yaml](rules/cameras.yaml), write the
URL into each rule and read the login from a bucket:

```yaml
url: "http://192.168.1.20:8090/grab.jpg?oid=1"
headers:
  Authorization: "Basic {@kv.dvr.basic}"
```

```bash
nats kv add dvr
nats kv put dvr basic "$(printf '%s' 'user:password' | base64)"
rule-cli kv push my-cameras.yaml --creds /path/to/user.creds
```

The rule-router's config needs that bucket listed, and core publish mode:

```yaml
nats:
  publish:
    mode: core
kv:
  enabled: true
  buckets: ["dvr"]
  rules:
    enabled: true
```

- **A 401 from the DVR usually means the login was not found.** rule-router then
  sends an empty one. The warning just before the error says why:
  `KV bucket not configured` is a bucket missing from `kv.buckets`.
- **`mode: core` is for the whole process.** Any other rule it runs that has no
  `mode` of its own changes too. Set `mode: jetstream` on those, or run the
  cameras in a second process with its own `kv.rules.bucket`.
- **Base64 is not encryption.** Anyone who can read the `dvr` bucket can read the
  login, so use a DVR user that can only view.

## Where to run it

Beside the DVR, connected to the site's leaf node. Core NATS sends a picture
over the uplink only while somebody is looking at it. Connected straight to the
hub, it uploads every picture whether anyone looks or not.

## Limits

- **1 MB a picture.** rule-router cuts a longer response off at 1 MB, which is
  also the NATS default. Lower the resolution or the quality at the DVR.
- **Keep `camera.>` out of streams.** One camera at 40 KB every five seconds is
  about 700 MB a day.
- **The payload is the picture, not JSON.** A Console widget shows it as
  `[binary, 40 KB]`, and a rule that reads fields from it finds none.
