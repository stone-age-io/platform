# Stone Age Console (UI)

The official web management console for the Stone Age Platform. A "Single Pane of Glass" for IoT asset management, Edge orchestration, and Real-time Digital Twins.

## ⚡ Tech Stack

*   **Framework**: [Vue 3](https://vuejs.org/) (Composition API + `<script setup>`)
*   **Build Tool**: [Vite](https://vitejs.dev/)
*   **State Management**: [Pinia](https://pinia.vuejs.org/)
*   **Styling**: [Tailwind CSS](https://tailwindcss.com/) + [DaisyUI](https://daisyui.com/)
*   **Routing**: [Vue Router](https://router.vuejs.org/)
*   **Maps**: [Leaflet](https://leafletjs.com/) (markers, clustering, floor-plan
    overlays) over an [OpenFreeMap](https://openfreemap.org/) vector basemap
    rendered by [MapLibre GL](https://maplibre.org/) (WebGL)
*   **Charts**: [ECharts](https://echarts.apache.org/) via `vue-echarts` (Visualizer chart/gauge widgets)
*   **QR / Scanning**: `html5-qrcode` camera-based scanner widget; `qrcode` for
    printable labels
*   **Real-time / Messaging**: [NATS.js](https://github.com/nats-io/nats.js) (Modular: Core, KV, JetStream)
*   **Backend SDK**: [PocketBase JS SDK](https://ganigeorgiev.com/pocketbase/js-sdk)

---

## 📂 Project Structure

```text
src/
├── components/
│   ├── common/        # Dialogs, QR labels, JSON viewer, keyboard shortcuts
│   ├── dashboard/     # The Visualizer: grid, sidebar, widget modals, `widgets.ts`
│   │   └── config/    # One config panel per widget type
│   ├── layout/        # App shell (MainLayout, AppHeader, AppSidebar)
│   ├── locations/     # The locations map
│   ├── map/           # FloorPlanMap (indoor positions on an image)
│   ├── nats/          # KvDashboard (the KV browser and the digital twin)
│   ├── nebula/        # CA rotation
│   ├── things/        # The metadata_schema editor and related parts
│   ├── ui/            # Generic UI (BaseCard, ResponsiveList)
│   └── widgets/       # Visualizer widgets
│       └── map/       # Marker editors and detail panels for the map widget
├── composables/       # Shared logic: NATS KV, JetStream, subscriptions, maps, lists
├── router/            # Routes and the auth guard
├── stores/            # Pinia state
│   ├── auth.ts        # Session, memberships, current organization, the `can.*` map
│   ├── branding.ts    # Operator branding
│   ├── nats.ts        # NATS WebSocket connection and status
│   ├── dashboard.ts   # Dashboard layout, widgets, variables
│   ├── widgetData.ts  # Live values shared across widgets
│   └── ui.ts          # Theme, sidebar, kiosk mode
├── types/             # TypeScript interfaces (synced with the PocketBase schema)
├── utils/             # Pure functions, most with a spec beside them
└── views/             # Pages
    ├── activity/      # The organization's activity feed
    ├── admin/         # Operator-only organization management
    ├── audit/         # Audit log (operators)
    ├── auth/          # Login, invitation acceptance
    ├── dashboard/     # Visualizer (the home view)
    ├── dev/           # Widget gallery, dev builds only
    ├── locations/     # Locations, Location Types
    ├── nats/          # Account, Users, Roles, Imports, Exports, Streams, KV Buckets, Services
    ├── nebula/        # CA, Networks, Hosts
    ├── organization/  # Members, Invitations
    ├── settings/      # User profile and NATS connection
    └── things/        # Things, Thing Types, Operations
```

---

## 🧩 Key Features & Architecture

### 1. Multi-Tenancy & Context
The application is fully multi-tenant.
*   **Organization Switching:** Changing the organization in the sidebar updates the user's context in the backend.
*   **A switch remounts the page:** `MainLayout` keys its `<router-view>`, so the page starts again in the new organization. Do not add organization-change handling to a page.
*   **Role Gates:** Route meta (`requiresAuth`, `requiresOperator`, `requiresCapability`) drives navigation. Operators get the cross-org screens, owners and admins the organization's configuration. Members create and edit its Things and Locations, and viewers read them. `dashboard` users get the Visualizer and their own settings.
*   **Permissions:** The UI relies on backend API rules. We do not filter data for security in JS; we display what the API returns.

### 2. Infrastructure as Data
We manage the connectivity layer as first-class entities:
*   **NATS Accounts & Users:** Manage per-org accounts, scoped users, and reusable roles.
*   **NATS Imports / Exports:** Publish subjects/streams out of an account as exports, and subscribe to exports from peer accounts as imports — enabling cross-tenant service exchange and shared data planes. Each import/export has its own list/detail/form flow under `views/nats/`.
*   **JetStream:** Browse and manage Streams and KV Buckets (create, inspect, edit) directly from the console, backed by `useJetStreamManager`.
*   **Nebula:** Manage Certificate Authorities, Networks, and Hosts.
*   **Provisioning:** The UI facilitates the creation of cryptographic identities (NKeys, Certificates) via backend hooks and allows downloading `.creds` and `config.yaml` files directly.
*   **Edge sites:** there is no screen for these, deliberately. A site is a Thing, so its page is the Thing page. A `leaf_nodes` collection and a `leaf_status` heartbeat bucket used to back a separate screen family; both are gone. The heartbeat travelled over the very link whose failure it reported, so a missing beat could not tell "edge box down" from "WAN down" from "agent crashed" — the hub always knows which leaves it holds. To ask it, point a Publisher or Button widget at `$SYS.REQ.ACCOUNT.PING.CONNZ` with a `{}` payload: the reply names each leaf connection by the leaf server's `server_name`, which the agent sets to the Thing's `code`. That is a dashboard recipe rather than a built-in view because nothing in the schema marks which Things are gateways, so a badge could only render on every device and say "no leaf node attached" about temperature probes.

### 3. Thing Modeling
Things aren't just inventory records — they declare a messaging contract via two related collections managed under `views/things/`:

*   **Thing Types** (`ThingTypeFormView` / `ThingTypeListView`) own a subject prefix template (supporting `{org}`, `{location}`, `{thing}`, `{thing_type_code}` tokens) and a list of Operations.
*   **Operations** (`ThingTypeOperationFormView` / `ThingTypeOperationListView`) declare a capability (`publish` / `subscribe` / `request` / `reply`) and a subject suffix appended to the Thing Type's prefix. They say where a participant publishes and subscribes, not what the payload looks like: there is no payload schema.
*   **Quick-add flow:** Related-record selects (Operations on a Thing Type) expose a `+` button that opens the target form in an embedded modal, so you can author the full graph without leaving the page.

### 4. Live State / Digital Twin
We bridge the gap between **SQL Metadata** (PocketBase) and **Live State** (NATS JetStream).
*   **Direct Connectivity:** The browser connects directly to the NATS cluster via WebSocket (`wss://`).
*   **Connection:** The WebSocket URLs come from the server (`nats.websocket_urls`), unless this device overrides them in Settings. The `.creds` come from the NATS user linked to your membership.
*   **Two buckets per org**, split by who owns the data — defined once in
    [`utils/twin.ts`](src/utils/twin.ts):

    | Bucket | Written by | Flows |
    |---|---|---|
    | `twin` | the device | edge → hub |
    | `twin_desired` | operators | hub → edge |

    One writer per bucket, one direction per bucket. A single bucket written from
    both ends does not merely pick a loser on a conflict — it *oscillates*, the two
    values swapping across the link indefinitely. Encoding the owner in the key
    instead (`thing.S01.state.temp`) buys the same safety but taxes every key in
    the system and leaves a mistyped segment silently unsynced.
*   **Keys** are `<kind>.<code>.<prop>` by convention (`thing.S01.temp`), and the
    two buckets pair on the same key. Direction lives in the bucket, so keys carry
    no sync bookkeeping. Values may be primitives or whole JSON objects.
*   **The twin view is `KvDashboard` with `desiredBucket` set** — the same browser
    used for every other bucket, not a second one. It gains a Reported/Desired
    toggle in the detail pane, per-row twin markers, and a read-only reported side
    (the edge overwrites it, so an edit button would be a lie). Tree/flat,
    filtering, revision history and the responsive detail drawer all come from the
    browser itself. Omit the prop — as *NATS → KV Buckets* does — and it behaves
    exactly as it always has.
*   **The marker shows the difference, not a word for it.** A row whose desired
    value is a primitive renders it inline — `TRUE → false` — so the answer is on
    the row. Object-valued rows fall back to a `differs` badge (the value will not
    fit) and the detail pane lists each differing path as a reported/desired pair.
    Agreement is a quiet `✓`. "Differs on: mode" was the same width and sent the
    reader off to look both values up. Markers are right-anchored in both views,
    so they line up in a column instead of landing wherever the value ends.
    All / Desired / Differs filters sit with the tree controls, and the `N differs`
    badge in the card header is itself the Differs toggle.
*   **History follows the toggle.** Revisions come from whichever bucket the
    Reported/Desired switch points at — reading `twin` while the pane displayed a
    desired value produced a list that silently described the other side. The
    pane also stamps each side with when it was last written (`Set 2 minutes ago
    · rev 386`); NATS carries `created` on every entry and the revision number
    alone answers "how many times", never "how long ago".
*   **A desired value is a partial assertion, not a replacement.** `twinDrift()`
    checks only the keys present in the desired value, so `{arm: "armed"}` against
    a twelve-field object asserts one field and stays quiet about the rest. Full
    equality would flip every old assertion to "differs" the day a device reports
    one new field. Subset semantics apply to objects only — arrays and scalars
    compare exactly.
*   **Pair desired with an echo, never with a measurement.** Desired belongs on a
    property the device echoes back to acknowledge an instruction (`setpoint`,
    `mode`) — those converge exactly. Desired `temp = 20` against reported
    `temp = 20.3` compares an instruction to a continuous reading and differs
    forever. "What if desired is a range?" is a threshold over *reported* state:
    a rule-router rule, not a desired value. Do not add operators to `twinDrift()`.
*   **`differs`, never `pending`.** Nothing in the platform applies desired values
    to devices; there is no control loop. The UI reports that two values disagree
    and does not predict what happens next. If rule-router ever applies desired
    state, the stronger word becomes earned.
*   **Edge sync:** where a site runs a NATS leaf node, the
    [Agent](https://github.com/stone-age-io/agent)
    gives it a server-maintained JetStream **mirror** of `twin_desired` and relays
    its local `twin` up to the hub — so the edge keeps writing reported state, and
    reading the last-known desired state, straight through a WAN outage.

### 5. Visualizer (Dashboard)
The Visualizer is the home view at `/`, and the only screen the `dashboard` role can reach. It is a per-user, per-org widget canvas backed by `stores/dashboard.ts`.

*   **Grid Layout:** Draggable/resizable grid with a sidebar tree of saved dashboards (`DashboardSidebar`, `DashboardTree`, `DashboardGrid`).
*   **Widgets (19):** `text`, `stat`, `gauge`, `status`, `chart`, `kv`, `kvtable`, `streamtable`, `image`, `button`, `buttonpad`, `switch`, `slider`, `publisher`, `markdown`, `map`, `floorplan`, `console` and `scanner` (camera / QR).
*   **Configuration:** Each widget type has a dedicated config panel under `components/dashboard/config/` plus shared editors for gauge zones, thresholds, and map markers.
*   **Variables:** Dashboards expose per-scope variables via `VariableBar` / `VariableEditorModal`, letting one layout parametrize subjects, topics, and bucket keys.
*   **Kiosk & Shortcuts:** Full-screen kiosk mode, keyboard shortcuts (`useKeyboardShortcuts`), and a debug panel for inspecting NATS traffic and widget state.
*   **Restricted Mode:** For the `dashboard` role the Visualizer drops the debug panel and the grid selector. It keeps every widget type and kiosk mode. It keys off the **role**, not the path — there is one Visualizer route, so a path check would need hand-syncing with the router.

### 6. Scanner Widget
A camera QR/barcode reader for validation and check-in workflows, usable on a phone by the `dashboard` role.

*   **Lookup:** Resolves the scanned string against a NATS KV bucket (any key template, any JSON value shape) and/or a PocketBase collection filter.
*   **Verdict:** Configurable rules over the resolved record produce PASS/FAIL with a reason (`scannerRules.ts`). Rules are dot-path field checks — `truthy`, `equals`, `in`, `future`, `exists`, and friends.
*   **Publish:** Optionally publishes the scan on a templatable subject with a fixed payload shape (`scannerPublish.ts`).
*   **The verdict is advisory, not an authorization decision.** It is computed in the browser from a record the browser read, and the published `passed` is self-asserted by the scanning device. Anything that must actually *authorize* — opening a door, releasing an asset — has to decide server- or edge-side from the raw scanned value. For physical access that is [`access-control`](https://github.com/stone-age-io/access-control)'s `policy.Decide` at the controller.

### 7. QR Labels
`components/common/QrLabelModal.vue` prints labels from a thing or location detail
view, or for a filtered list. Available only when the record has a `code` —
the payload **is** the code.

*   **The payload is the bare code.** No host, no organization, no kind token
    (ADR 0002 in `platform-docs`). A sticker in a public hallway is an
    attacker-writable surface, so a URL payload would let a forged label send a
    person to arbitrary content; a bare in-system identifier means the worst
    case is resolving a different record inside an already-authenticated
    session. It also buys error correction: `DOOR-1` at EC level H is a 21×21
    symbol where the URL form of the same identifier needs 41×41.
*   **It takes a list, never a record.** A detail view passes a list of one; a
    list view passes its filtered set. There is no bulk mode, so there is one
    code path instead of two layouts to keep in step. Records without a code
    are skipped and *named* — a silent drop is discovered at the site, with a
    short stack and no idea which ones are missing.
*   **The filter is the selection mechanism.** The Things and Locations lists
    carry a `Labels (n)` button that prints the whole result set of the current
    filter, not the current page. Row checkboxes would owe select-all,
    select-across-pages and a selection store, for a workflow that is almost
    always already a filter — "everything at site S01", "the sensors I just
    imported". The count rides in the button so the scope is visible before the
    click. On Locations with an empty search that set is top-level only, matching
    the rows on screen and the hint above them.
*   **The modal teleports to `<body>`.** That makes the rest of the app a
    sibling, so the print rules can drop it with `display:none` instead of
    `visibility:hidden`. A hidden element still occupies its box, which is why
    the single-label version had to pull its one label to the page origin with
    `position:absolute` — and absolute boxes do not fragment across pages
    predictably, which is the entire job when printing more than one.
*   **Sized in millimetres, not pixels.** 2″ × 1″ and 4″ × 2″ — both common
    plain thermal stock. The per-size `@page` box is written from script,
    because `@page` cannot be interpolated from a template or a scoped style
    block; without it the browser prints onto whatever paper is selected, with
    its default margins.
*   **No RFID inlay keep-out, deliberately.** Both sizes used to reserve a clear
    band across the centre for a UHF dipole's chip, with the artwork straddling
    it. It was removed: nothing in this platform encodes or reads an RFID tag and
    no field on a thing holds an EPC, so the band cost the 2″ × 1″ label a third
    of its text column — 19.4 mm for organization, code and name — for media it cannot
    use. A 2″ × 1″ UHF smart label barely exists anyway: a UHF dipole needs
    length, so that stock starts around 4″ × 2″, and 50 mm smart labels are
    HF/NFC and a different reader. If RFID lands here it comes back measured
    against a real inlay's datasheet, not a conservative guess.
*   **The human-readable code is not decoration.** It is the path for the label
    that won't scan — greasy, scratched, or in a closet too dark to focus in.
    The top line is the organization's code (its name if it has none), because a
    Thing code is unique only within its organization. No operator brand and no
    type is printed.

The same labels are read back by the Scanner Widget above, and by the
helpdesk's `/staff/scan`.

### 8. Responsive Design
We prioritize simplicity and maintainability:
*   **ResponsiveList:** A core component that renders as a high-density Table on desktop and a Card Grid on mobile.
*   **Theming:** Dark/Light mode support (including map tiles and design tokens exposed via `useDesignTokens`).
*   **Map/Floorplans:** Geospatial visualization for global views, and image overlay mapping for indoor positioning.

---

## 🏃‍♂️ Development

**New here? [`CONTRIBUTING.md`](CONTRIBUTING.md)** is the short version: running
it, the widget gallery, and how to add a widget.

### Setup
```bash
npm install
```

### Dev Server
```bash
npm run dev
```
*   **Frontend:** `http://localhost:5173`
*   **Backend Proxy:** API requests (`/api`, `/_`) are proxied to `http://127.0.0.1:8090`. Ensure the Go backend is running (`go run . serve` from the repo root).

### Widget gallery

`http://localhost:5173/dev/widgets` renders every widget type against fixtures —
no NATS connection, no login, no dashboard. Dev builds only; the route is
registered inside `if (import.meta.env.DEV)` so it is dropped from a production
bundle rather than merely hidden.

### Type-check only
```bash
npx vue-tsc
```

### Building for Production
```bash
npm run build
```
This compiles the application into `../pb_public`. The Go binary embeds this directory, allowing the entire platform to be deployed as a single executable.

---

## 🔌 NATS Connection Setup

To enable Live State and Visualizer live widgets:

1.  **NATS Server:** Run `stone-age serve --nats`, or a `nats-server` on the `nats.conf` that `nats export` writes. Both listen for browsers on port 9222. In a config of your own, use `websocket { port: 9222, no_tls: true }` or a `tls` block: nats-server refuses to start without one of them.
2.  **User Settings:**
    *   Go to **Settings** in the UI.
    *   Select your **Operational Identity** (links your web user to a NATS User/Creds file).
    *   Enable **Auto-connect**.
    *   Add a URL only to override the server's default on this device, for example to reach a local leaf node.
3.  **Live State:** Navigate to a Location or Thing with a valid `Code` to see the live KV dashboard, or drop live widgets onto a Visualizer dashboard.
