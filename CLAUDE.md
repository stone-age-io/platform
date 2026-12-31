# CLAUDE.md - Stone Age IoT Platform

## Project Overview

Stone Age IoT Platform is a single-binary IoT and Event-Driven management platform combining:
- Go backend extending PocketBase
- Embedded Vue 3 frontend
- SQLite database
- NATS messaging infrastructure integration
- Nebula overlay network management
- Edge sites: a NATS leaf node run by the Agent (a separate repo), bootstrapped from `GET /api/me/leaf-config`

## Where the detail lives

This file holds what every session needs. The long-form notes sit next to the
code they describe. Claude Code loads a directory's `CLAUDE.md` the first time it
touches a file in that directory.

| File | Read it before you touch |
|---|---|
| `AUTHORIZATION.md` | an API rule in `schema.json`, a route or hook that writes with `app.Save()`, a credential, a `can.*` gate |
| `TESTING.md` | Go tests, `scripts/test-authz.sh`, or gofmt on Windows |
| `hooks/CLAUDE.md` | PocketBase hook mechanics, and features 7, 7b, 11, 12, 14, 15, 15b, 15c, 15d, 16–16c |
| `migrations/CLAUDE.md` | any `schema.json` change or migration |
| `ui/CLAUDE.md` | the frontend: pinned majors, NATS URL tiers, the router guard, Vitest, and features 5, 13, 17–19 |

`AUTHORIZATION.md` and `TESTING.md` span several directories, so nothing loads
them automatically. Open them when a row above says to.

## Build & Run Commands

### Development
```bash
# Terminal 1: Backend
go run . serve

# Terminal 2: Frontend with HMR
cd ui
npm install
npm run dev
```
- Backend: http://localhost:8090
- Frontend dev: http://localhost:5173 (proxies to backend)
- PocketBase Admin: http://localhost:8090/_/

### Bootstrap (Initial Setup)
```bash
./stone-age init --email admin@example.com --operator-org "816tech"   # password: prompt or STONE_AGE_BOOTSTRAP_PASSWORD
```
`init` runs `superuser upsert`, `migrate up`, `bootstrap` and `nats export`, in that
order, and does nothing once its `nats.conf` exists. `bootstrap` refuses to run
before the migrations (it writes fields only the schema creates), and it and the
admin panel are the only ways to grant operator status.

### Production Build
```bash
# Build frontend
cd ui && npm run build

# Build Go binary
go build -o stone-age .

# Run
./stone-age serve
```

The edge agent is a separate repo — [stone-age-io/agent](https://github.com/stone-age-io/agent) — and has its own deployment flow.

### Tests
- `go test -short ./...` - the pass to run while working (~19s). It skips only
  the tests that boot a real PocketBase. CI runs everything with
  `go test -count=1 ./...` (~11 min).
- `go test -tags e2e -count=1 ./e2e/` - the built binary against the real NATS
  server and Nebula's config loader (~4 min). Add a test when a bug gets past
  the unit tests, not before. `TESTING.md` says how.
- `cd ui && npm test` - Vitest, pure logic only.
- `node scripts/check-console.mjs` - after a console change, once it is built:
  every screen loads, for every role, on a real server (~2 min). It does not
  click or look, so you check behaviour and anything visual by hand.
- `./scripts/test-authz.sh` - after **any** API-rule change. Add a check and bump
  `EXPECTED_CHECKS`.
- `./scripts/check-sort-fields.sh` - after you add a `sortable:` column or a filter
  to a view, or remove a field.
- If `gofmt -l .` lists files on a Windows checkout, they predate the LF pin.
  `TESTING.md` says how to refresh them.

## Tech Stack

### Backend
- **Go 1.27.5** with PocketBase 0.43.3, imported as `ganigeorgiev.com/pocketbase/pocketbase`
  (so are `dbx` and `ozzo-validation`). The GitHub repository is archived and
  its last release there is v0.40.6. Never re-add a `github.com/pocketbase/...`
  import: Go treats it as an unrelated module, and a build with both has two
  `core.App` types that do not match
- **Cobra** for CLI commands (bootstrap, NATS management)
- **Viper** for configuration management
- **Key libraries**: pb-audit, pb-nats, pb-nebula, nats-io/jwt, slackhq/nebula. Tenancy is in-tree in `hooks/`

### Frontend
Vue 3, Vite 8, Pinia 4, Vue Router 5, TypeScript 6, Tailwind 3.4 + daisyUI 4.12,
NATS over WebSocket, Leaflet over MapLibre GL 6, ECharts. Three majors are pinned
on purpose (Tailwind and daisyUI, which move together, and TypeScript), and
`maplibre-gl` 6 is asserted. A routine "bump everything" pass must not move them,
and CI fails if it does. The full list, and the reasons: `ui/CLAUDE.md`.

### Database
- SQLite (managed by PocketBase, stored in `pb_data/`)

## Directory Structure

```
platform/
├── main.go                 # Backend entry point
├── go.mod, go.sum          # Go dependencies
├── config.yaml             # Application configuration
├── schema.json             # PocketBase collection schema
├── hooks/                  # Server-side hooks and custom routes
├── internal/               # health, metrics, natsd (embedded NATS), demoseed, version, testutil
├── e2e/                    # The built binary against real NATS and Nebula (TESTING.md)
├── migrations/             # Schema migrations (re-import schema.json)
├── scripts/                # test-authz.sh, check-sort-fields.sh, check-console.mjs
├── demo/                   # Demo rules, dashboards, camera pictures, history, OwnTracks, and env/ (the whole demo on one box)
├── branding.example/       # A sample branding overlay
├── docs/                   # Screenshots the docs use
├── plans/                  # Design notes for work in progress
├── ui/                     # Frontend Vue 3 application (tree in ui/CLAUDE.md)
├── AUTHORIZATION.md        # Authorization and credential rules, long form
├── TESTING.md              # Testing notes, long form
├── pb_public/              # Compiled frontend (generated)
└── pb_data/                # Runtime database (generated)
```

## Configuration

### config.yaml
Located at project root. Key sections:
- `tenancy` - Multi-tenant settings (collections, invite expiry)
- `nats` - NATS server URL, operator name, default limits. `nats.synadia` makes
  Synadia Cloud the backend for the whole install (`hosted-nats.md` in platform-docs)
- `nebula` - Nebula CA/network/host settings
- `audit` - Audit logging configuration
- `readiness` - `GET /api/ready` check interval and timeout
- `metrics` - `GET /metrics` on/off and the optional scrape token
- `branding` - Operator branding overlay directory

**`nats.server_url` and `nats.websocket_urls` are not the same address**: the
first is where this process dials, the second where a browser dials, served at
runtime by `GET /api/client-config`. Never derive one from the other. The URL
rules: `ui/CLAUDE.md`.

Every key has a `STONE_AGE_*` environment override, which beats `--config`,
`./config.yaml`, `/etc/stone-age/config.yaml` and the defaults in `main.go`.

## Code Conventions

The frontend (Vue/TypeScript) conventions are in `ui/CLAUDE.md`.

### Backend (Go)

**Logging**: Structured with emoji prefixes

## Roles & Authorization

**PocketBase API rules in `schema.json` are the only enforcement layer.** pb-nats
and pb-nebula contain no tenancy logic — they never reference `organization`. The
UI's capability map is navigation convenience, not a boundary.

Five roles on `memberships.role` (`invites.role` offers all but `owner`).
`viewer` is a tenant's read-only staff: the inventory screens, no write control
anywhere. `dashboard` is an appliance login for an unattended screen: the
Visualizer at `/` and its own `/settings`, nothing else. Neither restriction is a
NATS restriction — a console role's real capability on the bus is whatever its
linked `nats_users` role permits, which is set independently.

| | owner | admin | member | viewer | dashboard |
|---|:-:|:-:|:-:|:-:|:-:|
| Members, invitations | ✓ | ✓ | | | |
| NATS + Nebula infrastructure | ✓ | ✓ | | | |
| Thing/location types, operations, schemas | ✓ | ✓ | | | |
| JetStream streams, KV buckets | ✓ | ✓ | | | |
| Attach a NATS/Nebula identity to a Thing | ✓ | ✓ | | | |
| Delete a thing or location | ✓ | ✓ | | | |
| Deactivate a thing; reset a thing's password | ✓ | ✓ | | | |
| Let a thing read the inventory (`reads_inventory`) | ✓ | ✓ | | | |
| Things + locations: create and edit | ✓ | ✓ | ✓ | | |
| Things + locations: **browse in the console** | ✓ | ✓ | ✓ | ✓ | |
| Own NATS credential + rotation | ✓ | ✓ | ✓ | ✓ | ✓ |
| Dashboards | ✓ | ✓ | ✓ | ✓ | ✓ (its only screen) |

The browse row is the only one in this table that the API rules do **not**
enforce — see the read-scope note below. Every other row is a rule.

`owner` and `admin` are deliberately identical in the rules — the only difference
is that the console (`ui/src/stores/auth.ts`) does not let an owner leave their own
organization. That is a console guard, not a rule: the `memberships` delete rule's
"my own row" branch leaves out `owner`, but its owner/admin branch lets an owner
delete any membership in the organization, their own included.
Editing the **organization record itself is a platform-operator action, not an
owner one**: it carries the tenancy flags (`managed`, `is_operator_org`,
`is_system_org`) and drives NATS account and Nebula CA provisioning, so no
tenant role has an update path to it, and no delete path either: deleting an
organization blanks rather than cascades, orphaning its entire inventory.

Rules to follow when touching authorization. Each is one line here. The
reasoning, and the incident that taught it, are in `AUTHORIZATION.md`.

- **Use an allowlist, never a deny-list.** Write `(role ?= "owner" || role ?= "admin")`,
  and copy the canonical snippet from a neighbouring rule.
- **Every write branch names its roles.** Restricting *fields* is not restricting
  *roles*.
- **A blank scope is a wildcard.** In PocketBase `'' = ''` is true. Ask what a
  rule does when both sides are the zero value.
- **Guard every path that writes `current_organization`**, on create as well as
  update. It is the read boundary.
- **No apostrophes in rule comments.** PocketBase tokenizes quotes before it
  strips comments, and the collection then fails to import.
- **In a create rule, `:changed` refuses nothing.** The record is the body there.
  Test the new value instead: `reads_inventory = false`.
- **Keep `dashboard`, the zero-authority role, as the denial probe** in
  `scripts/test-authz.sh`. `member` and `viewer` pass for the wrong reason.
- **Reads are org-scoped, not role-scoped, and that is deliberate.** `can.*` and
  the router are navigation, not a boundary.
- **Gate a write control on the capability its rule needs**, not the one its
  screen needs.
- **Hooks enforce invariants, rules enforce permissions, and routes do what a
  rule cannot.** `hooks/relation_tenancy.go` is the worked example of an
  invariant hook.
- **A route that writes with `app.Save()` bypasses every API rule.** Restate each
  check the rules would have made.
- **Credentials are protected by row scoping, not hidden fields.** Ask whether
  anything copies the record somewhere the row rules do not reach. That is why
  `auditSnapshotCollections` is an allowlist.
- **A gateway reads nothing in `nats_*` or `nebula_*`.** Extend
  `GET /api/me/leaf-config` instead of adding a read branch.
- **A Thing reads the organization inventory only through `GET /api/me/inventory`**,
  and only with `reads_inventory` set by an owner or admin. Extend the route's
  field list instead of adding a read branch.
- **An empty NATS allow list grants nothing.** Write
  full access as an explicit `>`.
- **An unset NATS limit is -1, and 0 is refused.** In a JWT 0 means none, and a
  credential with 0 subscriptions is disconnected as soon as it connects.
- **An `authRule` is checked only at the auth endpoint, never on an existing
  token.** Disabling an identity also needs `RefreshTokenKey()`.
- **A flag is not a control unless something acts on it.** And `revoke` is not
  suspend.
- **Authority is `memberships.role`; `organizations.owner` grants nothing.** Never
  add a rule branch on it.
- **Only an owner or admin ever knows a Thing's password.**
- **Run `./scripts/test-authz.sh` after any rule change.** Pair every "cannot"
  with a "can" on the same record.

Schema traps (`migrations/CLAUDE.md`):
- A `schema.json` change needs a new migration in `migrations/`, named to sort
  after `0_baseline.go`. A new
  column under a live rule also needs a backfill.
- A re-import cannot remove a field.
- A re-import keeps the LIVE field when the name matches but the id does not.

UI side: the capability map lives in `ui/src/stores/auth.ts` (`can.*`); the router
guards on `meta.requiresCapability` and the sidebar hides what a role can't reach.
Keep it in step with the table above.

## Key Features

Features with a long note get one line here. The note lives where the code does.

1. **Authentication & Multi-Tenancy** - PocketBase auth, OAuth2, organization switching, RBAC
2. **Dashboard/Visualizer** - Grid-based dashboards, 19 widget types, variable substitution
3. **NATS Integration** - Account/User/Role provisioning, real-time WebSocket connection
3b. **Hosted NATS** - Synadia Cloud instead of your own servers. Hosted may do
    less, but never the same thing differently (`hooks/CLAUDE.md`)
4. **Nebula Networks** - Certificate Authority, network, and host management
5. **Resource Inventory** - Things and Locations with type definitions and metadata. `metadata_schema` is a form hint, not a contract (`ui/CLAUDE.md`)
7. **Audit Logging** - operator-only. Field values are recorded only for the
   collections in `auditSnapshotCollections` (`hooks/CLAUDE.md`)
7b. **Tenant activity feed** - org-scoped and carries no record values. Adding a
   collection to it is an authorization change (`hooks/CLAUDE.md`)
8. **Maps** - Leaflet maps over an OpenFreeMap vector basemap (WebGL), with floorplan overlays
9. **PWA** - Service worker, manifest, installable
10. **Keyboard Shortcuts** - Configurable keyboard shortcuts with modal reference
11. **Operator Org & Managed Orgs** - a `helpdesk.>` export for each managed org.
    Both records are read-only in the console (`hooks/CLAUDE.md`)
12. **Edge sites** - an edge site is a Thing, and the agent gets everything from
    `GET /api/me/leaf-config`. Liveness is asked of NATS, never stored (`hooks/CLAUDE.md`)
12b. **The inventory for history** - a Thing an owner or admin marks
    `reads_inventory` reads the organization's codes, names, types and paths from
    `GET /api/me/inventory` (ADR 0010, `hooks/CLAUDE.md`)
13. **Digital Twin / Live State** - the device writes `twin` and operators write
    `twin_desired`. Never merge them. Say `differs`, never `pending` (`ui/CLAUDE.md`)
14. **Readiness & metrics** - `GET /api/ready` and `/metrics`. A check must be
    answerable first-hand, and there are no per-org labels (`hooks/CLAUDE.md`)
15. **Decommissioning a device** - `things.active`. Deactivate, then delete: a delete is refused while an identity is live (`hooks/CLAUDE.md`)
15b. **Rotating an organization's Nebula CA** - three steps, because the wait
    between them is the feature (`hooks/CLAUDE.md`)
15c. **Device-held keys** - `device_key`: the Thing made its keys and the
    platform holds only the public halves, enrolled through `POST /api/me/keys`.
    The libraries enforce every invariant (`hooks/CLAUDE.md`)
15d. **Suspending an organization** - `organizations.active` withdraws the NATS
    account and does nothing else (`hooks/CLAUDE.md`)
16. **Organization code** - ids for storage, codes for addressing. `code` is
    optional but immutable (`hooks/CLAUDE.md`)
16b. **Thing and Location codes** - generated on the server only, prefixed, with
    case-folded uniqueness (`hooks/CLAUDE.md`)
16c. **`locations.path`** - the hook is the only writer, and a move rewrites the
    subtree (`hooks/CLAUDE.md`)
17. **QR labels** - the payload is the bare code, and the label carries only the
    organization's own data (`ui/CLAUDE.md`)
18. **Uploaded files are protected, all of them** - every file field is
    `protected: true`, and the auth token is not a file token (`ui/CLAUDE.md`)
19. **Thing and location photos** - one photo, not a gallery, and `things.photo`
    is edit-only (`ui/CLAUDE.md`)

## Important Files

One line each. The `CLAUDE.md` in each file's directory says more.

- `main.go` - Backend entry, PocketBase setup, hooks, bootstrap command
- `hosted.go` - Synadia Cloud settings, and the default NATS addresses for each backend
- `hooks/leaf_config_routes.go` - `GET /api/me/leaf-config`: everything an edge agent needs; `GET /api/me/account-jwt`: the account JWT alone, which a gateway polls to know when to re-fetch
- `hooks/inventory_routes.go` - `GET /api/me/inventory`: the organization's inventory, by code, for a Thing marked `reads_inventory` (the history service)
- `hooks/key_routes.go` - `POST /api/me/keys`: a Thing enrolls the public keys it made itself (device-held keys)
- `hooks/thing_routes.go` - `POST /api/org/things`: a Thing and its optional identities in one transaction
- `hooks/relation_tenancy.go` - the one enforcement hook: no relation may point into another organization
- `hooks/org_provisioning.go` - every organization's NATS account and Nebula CA
- `hooks/active_flag.go` / `hooks/org_active_flag.go` - device deactivation and org suspension. Read both before changing either
- `hooks/codes.go` / `hooks/location_path.go` - generated codes and `locations.path` (ADRs 0003 and 0004 in platform-docs)
- `hooks/nebula_routes.go` - Nebula CA rotation
- `hooks/activity.go` - the tenant activity feed
- `hooks/encryption_keys.go` - refuses to start when an encryption key does not open the database
- `hooks/schema_fields.go` - the fields that exist only after `schema.json` is imported
- `hooks/client_config_routes.go` - `GET /api/client-config` (the NATS URLs a browser dials)
- `internal/health/`, `internal/metrics/`, `hooks/{observability,readiness,metrics,cert_expiry}.go` - readiness and metrics
- `ui/src/utils/fileToken.ts` / `ui/src/composables/useFileUrl.ts` - file tokens. Every uploaded file is protected
- `ui/src/stores/auth.ts` - Authentication and organization context
- `ui/src/stores/nats.ts` - NATS WebSocket connection manager
- `ui/src/stores/dashboard.ts` - Dashboard state and persistence
- `ui/src/router/index.ts` - Route definitions with auth guards
- `ui/src/types/pocketbase.ts` - All PocketBase record type interfaces
- `ui/src/types/dashboard.ts` - Widget and dashboard type definitions
- `ui/src/utils/pb.ts` - PocketBase client singleton
- `config.yaml` - Application configuration
- `schema.json` - PocketBase collection definitions
