# Testing — the long form

The commands are in the root `CLAUDE.md`. Vitest, the list-view sort check and
the manual frontend checks are in `ui/CLAUDE.md`. This file is the reasoning
behind the Go and script suites, and the traps in them.

## Go

- `go test -short ./...` — **the pass to run while working: ~19s instead of
  ~11min.** It skips exactly one thing: tests that stand up a real PocketBase.
  That is where all the time is — booting one costs the better part of ten
  seconds (four libraries bootstrap, every migration runs) and the suite does it
  about thirty times, which is the whole of `hooks`, `internal/demoseed` and
  `migrations`. The skip lives in `testutil.SkipIfShort`, called from `SetupApp`,
  so a test written next year lands in the right set without anyone remembering;
  the two packages whose `TestMain` builds one shared app guard it themselves,
  since `TestMain` runs before any test can skip (and must `flag.Parse()` first,
  or `testing.Short()` is always false).
  - **The real-`nats-server` tests are deliberately NOT skipped.** They cost
    about ten seconds between them and they assert the server's own trust
    decisions — the coverage you least want to drop from the pass you run most
    often.
  - `-short` is a local convenience and never a gate. CI runs
    `go test -count=1 ./...`, which skips nothing; verified at 0 skips. If a
    full run ever reports a skip, that is the bug — a test that cannot fail.
- `go test ./...` — everything, ~11min. What CI runs (`hooks` and `migrations`
  have the bulk of them).
  NATS-facing checks are tested against a real operator-mode `nats-server`
  (`internal/health/nats_test.go`), and the metrics exposition is parsed with
  Prometheus's own parser and promlint, not string-matched.
- **If `gofmt -l .` lists files on a Windows checkout, they are CRLF copies from
  before `.gitattributes` pinned `*.go` to LF.** The pin wins over
  `core.autocrlf` on every checkout since, so delete the listed files and
  `git checkout -- <files>` (or re-clone).
- **A test that reads a UI source file must be line-ending tolerant.**
  `.gitattributes` pins `*.sh`, `*.go`, `Dockerfile`, `*.yaml` and `*.yml` to
  LF and nothing else, so with `core.autocrlf=true` a `.vue` or `.ts` file is
  **CRLF in a Windows worktree and LF in git**. Match `\r?\n`, or strip `\r` before
  matching; do not add `*.vue text eol=lf` to `.gitattributes` to dodge it,
  which rewrites every contributor's worktree to fix one regex.

## `e2e/`

- `go test -tags e2e -count=1 ./e2e/` — **~4min. Builds the binary, runs
  `init` and `serve --nats`, and asks the real NATS server and Nebula's own
  config loader whether what the platform issued works.** The build tag keeps
  it out of `go test ./...`. `E2E_KEEP=1` keeps the temp dir and server log.
- **It exists because unit tests passed two bugs that shipped**: no Nebula
  host the platform issued could start, and a member could undo an org's
  suspension (both fixed in v0.19.1). Run against pb-nats v0.4.0 and pb-nebula
  v0.5.0, its tests fail on exactly those two.
- **Add a test here when a bug gets past the unit tests**, and not before. A
  test for a bug that has not happened is maintenance with no evidence behind
  it. The one exception is a promise nothing else checks: the upgrade test.
- **`TestUpgradeFromTheFloor` downloads the v0.21.0 release**, uses it, and
  starts this build on its data. It fails when a record or a value is lost, when
  the schema or a rule differs from a fresh install, or when an old credential
  stops working. If you meant to change or drop a field, add it to
  `changedByUpgrade` and say so in the CHANGELOG. It needs the network, and
  takes about 95 s.
- **Wait with `eventually`, never `time.Sleep`.** pb-nats publishes after a 3s
  debounce, and in the first ~30s after a start it holds every publish until
  its queue ticker, which is why `connect` waits 45s. Where the bug is
  something coming back late, assert with `holds`.
- **Fixtures go through the path a customer uses**, such as Things through
  `POST /api/org/things` as the owner. A fixture written with the superuser
  skips the checks a tenant would hit.
- The binary runs with `--dev=false`. PocketBase reads a binary under the OS
  temp dir as `go run`, and dev mode logs every SQL statement, seeds and
  private keys included.
- **A Thing's NATS connect and a host's Nebula config run twice**: with the key
  the platform generated, and with a device-held key the test enrolls through
  `POST /api/me/keys` as the Thing, building the `.creds` and the key file as
  the agent does (`e2e/device_key_test.go`). A second key source, not a new
  test: the last two credential bugs passed every unit test.
- It runs on Windows too: the harness adds `.exe` to the binary it builds.

## `scripts/test-authz.sh`

- `./scripts/test-authz.sh` — **run after any API-rule change in `schema.json`.**
  Builds the binary, stands up a throwaway DB, and asserts every authorization
  behaviour in it against a live server — `EXPECTED_CHECKS` at the top of the
  script is the count, and is the only copy of it worth trusting. The rules are the only tenancy enforcement
  in the platform and nothing else type-checks them. Add a check when you add a
  rule, and bump `EXPECTED_CHECKS`. Note PocketBase answers 404 (not 403) when an
  update rule rejects, and 400 on a denied create — which is why every "cannot"
  is paired with a "can" on the same record.
- **Capture "before" state on the line above the action it belongs to.** Anything
  in between can cause the effect you are checking for.
- **A re-minted NATS credential is byte-identical within the same second**
  (`regenerateUserJWT` reuses the seed, and `iat` is whole seconds), so "did the
  creds change" is a race. Assert a side effect with no clock in it instead, such
  as pb-nats clearing `regenerate`.

## `scripts/check-console.mjs`

- `cd ui && npm run build && cd .. && node scripts/check-console.mjs` - **~2 min.
  Opens every console screen in Chrome or Edge, as each of the roles, on a real
  server with the demo data.** It fails on an error toast, a refused API request,
  a console error, a screen that never finishes loading, and a redirect the owner
  should not get.
- **It exists because v0.38.0 shipped two forms that could not load.** A removed
  field was still in a filter, and the unit tests mock PocketBase. Run against
  that release (`BIN=<path>`), it fails on those forms.
- **The screens come from the console's own router**, so a new one is covered. A
  new path with a parameter fails until `RECORDS` or `NAMES` says where its value
  comes from.
- **Every screen is a full page load**, so it also finds a page that breaks on a
  refresh because it does not wait for the NATS connection.
- It clicks nothing and compares no pictures. A workflow that breaks belongs in
  `e2e/` if the API can show it.
- Requests that leave the machine get an empty answer, so a slow tile server
  cannot fail it. `ONLY=/nebula` runs part of it, and `KEEP=1` keeps the log.
