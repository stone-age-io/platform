# Security policy

## Reporting a vulnerability

Use GitHub's private vulnerability reporting: open the
[Security tab](https://github.com/stone-age-io/platform/security) and choose
**Report a vulnerability**. That keeps the report private until there is a fix,
and it needs no separate mailbox.

Please do not open a public issue for anything that lets one tenant read or
write another tenant's data, or that lets any identity obtain NATS or Nebula
credentials it should not have.

**Response expectations.** This is a one-maintainer project, and the maintainer
also does field installation work — some weeks are spent on a ladder. A realistic
commitment rather than a flattering one:

| | |
|---|---|
| Acknowledgement | within 5 working days |
| First assessment | within 15 working days |
| Fix for a confirmed tenant-isolation or credential issue | prioritised over all other work |

If you have heard nothing after two weeks, ping the report again — it means the
notification was missed, not that it was judged unimportant.

## Supported versions

Only the newest release gets fixes. There are no maintenance branches, before or
after 1.0, so upgrade to get a fix. Before 1.0 a minor version can break
something, so pin what you deploy.

## What to look at first

Two places carry nearly all of the security-relevant surface, and both are worth
knowing before you go hunting.

**`schema.json` is the enforcement layer.** The PocketBase API rules in that file
are the *only* thing enforcing tenant isolation and privilege boundaries. The
supporting libraries (`pb-nats`, `pb-nebula`, `pb-audit`) contain no
tenancy logic at all — they never reference `organization`. The console's
capability map (`ui/src/stores/auth.ts`) is navigation convenience, not a
boundary: a role that cannot see a screen can still call the API. So a finding
phrased as "the UI lets role X do Y" is a UI bug; a finding phrased as "`curl` as
role X does Y" is a security bug.

Those rules are plain strings in a JSON file, with no compiler and no type
checker. `scripts/test-authz.sh` stands up a throwaway server and asserts every
authorization behaviour it covers against it, and CI runs it on every pull
request. The count lives in `EXPECTED_CHECKS` at the top of the script and is
deliberately not repeated here, so the two cannot disagree. If you find a hole, a
failing check in that script is the most useful possible bug report.

**Credentials live in rows, not behind hidden fields.** `nats_users.creds_file`
and `nebula_hosts.config_yaml` are deliberately readable: the identity that owns
them needs them (the browser opens its own NATS connection; an admin downloads a
host config). What protects them is *which rows* a caller can see. A report that
one of these fields is "exposed" needs to show a caller reading a row that is not
theirs.

**At-rest encryption covers minting keys, not issued credentials.** With
`nats.encryption_key` and `nebula.encryption_key` set, the operator seed, the
account seeds and signing keys, and the Nebula CA private key are encrypted in
the database. `nats_users.creds_file` and `nebula_hosts.config_yaml` are **not**,
and cannot usefully be: a `.creds` file *contains* the user seed by construction
(`jwt.FormatUserConfig`), and Nebula's PKI requires the host key inline. The
browser also reads `creds_file` straight from the API to open its own NATS
connection, and a browser can never hold the encryption key — so encrypting that
column would force every read through a server-side decrypting route.

So the boundary a stolen `pb_data/data.db` runs into, with the key held
separately, is this: the attacker **cannot mint new identities** — no operator
seed, no account signing keys, no CA key — but **does** obtain every existing
NATS credential and every overlay host config. That is the line the feature
actually defends, and it is worth stating because the two halves have very
different remediation costs:

- **NATS**: rotate the key pair. Set `revoke` on each `nats_users` row: pb-nats
  generates a new key pair, puts the old public key on the account's
  revocation list so every copy of the old `.creds` is rejected (at the hub at
  once; on a site's leaf node only after its agent's next leaf refresh), and leaves a
  working replacement on the record, which stays active. **Not** `regenerate`
  — it re-signs a JWT for the *same* stored seed and revokes nothing, and
  every stolen `creds_file` contains that seed, so the leaked credential keeps
  working. Central and scriptable, but each device then needs its replacement
  `.creds` redelivered (`GET /api/me/leaf-config`, the console download).
  `guardLinkedIdentity` in `hooks/active_flag.go` refuses `revoke` on the
  identity of a deactivated Thing. Those devices are already cut off:
  deactivation put their key on the revocation list. Reactivating one
  re-signs for the same leaked seed, so set `revoke` on it once it is active
  again.
- **Nebula**: re-issue *and* blocklist *and* redeliver. Set `renew` on each
  `nebula_hosts` row (Re-issue in the console): pb-nebula issues a new key pair
  and certificate, and puts the old certificate in `pki.blocklist` in every
  config under the organization's CA. There is no CRL, so the blocklist applies
  when each peer's config is redeployed, and the host is cut off until its own
  new config is. This is the expensive half. For a whole organization, rotating
  its Nebula CA is cheaper: once `finish` runs, nothing the old CA signed
  verifies, and no blocklist grows.

**Except for a device-held key.** A Thing created with "Key held by device"
(`device_key` on its `nats_users` and `nebula_hosts` rows) made its own key
pairs and sent only the public halves (`POST /api/me/keys`). Its row holds no
seed, no `creds_file` and no Nebula private key, so a stolen database holds no
usable credential for it, and neither half needs the remediation above. The
boundary for those devices is the one at-rest encryption was meant to give: a
thief can mint *new* identities only with the signing keys, and cannot use the
existing ones. Device-held keys are for Things only; console users keep
platform-held keys (`plans/device-held-keys.md` says why).

Treat a `pb_data` compromise as requiring both. The controls that actually
address it are operational rather than cryptographic — full-disk encryption on
the host, encrypted backups, and for tenants who need the blast radius to be
zero by construction, a dedicated single-tenant deployment with its own
database, operator seed and CA.

## Dismissed advisories, and why

One dependency advisory is carried unpatched on purpose. It is recorded
here rather than only in a Dependabot dismissal, because that comment is capped
at 280 characters and lives outside the repository.

- **GHSA-q7pp-wcgr-pffx** — `github.com/disintegration/imaging` ≤1.6.2, low. A
  panic (integer index out of range in `Grayscale`) when scanning a crafted
  **TIFF**; the advisory itself notes it is unclear whether this has any
  security consequence. Transitive, via `pocketbase/tools/filesystem`'s
  thumbnail generation.

  **Not reachable here: nothing accepts a TIFF.** All five file fields in
  `schema.json` restrict `mimeTypes` to image types that exclude it:
  `users.avatar`, `locations.floorplan` and `organizations.logo` to jpeg, png,
  svg+xml, gif and webp, and `things.photo` and `locations.photo` to jpeg, png
  and webp. PocketBase sniffs file content rather than trusting the extension,
  so a renamed TIFF is rejected on upload, and `imaging` only ever sees a file
  that got past that check. `organizations.logo`, `things.photo` and
  `locations.photo` declare `thumbs`.

  There is also no fix to take: `disintegration/imaging` was last released in
  2019 and the advisory lists no patched version. **Revisit if a TIFF mime type
  is ever added to a file field**, or if PocketBase drops the dependency.

## Out of scope

- Anything requiring PocketBase superuser access. A superuser bypasses every API
  rule by design; that account is the platform operator.
- Missing hardening in a self-hosted deployment that
  [`operations.md`](https://github.com/stone-age-io/platform-docs/blob/main/docs/operations.md) tells you to
  configure — for example running without `nats.encryption_key` set, or exposing
  the admin panel to the internet.
- The public demo instance's data. Its traffic is simulated.
- Denial of service by an authenticated tenant against their own account limits.
