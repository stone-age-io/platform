#!/usr/bin/env bash
#
# Regression guard for the PocketBase API rules in schema.json.
#
# API rules are the ONLY thing enforcing tenant isolation and privilege
# boundaries in this platform -- pb-nats and pb-nebula contain no tenancy logic
# at all. They are also plain strings in a JSON file with no compiler and no
# type checker, so a typo silently opens a hole. This script exercises the ones
# that matter against a real server.
#
# It builds the binary, brings up a throwaway database, runs the checks, and
# tears everything down. Nothing touches pb_data/.
#
#   ./scripts/test-authz.sh
#   PORT=18123 ./scripts/test-authz.sh     # if the default port is busy
#   KEEP=1 ./scripts/test-authz.sh         # keep the temp dir + server log
#
# Requires: go, curl, node (node is only used as a JSON parser).
#
# Reading the output: PocketBase answers 404 -- not 403 -- when an update rule
# rejects a request, deliberately, so it does not leak whether the record
# exists. A denial is therefore "403|400|404". Because a blanket deny would
# also produce those codes, every deny check below is paired with an allow
# check on the SAME record, proving the rule discriminates on body content
# rather than just refusing everything.

set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

PORT="${PORT:-18099}"
API="http://127.0.0.1:$PORT/api"
EXPECTED_CHECKS=369        # bump when you add a check; guards against silent early exits
SU_EMAIL="su@authz.test"
SU_PASS="SuperSecret123!"

EXT=""
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) EXT=".exe" ;; esac
BIN_BASE="stone-age-authz-test"
BIN="./$BIN_BASE$EXT"

WORK="$(mktemp -d)"
SRV_PID=""
PASS=0
FAIL=0

cleanup() {
  if [ -n "$SRV_PID" ]; then
    kill "$SRV_PID" 2>/dev/null
    # Git Bash cannot reliably signal a native Windows child process, so fall
    # back to killing it by name. The binary name is unique to this script.
    if [ -n "$EXT" ] && command -v powershell.exe >/dev/null 2>&1; then
      powershell.exe -NoProfile -Command \
        "Get-Process -Name '$BIN_BASE' -ErrorAction SilentlyContinue | Stop-Process -Force" \
        >/dev/null 2>&1
    fi
    wait "$SRV_PID" 2>/dev/null
  fi
  if [ "${KEEP:-}" = "1" ]; then
    echo "kept: $WORK (server log: $WORK/server.log)"
  else
    rm -rf "$WORK" "$BIN"
  fi
}
trap cleanup EXIT

die() { echo "FATAL: $*" >&2; exit 1; }

# ---------------------------------------------------------------- test harness

# j <json> <key> -> top-level value ('' if absent)
#
# String(v) is load-bearing. console.log hands a non-string to util.inspect,
# which COLOURS numbers and booleans -- so `j` returned a value wrapped in ANSI
# escapes and every comparison against a count or a boolean silently stopped
# matching. It cost 17 of the 194 checks, and it depends on the Node build and
# the environment rather than on anything in this repo, so CI stayed green while
# a local run failed. assert_json_plain below is the canary.
j() {
  node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const v=JSON.parse(s)['$2'];console.log(v===undefined||v===null?'':String(v))}catch(e){console.log('')}})" <<<"$1"
}

# jn <json> <js-expr> -> expression evaluated against the parsed body as `o`
# e.g. jn "$RBODY" 'o.items[0].id'
jn() {
  node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const o=JSON.parse(s);const v=($2);console.log(v===undefined||v===null?'':String(v))}catch(e){console.log('')}})" <<<"$1"
}

# expect <label> <expected-http, |-separated> <actual-http> <body>
expect() {
  if [[ "$3" =~ ^($2)$ ]]; then
    echo "  PASS  $1 (HTTP $3)"
    PASS=$((PASS + 1))
  else
    echo "  FAIL  $1 -- expected HTTP $2, got $3"
    echo "        $(head -c 300 <<<"$4")"
    FAIL=$((FAIL + 1))
  fi
}

# ok <label> / no <label> -- for assertions that are not about a status code
ok() { echo "  PASS  $1"; PASS=$((PASS + 1)); }
no() { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }

# req <method> <path> [token] [json-body] -> sets RCODE, RBODY
req() {
  local args=(-s -w '\n%{http_code}' -X "$1" "$API$2" -H 'Content-Type: application/json')
  [ -n "${3:-}" ] && args+=(-H "Authorization: ${3}")
  [ -n "${4:-}" ] && args+=(-d "${4}")
  local out
  out=$(curl "${args[@]}")
  RCODE=$(tail -n1 <<<"$out")
  RBODY=$(sed '$d' <<<"$out")
}

# ------------------------------------------------------------------- bring up

for tool in go curl node; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is required but not on PATH"
done

# The canary for the j/jn helpers. They are the only JSON parser in this script,
# so a helper that corrupts its output does not fail loudly -- it degrades a
# comparison into a mismatch, and the check reports whatever its else branch
# says. That has happened: console.log colours numbers and booleans, so every
# count and every flag came back wrapped in ANSI escapes and 17 checks went red
# for no reason while one went green for no reason.
#
# This runs BEFORE the counted checks and dies rather than incrementing FAIL,
# because a broken parser invalidates the run rather than failing one assertion.
assert_json_plain() {
  local got want
  for pair in 'n|4|{"n":4}' 'b|true|{"b":true}' 's|hi|{"s":"hi"}'; do
    IFS='|' read -r key want body <<<"$pair"
    got=$(j "$body" "$key")
    [ "$got" = "$want" ] || die "the j() helper mangled $body -- got $(printf %q "$got"), want $(printf %q "$want"). Comparisons in this script cannot be trusted; see the note above j()."
  done
  got=$(jn '{"items":[1,2]}' 'o.items.length')
  [ "$got" = "2" ] || die "the jn() helper mangled a length -- got $(printf %q "$got"), want 2."
}
assert_json_plain

if curl -s -o /dev/null -m 2 "$API/health"; then
  die "something is already listening on port $PORT. Re-run with PORT=<free port>."
fi

echo "=== building ==="
go build -o "$BIN" . || die "build failed"

echo "=== initialising a throwaway database in $WORK ==="
# Same order as a real deployment: superuser, then schema, then serve.
"$BIN" superuser upsert "$SU_EMAIL" "$SU_PASS" --dir "$WORK/pb_data" >/dev/null 2>&1 \
  || die "superuser upsert failed"
"$BIN" migrate up --dir "$WORK/pb_data" >/dev/null 2>&1 || die "migrate up failed"

# A leaf URL, because /api/me/leaf-config refuses to serve without one. Nothing
# dials it here; check 12 only needs the route to answer.
STONE_AGE_NATS_LEAF_URL="nats-leaf://127.0.0.1:7422" \
  "$BIN" serve --http "127.0.0.1:$PORT" --dir "$WORK/pb_data" >"$WORK/server.log" 2>&1 &
SRV_PID=$!

for _ in $(seq 1 40); do
  curl -s -o /dev/null -m 1 "$API/health" && break
  sleep 0.25
done
curl -s -o /dev/null -m 1 "$API/health" || {
  echo "--- server log ---"; cat "$WORK/server.log"; die "server never became ready"
}

# --------------------------------------------------------------------- fixtures

echo ""
echo "=== setup (as superuser; API rules are bypassed) ==="
req POST /collections/_superusers/auth-with-password "" \
  "{\"identity\":\"$SU_EMAIL\",\"password\":\"$SU_PASS\"}"
SU=$(j "$RBODY" token)
[ -z "$SU" ] && die "superuser auth failed: $RBODY"

mkuser() { # <email> -> id
  req POST /collections/users/records "$SU" \
    "{\"email\":\"$1\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"name\":\"$1\",\"emailVisibility\":true,\"verified\":true}"
  j "$RBODY" id
}
ALICE=$(mkuser alice@test.local)
BOB=$(mkuser bob@test.local)
DASH=$(mkuser dashboard@test.local)
VIEW=$(mkuser viewer@test.local)
EVE=$(mkuser eve@test.local)
[ -z "$ALICE" ] && die "user create failed: $RBODY"
echo "  users: alice=$ALICE bob=$BOB dashboard=$DASH viewer=$VIEW eve=$EVE"

req POST /collections/organizations/records "$SU" \
  "{\"name\":\"TestOrg\",\"owner\":\"$ALICE\",\"active\":true}"
ORG=$(j "$RBODY" id)
req POST /collections/organizations/records "$SU" \
  "{\"name\":\"OtherOrg\",\"owner\":\"$EVE\",\"active\":true}"
ORG2=$(j "$RBODY" id)
[ -z "$ORG" ] || [ -z "$ORG2" ] && die "org create failed: $RBODY"
echo "  orgs: TestOrg=$ORG OtherOrg=$ORG2"

# alice's owner membership is created for her by hooks.RegisterOrgMembership; add the others.
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$BOB\",\"organization\":\"$ORG\",\"role\":\"member\"}"
MBOB=$(j "$RBODY" id)
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$DASH\",\"organization\":\"$ORG\",\"role\":\"dashboard\"}"
MDASH=$(j "$RBODY" id)
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$VIEW\",\"organization\":\"$ORG\",\"role\":\"viewer\"}"
MVIEW=$(j "$RBODY" id)
[ -z "$MBOB" ] && die "membership create failed: $RBODY"
[ -z "$MVIEW" ] && die "viewer membership create failed (is 'viewer' in the role select?): $RBODY"
for u in "$ALICE" "$BOB" "$DASH" "$VIEW"; do
  req PATCH "/collections/users/records/$u" "$SU" "{\"current_organization\":\"$ORG\"}"
done
echo "  memberships: bob=$MBOB dashboard=$MDASH viewer=$MVIEW"

# NATS identities. Creating the org auto-provisions its account (and a default
# role); fall back to creating a role if this deployment does not.
req GET "/collections/nats_accounts/records?filter=(organization='$ORG')" "$SU"
ACCT=$(jn "$RBODY" 'o.items[0].id')
[ -z "$ACCT" ] && die "org did not get a NATS account: $RBODY"
req GET "/collections/nats_roles/records?filter=(organization='$ORG')" "$SU"
NROLE=$(jn "$RBODY" 'o.items[0].id')
if [ -z "$NROLE" ]; then
  req POST /collections/nats_roles/records "$SU" \
    "{\"name\":\"test-role\",\"organization\":\"$ORG\",\"publish_permissions\":[\"test.>\"],\"subscribe_permissions\":[\"test.>\"]}"
  NROLE=$(j "$RBODY" id)
fi
[ -z "$NROLE" ] && die "could not obtain a NATS role: $RBODY"

mknats() { # <nats_username> -> id
  req POST /collections/nats_users/records "$SU" \
    "{\"email\":\"$1@nats.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"nats_username\":\"$1\",\"account_id\":\"$ACCT\",\"role_id\":\"$NROLE\",\"organization\":\"$ORG\",\"active\":true}"
  j "$RBODY" id
}
# BOB_NATS is linked to bob's membership -- this is the identity his browser
# connects with, and the one row he is allowed to see. DEV_NATS belongs to a
# device and must stay invisible to him.
BOB_NATS=$(mknats bob-ui)
DEV_NATS=$(mknats device-1)
[ -z "$BOB_NATS" ] || [ -z "$DEV_NATS" ] && die "nats_user create failed: $RBODY"
req PATCH "/collections/memberships/records/$MBOB" "$SU" "{\"nats_user\":\"$BOB_NATS\"}"
echo "  nats identities: bob-ui=$BOB_NATS device-1=$DEV_NATS (account=$ACCT role=$NROLE)"

# A Thing, for the identity-link checks.
req POST /collections/things/records "$SU" \
  "{\"email\":\"thing1@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Thing One\",\"code\":\"TH1\",\"organization\":\"$ORG\"}"
THING=$(j "$RBODY" id)
[ -z "$THING" ] && die "thing create failed: $RBODY"
echo "  thing: $THING"

login() {
  req POST /collections/users/auth-with-password "" \
    "{\"identity\":\"$1\",\"password\":\"Password123!\"}"
  j "$RBODY" token
}
TA=$(login alice@test.local)   # owner
TB=$(login bob@test.local)     # member
TG=$(login dashboard@test.local)   # dashboard
TV=$(login viewer@test.local)  # viewer -- read-only staff
[ -z "$TA" ] || [ -z "$TB" ] || [ -z "$TG" ] || [ -z "$TV" ] && die "user login failed: $RBODY"

# ----------------------------------------------------------------- the checks

echo ""
echo "=== 1. is_operator freeze (THE critical hole) ==="
# A platform operator reads every tenant's data, including audit_logs, which
# used to carry the NATS operator seed. users.updateRule guarded only
# current_organization, so this single PATCH was unauthenticated-to-root.
req PATCH "/collections/users/records/$BOB" "$TB" '{"is_operator":true}'
expect "member cannot self-grant is_operator" "403|400|404" "$RCODE" "$RBODY"
req GET "/collections/users/records/$BOB" "$TB"
# Assert the SAFE value, never the unsafe one. `j` returns an empty string for
# an absent field, an unparseable body or a request that failed outright, so
# `!= "true"` passes on every one of those without the record having been read
# at all. This was the only inverted check in the file and it was therefore the
# only one the ANSI bug turned into a silent PASS instead of a noisy FAIL -- on
# the section this script calls THE critical hole.
if [ "$(j "$RBODY" is_operator)" = "false" ]; then
  ok "is_operator still false after the attempt"
else
  no "is_operator got set, or the record could not be read back to prove it did not"
fi
req PATCH "/collections/users/records/$BOB" "$TB" '{"name":"Bob Renamed"}'
expect "normal profile update still works" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 2. membership self-escalation and tenant hopping ==="
req PATCH "/collections/memberships/records/$MBOB" "$TB" '{"role":"owner"}'
expect "member cannot promote self to owner" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/memberships/records/$MBOB" "$TB" '{"role":"admin"}'
expect "member cannot promote self to admin" "403|400|404" "$RCODE" "$RBODY"
# Re-links the SAME identity rather than clearing it: this exercises the same
# rule branch, but sections 7 and 9 need the link to survive.
req PATCH "/collections/memberships/records/$MBOB" "$TB" "{\"nats_user\":\"$BOB_NATS\"}"
expect "self nats_user link still works (Settings page)" 200 "$RCODE" "$RBODY"
# The self branch may keep or clear the link but never choose it: nats_users
# branch 2 serves the creds_file of whatever identity the membership names, and
# every nats_users id in the org is readable off things.nats_user. Before this,
# dashboard -- the zero-authority role -- could link itself to a device identity
# and read its seed. relation_tenancy only refuses ANOTHER tenant, so this is
# a same-org hole no hook covered.
req PATCH "/collections/memberships/records/$MDASH" "$TG" "{\"nats_user\":\"$DEV_NATS\"}"
expect "dashboard cannot point its own membership at another identity" "403|400|404" "$RCODE" "$RBODY"
req GET "/collections/nats_users/records/$DEV_NATS" "$TG"
expect "...so the device credential stays unreadable to it" 404 "$RCODE" "$RBODY"
req PATCH "/collections/memberships/records/$MDASH" "$TA" "{\"nats_user\":\"$DEV_NATS\"}"
expect "owner CAN link dashboard to an identity (same payload, so the deny was authz)" 200 "$RCODE" "$RBODY"
req PATCH "/collections/memberships/records/$MDASH" "$TG" '{"nats_user":""}'
expect "dashboard CAN clear its own identity link" 200 "$RCODE" "$RBODY"
req PATCH "/collections/memberships/records/$MBOB" "$TB" "{\"organization\":\"$ORG2\"}"
expect "cannot move own membership into another tenant" "403|400|404" "$RCODE" "$RBODY"
# Only the self branch froze `user`, and an organizations.owner branch that
# outlived the owner membership let a removed owner re-point any row in the org
# at themselves. eve is outside this org, so the unique (user, organization)
# index cannot refuse it for the wrong reason.
req PATCH "/collections/memberships/records/$MBOB" "$TA" "{\"user\":\"$EVE\"}"
expect "owner cannot re-point a membership at another user" "403|400|404" "$RCODE" "$RBODY"
req GET "/collections/memberships/records/$MBOB" "$SU"
if [ "$(j "$RBODY" user)" = "$BOB" ]; then
  ok "...and the membership still names bob"
else
  no "membership user changed, or the record could not be read back to prove it did not"
fi
# organizations.owner grants nothing: the membership role is the authority.
# The rules used to carry an owner branch that ignored the role, so an owner an
# admin had demoted could simply PATCH their own role back.
req GET "/collections/memberships/records?filter=(user='$ALICE'%26%26organization='$ORG')" "$SU"
MALICE=$(jn "$RBODY" 'o.items[0].id')
[ -z "$MALICE" ] && die "alice has no owner membership: $RBODY"
req PATCH "/collections/memberships/records/$MALICE" "$SU" '{"role":"dashboard"}'
req PATCH "/collections/memberships/records/$MALICE" "$TA" '{"role":"owner"}'
expect "a demoted owner cannot restore their own role" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/memberships/records/$MALICE" "$SU" '{"role":"owner"}' # reset
req PATCH "/collections/memberships/records/$MALICE" "$TA" '{"role":"owner"}'
expect "...and CAN send it once the membership says owner (same request, so the deny was the role)" 200 "$RCODE" "$RBODY"
req PATCH "/collections/memberships/records/$MBOB" "$TA" '{"role":"admin"}'
expect "owner CAN change a member's role (admin UX intact)" 200 "$RCODE" "$RBODY"
req PATCH "/collections/memberships/records/$MBOB" "$SU" '{"role":"member"}' # reset

echo ""
echo "=== 3. 'dashboard' no longer passes admin checks ==="
# The old rules said role ?!= "member", which any role other than member
# satisfied -- including dashboard, a deliberately low-trust role.
req POST /collections/thing_types/records "$TG" \
  "{\"name\":\"DashType\",\"code\":\"BT1\",\"organization\":\"$ORG\"}"
expect "dashboard cannot create thing_types" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/invites/records "$TG" \
  "{\"email\":\"x@test.local\",\"organization\":\"$ORG\",\"role\":\"member\"}"
expect "dashboard cannot invite users" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/thing_type_operations/records "$TG" \
  "{\"name\":\"dash_op\",\"capability\":\"publish\",\"subject_suffix\":\"x\",\"organization\":\"$ORG\"}"
expect "dashboard cannot create thing_type_operations" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/thing_types/records "$TA" \
  "{\"name\":\"OwnerType\",\"code\":\"OT1\",\"organization\":\"$ORG\"}"
expect "owner CAN still create thing_types" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 4. anonymous signup requires a pending invite ==="
req POST /collections/users/records "" \
  '{"email":"attacker@evil.test","password":"Password123!","passwordConfirm":"Password123!"}'
expect "uninvited anonymous signup blocked" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/invites/records "$TA" \
  "{\"email\":\"carol@test.local\",\"organization\":\"$ORG\",\"role\":\"member\"}"
expect "owner can create an invite" 200 "$RCODE" "$RBODY"
req POST /collections/users/records "" \
  '{"email":"carol@test.local","password":"Password123!","passwordConfirm":"Password123!","name":"Carol","emailVisibility":true}'
expect "INVITED anonymous signup still works" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 5. cross-tenant org switch ==="
req PATCH "/collections/users/records/$BOB" "$TB" "{\"current_organization\":\"$ORG2\"}"
expect "cannot switch into an org you do not belong to" "403|400|404" "$RCODE" "$RBODY"

echo ""
echo "=== 6. operator seed no longer reaches the API or audit_logs ==="
# The four secret fields are hidden:true. Superusers are intentionally exempt
# from field hiding in direct API responses, so the checks below assert the
# superuser CAN see them -- and that the seed still never lands in audit_logs,
# which is the table ordinary operators can read.
req POST /collections/nats_system_operator/records "$SU" \
  '{"name":"TESTOP","public_key":"OPUB","private_key":"PRIV-LEAK-CANARY","seed":"SOSEEDLEAKCANARY","signing_public_key":"SPUB","signing_private_key":"SPRIV-LEAK-CANARY","signing_seed":"SSEEDLEAKCANARY"}'
OPID=$(j "$RBODY" id)
if grep -q "LEAK-CANARY\|LEAKCANARY" <<<"$RBODY"; then
  ok "superuser sees the seed on create (by design; admin panel needs it)"
else
  no "create response unexpectedly omitted the seed for a superuser"
fi
req GET "/collections/nats_system_operator/records/$OPID" "$SU"
if grep -q "LEAK-CANARY\|LEAKCANARY" <<<"$RBODY"; then
  ok "superuser GET sees the seed (by design); non-superusers have no read rule at all"
else
  no "superuser GET unexpectedly omitted the seed"
fi
sleep 1 # audit writes are asynchronous
req GET "/collections/audit_logs/records?perPage=200&filter=collection_name='nats_system_operator'" "$SU"
if [ "$(j "$RBODY" totalItems)" = "0" ]; then
  ok "EventFilter kept nats_system_operator out of audit_logs (0 rows)"
else
  no "$(j "$RBODY" totalItems) audit row(s) exist for nats_system_operator"
fi
req GET "/collections/audit_logs/records?perPage=500" "$SU"
if grep -q "LEAK-CANARY\|LEAKCANARY" <<<"$RBODY"; then
  no "canary seed found somewhere in audit_logs"
else
  ok "no canary seed anywhere in audit_logs"
fi

echo ""
echo "=== 7. credential broadcast: scoped by ROW, not by hidden fields ==="
# nats_users.listRule used to be "any member of the org sees every identity in
# it", and creds_file embeds the NATS seed -- so any member could download every
# device credential. The fix narrows which ROWS are visible rather than hiding
# the field, because the field has to stay readable to the identity that owns it
# (the browser's own NATS connection, and the agent's own credential).
req GET "/collections/nats_users/records" "$TB"
expect "member can query nats_users (rule parses; back-relation resolves)" 200 "$RCODE" "$RBODY"
if [ "$(j "$RBODY" totalItems)" = "1" ]; then
  ok "member sees exactly ONE nats identity (not the whole org)"
else
  no "member sees $(j "$RBODY" totalItems) nats identities, expected 1"
fi
if [ "$(jn "$RBODY" 'o.items[0].id')" = "$BOB_NATS" ]; then
  ok "the one row a member sees is their own linked identity"
else
  no "member's single visible row is $(jn "$RBODY" 'o.items[0].id'), expected $BOB_NATS"
fi
# Load bearing: without this the browser cannot open its NATS connection at all.
req GET "/collections/nats_users/records/$BOB_NATS" "$TB"
CREDS_BEFORE=$(j "$RBODY" creds_file)
if [ -n "$CREDS_BEFORE" ]; then
  ok "member CAN still read their own creds_file (browser NATS connection intact)"
else
  no "member cannot read their own creds_file -- the UI NATS connection is broken"
fi
req GET "/collections/nats_users/records/$DEV_NATS" "$TB"
expect "member cannot read another identity's credential" "403|400|404" "$RCODE" "$RBODY"
req GET "/collections/nats_users/records" "$TA"
if [ "$(j "$RBODY" totalItems)" -ge 2 ] 2>/dev/null; then
  ok "owner still sees every identity in the org (admin UX intact)"
else
  no "owner sees $(j "$RBODY" totalItems) identities, expected >= 2"
fi

echo ""
echo "=== 8. infrastructure writes are owner/admin only ==="
# The escalation this closes: publish_permissions on a nats_users record is
# copied verbatim into the JWT pb-nats signs, so a member who could write this
# collection could self-grant publish ">" and be handed a signed JWT for it.
# Each deny is paired with the SAME request as owner, so a 400 from validation
# cannot be mistaken for a 400 from the rule.
req PATCH "/collections/nats_users/records/$BOB_NATS" "$TB" '{"publish_permissions":[">"]}'
expect "member cannot grant themselves publish '>' on their own identity" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/nats_users/records/$BOB_NATS" "$TA" '{"publish_permissions":[">"]}'
expect "owner CAN set publish permissions (same request, so the deny was authz)" 200 "$RCODE" "$RBODY"

natsuser_payload() { # <username>
  echo "{\"email\":\"$1@nats.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"nats_username\":\"$1\",\"account_id\":\"$ACCT\",\"role_id\":\"$NROLE\",\"organization\":\"$ORG\",\"active\":true}"
}
req POST /collections/nats_users/records "$TB" "$(natsuser_payload member-minted)"
expect "member cannot mint a NATS identity" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nats_users/records "$TA" "$(natsuser_payload owner-minted)"
expect "owner CAN mint a NATS identity (same payload)" 200 "$RCODE" "$RBODY"
req POST /collections/nats_users/records "$TG" "$(natsuser_payload dashboard-minted)"
expect "dashboard cannot mint a NATS identity" "403|400|404" "$RCODE" "$RBODY"

role_payload() { echo "{\"name\":\"$1\",\"organization\":\"$ORG\",\"publish_permissions\":[\">\"]}"; }
req POST /collections/nats_roles/records "$TB" "$(role_payload member-role)"
expect "member cannot create a NATS role (2nd path to the same escalation)" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nats_roles/records "$TA" "$(role_payload owner-role)"
expect "owner CAN create a NATS role (same payload)" 200 "$RCODE" "$RBODY"

req GET "/collections/nebula_ca/records?filter=(organization='$ORG')" "$SU"
CA=$(jn "$RBODY" 'o.items[0].id')
[ -z "$CA" ] && die "org did not get a Nebula CA: $RBODY"
net_payload() { echo "{\"name\":\"$1\",\"cidr_range\":\"10.42.0.0/16\",\"ca_id\":\"$CA\",\"organization\":\"$ORG\"}"; }
req POST /collections/nebula_networks/records "$TB" "$(net_payload member-net)"
expect "member cannot create a Nebula network" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nebula_networks/records "$TA" "$(net_payload owner-net)"
expect "owner CAN create a Nebula network (same payload)" 200 "$RCODE" "$RBODY"
NET=$(j "$RBODY" id)

host_payload() { # <hostname> <ip>
  echo "{\"email\":\"$1@hosts.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"hostname\":\"$1\",\"overlay_ip\":\"$2\",\"network_id\":\"$NET\",\"organization\":\"$ORG\"}"
}
req POST /collections/nebula_hosts/records "$TB" "$(host_payload member-host 10.42.0.11)"
expect "member cannot mint a Nebula host identity" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nebula_hosts/records "$TA" "$(host_payload owner-host 10.42.0.12)"
expect "owner CAN mint a Nebula host (same payload)" 200 "$RCODE" "$RBODY"
HOST=$(j "$RBODY" id)

# A minted host must be born ACTIVE, and that is a DEPENDENCY contract rather
# than a platform rule -- which is why it is asserted here. host_payload above
# never sends `active`, PocketBase bools have no schema default, and pb-nebula
# writes an inactive host's certificate fingerprint into every peer's
# pki.blocklist. So a host that landed inactive would be refused by the whole
# network from the moment its certificate was signed: `POST /api/org/things`
# would provision devices that can never join the mesh, and nothing in the
# platform would report a fault. pb-nebula >= v0.2.0 forces the flag on create;
# this check is what notices if that is reverted or the dependency downgraded.
if [ "$(j "$RBODY" active)" = "true" ]; then
  ok "a minted Nebula host is born active (inactive means blocklisted at birth)"
else
  no "minted Nebula host landed inactive -- every peer will blocklist its certificate"
fi

# cidr_range is frozen once the network exists: changing it re-signs no host
# certificate, so every host here would stop routing until renewed one by one.
req PATCH "/collections/nebula_networks/records/$NET" "$TA" '{"cidr_range":"10.43.0.0/16"}'
expect "owner cannot change a network CIDR" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/nebula_networks/records/$NET" "$TA" '{"description":"renamed"}'
expect "owner CAN edit the same network (description)" 200 "$RCODE" "$RBODY"
req GET "/collections/nebula_hosts/records/$HOST" "$TB"
expect "member cannot read a host's config_yaml (it embeds the private key)" "403|400|404" "$RCODE" "$RBODY"

echo ""
echo "=== 9. Thing identity links, and self-service rotation ==="
# Members keep inventory CRUD, but not the identity relations: a Thing can read
# the credential of its own linked identity, so a member able to re-point
# things.nats_user at a privileged identity and then authenticate as the Thing
# would have a credential-theft path.
req PATCH "/collections/things/records/$THING" "$TB" '{"name":"Renamed By Member"}'
expect "member CAN still edit thing inventory fields" 200 "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$THING" "$TB" "{\"nats_user\":\"$DEV_NATS\"}"
expect "member cannot attach an identity to a thing" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$THING" "$TA" "{\"nats_user\":\"$DEV_NATS\"}"
expect "owner CAN attach an identity to a thing (same field)" 200 "$RCODE" "$RBODY"

# The same boundary on create. A create rule sees the record as submitted, so
# `@request.body.nats_user:changed = false` compared the body with itself and
# let a member create a Thing already linked to any identity in the org. The
# member branch now tests the new values instead. Each attempt has its own
# code, so a create that wrongly succeeds cannot make the next one fail for a
# duplicate code instead of the rule.
idlink_body() { # <code> [extra json fields]
  echo "{\"email\":\"${1,,}@idlink.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"$1\",\"code\":\"$1\",\"organization\":\"$ORG\"${2:-}}"
}
req POST /collections/things/records "$TB" "$(idlink_body IDL-1 ",\"nats_user\":\"$DEV_NATS\"")"
expect "member cannot create a thing already linked to a NATS identity" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/things/records "$TB" "$(idlink_body IDL-2 ",\"nebula_host\":\"$HOST\"")"
expect "member cannot create a thing already linked to a Nebula host" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/things/records "$TB" "$(idlink_body IDL-3)"
expect "member CAN create the same thing with no identity (so the denials were authz)" 200 "$RCODE" "$RBODY"
req POST /collections/things/records "$TA" "$(idlink_body IDL-4 ",\"nats_user\":\"$DEV_NATS\",\"nebula_host\":\"$HOST\"")"
expect "owner CAN create a thing linked to both identities (same fields)" 200 "$RCODE" "$RBODY"

# The Thing detail page renders its credential buttons behind
# `v-if="thing.expand?.nats_user"`. PocketBase drops an expand the caller may not
# view rather than failing the request, so the page degrades on its own for a
# member -- no UI change needed. That is worth asserting rather than assuming.
req GET "/collections/things/records/$THING?expand=nats_user" "$TB"
if [ "$RCODE" = "200" ] && [ -z "$(jn "$RBODY" 'o.expand && o.expand.nats_user && o.expand.nats_user.id')" ]; then
  ok "member loads the thing but gets no nats_user expand (credential UI self-hides)"
else
  no "member expand=nats_user returned HTTP $RCODE with expand $(jn "$RBODY" 'o.expand && o.expand.nats_user && o.expand.nats_user.id')"
fi
req GET "/collections/things/records/$THING?expand=nats_user" "$TA"
if [ "$(jn "$RBODY" 'o.expand && o.expand.nats_user && o.expand.nats_user.id')" = "$DEV_NATS" ]; then
  ok "owner DOES get the nats_user expand (same request, so the member's was authz)"
else
  no "owner expand=nats_user missing; expected $DEV_NATS"
fi

# Quick metadata edit from the detail page (MetadataCard) sends ONLY `metadata`.
# That is load-bearing rather than economical: the member branch of
# things.updateRule requires `nats_user:changed = false`, and a field absent from
# the body counts as unchanged. This Thing now HAS a linked identity (attached
# just above), which is exactly the live case -- so assert the partial update
# still passes with the relation populated, not merely on a bare record.
req PATCH "/collections/things/records/$THING" "$TB" '{"metadata":{"last_service":"2026-03-14"}}'
expect "member CAN patch only metadata on a thing with a linked identity" 200 "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$THING" "$TG" '{"metadata":{"last_service":"2026-03-15"}}'
expect "dashboard cannot patch a thing's metadata (same payload)" "403|400|404" "$RCODE" "$RBODY"

# Rotation is a route, not a rule: it must permit a write to exactly one field
# (`regenerate`), which a rule can only approximate with an :isset deny-list.
#
# Two separate traps here, and the second one cost a red CI run.
#
# Re-read creds IMMEDIATELY before rotating. An earlier check in section 8 PATCHes
# publish_permissions on this same record, and pb-nats re-mints the JWT on any
# API update whose JWT-relevant fields changed -- so comparing against a value
# captured earlier would pass whether or not the route did anything.
#
# Then wait out the second before rotating. A re-mint reuses the stored seed
# (pb-nats regenerateUserJWT clears jwt + creds_file and nothing else), so
# creds_file changes only if the JWT bytes do -- and a user JWT is deterministic
# apart from `iat`/`exp`, which are whole seconds: nats-io/jwt sets
# `IssuedAt = time.Now().UTC().Unix()`, derives the id as a deliberately
# "repeatable hash" of the claims, and signs with Ed25519, which is itself
# deterministic. Two mints in the same wall-clock second are byte-identical.
# Section 8's PATCH minted ~1s before this, so without the sleep this check is a
# coin flip on where the second boundary happens to fall -- it passed for months
# and then lost that flip on an unrelated commit (CI run 34085222361).
sleep 2
req GET "/collections/nats_users/records/$BOB_NATS" "$TB"
ROT_BEFORE=$(j "$RBODY" creds_file)
req POST "/me/nats-creds/rotate" "$TB" ""
expect "member CAN rotate their own credentials" 200 "$RCODE" "$RBODY"
# No sleep needed before re-reading: pb-nats handles `regenerate` on the model
# update hook, so the re-mint happens inside the same Save the route awaits.
req GET "/collections/nats_users/records/$BOB_NATS" "$TB"
ROT_AFTER=$(j "$RBODY" creds_file)

# pb-nats clears the flag in that same save. It still being set is the exact
# failure this section is named for, and unlike comparing credentials it cannot
# be defeated by a clock -- so assert it in its own right rather than trusting
# the byte comparison to catch a dead trigger.
if [ "$(j "$RBODY" regenerate)" = "false" ]; then
  ok "pb-nats consumed the regenerate flag (the trigger reached a model hook)"
else
  no "regenerate still set after rotation -- the route wrote the flag and nothing acted on it"
fi

if [ -n "$ROT_AFTER" ] && [ "$ROT_AFTER" != "$ROT_BEFORE" ]; then
  ok "rotation actually re-minted the credential"
else
  no "creds_file unchanged after rotation -- the route set the flag but nothing acted on it"
fi

# Rotation must not lift a suspension. pb-nats treats active=false as revoked
# and not reissued, but a regenerate mints a JWT issued after the revocation
# cutoff -- which NATS accepts. So without a guard in the route, the rotate
# button was a self-service un-suspend.
req PATCH "/collections/nats_users/records/$BOB_NATS" "$SU" '{"active":false}'
req POST "/me/nats-creds/rotate" "$TB" ""
expect "a suspended identity cannot rotate itself back to life" 403 "$RCODE" "$RBODY"
req PATCH "/collections/nats_users/records/$BOB_NATS" "$SU" '{"active":true}'
req POST "/me/nats-creds/rotate" "$TB" ""
expect "...and CAN once reactivated (same call, so the deny was the suspension)" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 10. deletion and org profile are management actions ==="
# things was the only collection left with a member-level delete; every other
# one (locations, thing_types, ...) already required owner/admin.
req POST /collections/things/records "$SU" \
  "{\"email\":\"thing2@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Thing Two\",\"code\":\"TH2\",\"organization\":\"$ORG\"}"
THING2=$(j "$RBODY" id)
[ -z "$THING2" ] && die "second thing create failed: $RBODY"
req DELETE "/collections/things/records/$THING2" "$TB"
expect "member cannot delete a thing" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/things/records/$THING2" "$TA"
expect "owner CAN delete a thing (same record, so the deny was authz)" "200|204" "$RCODE" "$RBODY"

# An organization record carries the tenancy flags and drives NATS/Nebula
# provisioning, so its profile is operator-only -- an org owner has no update path.
req PATCH "/collections/organizations/records/$ORG" "$TA" '{"name":"Renamed By Owner"}'
expect "org owner cannot update their own organization" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/users/records "$SU" \
  '{"email":"oper@test.local","password":"Password123!","passwordConfirm":"Password123!","name":"Operator","emailVisibility":true,"verified":true,"is_operator":true}'
OPER=$(j "$RBODY" id)
[ -z "$OPER" ] && die "operator user create failed: $RBODY"
TO=$(login oper@test.local)
req PATCH "/collections/organizations/records/$ORG" "$TO" '{"name":"Renamed By Operator"}'
expect "platform operator CAN update it (same field, so the deny was authz)" 200 "$RCODE" "$RBODY"

# With no rule consulting organizations.owner, a reassigned owner would hold
# nothing at all; the reassignment has to bring the membership with it.
HEIR=$(mkuser heir@test.local)
req PATCH "/collections/organizations/records/$ORG2" "$TO" "{\"owner\":\"$HEIR\"}"
expect "platform operator CAN reassign an organization's owner" 200 "$RCODE" "$RBODY"
req GET "/collections/memberships/records?filter=(user='$HEIR'%26%26organization='$ORG2')" "$SU"
if [ "$(jn "$RBODY" 'o.items[0]?.role')" = "owner" ]; then
  ok "...and the new owner holds an owner membership"
else
  no "the reassigned owner got no owner membership: $RBODY"
fi

# An operator onboards users; it does not mint operators. The operator branch
# of users.createRule was a bare is_operator check, so this POST used to succeed.
req POST /collections/users/records "$TO" \
  '{"email":"oper2@test.local","password":"Password123!","passwordConfirm":"Password123!","name":"Second Operator","is_operator":true}'
expect "operator cannot create another operator" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/users/records "$TO" \
  '{"email":"oper2@test.local","password":"Password123!","passwordConfirm":"Password123!","name":"Onboarded User"}'
expect "operator CAN create an ordinary user (same payload minus the flag)" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 11. dashboard is excluded from inventory writes ==="
# things create/update admitted a member through a branch that restricted the
# FIELDS (nats_user/nebula_host unchanged) without naming a ROLE, and locations
# had no role check at all -- so dashboard, the most restricted role, satisfied both.
# Same failure as the `role ?!= "member"` deny-list: say which roles may act.
req POST /collections/things/records "$TG" \
  "{\"email\":\"dashthing@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Dash Thing\",\"code\":\"BT1\",\"organization\":\"$ORG\"}"
expect "dashboard cannot create a thing" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/things/records "$TB" \
  "{\"email\":\"memberthing@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Member Thing\",\"code\":\"MT1\",\"organization\":\"$ORG\"}"
expect "member CAN create a thing (same payload, so the deny was authz)" 200 "$RCODE" "$RBODY"
MTHING=$(j "$RBODY" id)

# ...but never with a password the member knows. A member who could sign in as
# the Thing would read the credential of any identity an admin later attached.
# The create must carry a password, so a hook replaces it rather than a rule
# refusing it. Activated by the superuser so the authRule is not the reason.
req PATCH "/collections/things/records/$MTHING" "$SU" '{"active":true}'
req POST /collections/things/auth-with-password "" \
  '{"identity":"memberthing@test.local","password":"Password123!"}'
expect "a member cannot sign in as a thing with the password they created it with" "400|401|403" "$RCODE" "$RBODY"
req POST /collections/things/records "$TA" \
  "{\"email\":\"ownerthing@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Owner Thing\",\"code\":\"OWT1\",\"organization\":\"$ORG\",\"active\":true}"
expect "owner CAN create a thing with a password" 200 "$RCODE" "$RBODY"
req POST /collections/things/auth-with-password "" \
  '{"identity":"ownerthing@test.local","password":"Password123!"}'
expect "...and sign in with it (same flow, so the deny was the role)" 200 "$RCODE" "$RBODY"

# A replaced password is only half of it: the member still chose the Thing's
# email, and PocketBase serves request-password-reset on every auth collection
# with password auth, which things must keep for the agent. The reset is
# refused outright (hooks/thing_routes.go), so the mailbox a member names leads
# nowhere. The users call is the same endpoint and body shape, so the deny is
# the collection and not the request.
req POST /collections/things/request-password-reset "" '{"email":"memberthing@test.local"}'
expect "nobody can request a password reset for a thing" 403 "$RCODE" "$RBODY"
req POST /collections/users/request-password-reset "" '{"email":"bob@test.local"}'
expect "...while a user CAN (same endpoint, so the deny is the collection)" 204 "$RCODE" "$RBODY"
# Changing an auth record email needs things.manageRule, which is owner/admin,
# so a member cannot point an existing Thing at their own mailbox either.
req PATCH "/collections/things/records/$MTHING" "$TB" '{"email":"bob-inbox@test.local"}'
expect "a member cannot change a thing email" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$MTHING" "$TA" '{"email":"memberthing2@test.local"}'
expect "...an owner CAN (same field, so the deny was the role)" 200 "$RCODE" "$RBODY"

req PATCH "/collections/things/records/$THING" "$TG" '{"name":"Renamed By Dashboard"}'
expect "dashboard cannot edit a thing" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$THING" "$TB" '{"name":"Renamed By Member"}'
expect "member CAN edit a thing (same field, so the deny was authz)" 200 "$RCODE" "$RBODY"

req POST /collections/locations/records "$TG" \
  "{\"name\":\"Dashboard Location\",\"code\":\"BL1\",\"organization\":\"$ORG\"}"
expect "dashboard cannot create a location" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/locations/records "$TB" \
  "{\"name\":\"Member Location\",\"code\":\"ML1\",\"organization\":\"$ORG\"}"
expect "member CAN create a location (same payload, so the deny was authz)" 200 "$RCODE" "$RBODY"
MLOC=$(j "$RBODY" id)
req PATCH "/collections/locations/records/$MLOC" "$TG" '{"name":"Renamed By Dashboard"}'
expect "dashboard cannot edit a location" "403|400|404" "$RCODE" "$RBODY"

# Same quick metadata edit on the locations side (MetadataCard is shared).
req PATCH "/collections/locations/records/$MLOC" "$TB" '{"metadata":{"last_inspection":"2026-03-14"}}'
expect "member CAN patch only metadata on a location" 200 "$RCODE" "$RBODY"
req PATCH "/collections/locations/records/$MLOC" "$TG" '{"metadata":{"last_inspection":"2026-03-15"}}'
expect "dashboard cannot patch a location's metadata (same payload)" "403|400|404" "$RCODE" "$RBODY"

echo ""
echo "=== 11b. viewer reads the inventory and writes none of it ==="
# `viewer` is a tenant's read-only staff. It exists because the allowlists make it
# nearly free: a role value that appears in no write branch is denied everywhere
# by construction, so this section is asserting a property of the EXISTING rules
# rather than of any rule written for viewer. If one of these denies ever starts
# failing, some branch has grown a deny-list.
#
# What viewer is NOT: a read boundary. The read rules on things/locations/types
# are org-scoped with no role check, so viewer reads exactly what member reads --
# the first two checks pin that down deliberately, because the console hides
# write controls from a viewer and it would be easy to later mistake that for the
# server hiding data. It does not. UI navigation is not enforcement.
req GET "/collections/things/records?perPage=1" "$TV"
if [ "$RCODE" = "200" ] && [ "$(jn "$RBODY" 'o.totalItems > 0')" = "true" ]; then
  ok "viewer CAN list things (reads are org-scoped, not role-scoped)"
else
  no "viewer could not list things -- HTTP $RCODE, body $(head -c 200 <<<"$RBODY")"
fi
req GET "/collections/locations/records/$MLOC" "$TV"
expect "viewer CAN read a location record" 200 "$RCODE" "$RBODY"
req GET "/collections/thing_types/records?perPage=1" "$TV"
expect "viewer CAN read thing_types (the console needs them to render a Thing)" 200 "$RCODE" "$RBODY"

# Inventory writes: the line between viewer and member. Each deny is paired with
# the same call as member on the same record, so a blanket deny cannot pass.
req POST /collections/things/records "$TV" \
  "{\"email\":\"viewerthing@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Viewer Thing\",\"code\":\"VT1\",\"organization\":\"$ORG\"}"
expect "viewer cannot create a thing" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/things/records "$TB" \
  "{\"email\":\"pairthing@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Pair Thing\",\"code\":\"PT1\",\"organization\":\"$ORG\"}"
expect "member CAN create a thing (same payload, so the deny was authz)" 200 "$RCODE" "$RBODY"
PAIRTHING=$(j "$RBODY" id)

req PATCH "/collections/things/records/$PAIRTHING" "$TV" '{"name":"Renamed By Viewer"}'
expect "viewer cannot edit a thing" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$PAIRTHING" "$TB" '{"name":"Renamed By Member"}'
expect "member CAN edit that thing (same field, same record)" 200 "$RCODE" "$RBODY"

# MetadataCard's quick edit is the narrowest inventory write there is, so it is
# the one most likely to be let through by a branch that only froze the
# identity relations. It is a write, and viewer does not hold it.
req PATCH "/collections/things/records/$PAIRTHING" "$TV" '{"metadata":{"asset_tag":"viewer"}}'
expect "viewer cannot patch a thing's metadata" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$PAIRTHING" "$TB" '{"metadata":{"asset_tag":"member"}}'
expect "member CAN patch that thing's metadata (same field, same record)" 200 "$RCODE" "$RBODY"

req POST /collections/locations/records "$TV" \
  "{\"name\":\"Viewer Location\",\"code\":\"VL1\",\"organization\":\"$ORG\"}"
expect "viewer cannot create a location" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/locations/records/$MLOC" "$TV" '{"name":"Renamed By Viewer"}'
expect "viewer cannot edit a location" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/locations/records/$MLOC" "$TB" '{"name":"Renamed By Member Again"}'
expect "member CAN edit that location (same field, same record)" 200 "$RCODE" "$RBODY"

req DELETE "/collections/things/records/$PAIRTHING" "$TV"
expect "viewer cannot delete a thing" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/things/records/$PAIRTHING" "$TA"
expect "owner CAN delete that thing (same record, so the deny was authz)" "200|204" "$RCODE" "$RBODY"

# The route bypasses the API rules entirely (app.Save()), so its own role check
# is the only thing standing here -- viewer has to be denied twice over.
req POST "/org/things" "$TV" '{"name":"Viewer Route Thing","code":"viewer-route-1"}'
expect "viewer cannot create a thing through POST /api/org/things" "403|400" "$RCODE" "$RBODY"

# And viewer holds none of the admin surface either -- it sits below member, not
# beside it.
req POST /collections/thing_types/records "$TV" \
  "{\"name\":\"ViewerType\",\"code\":\"VTY1\",\"organization\":\"$ORG\"}"
expect "viewer cannot create thing_types" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/invites/records "$TV" \
  "{\"email\":\"v@test.local\",\"organization\":\"$ORG\",\"role\":\"member\"}"
expect "viewer cannot invite users" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/memberships/records/$MVIEW" "$TV" '{"role":"member"}'
expect "viewer cannot promote itself to member" "403|400|404" "$RCODE" "$RBODY"

echo ""
echo ""
echo "=== 12. /api/me/leaf-config: a gateway is a Thing ==="
# The route that replaces /api/leaf/bootstrap. A gateway is not a separate kind
# of record -- it is a Thing whose agent happens to run a NATS leaf server -- so
# this is bound to `things` and takes no record id: the target is the caller's
# own authenticated record, exactly like POST /api/me/nats-creds/rotate.
#
# There is deliberately NO marker, flag or capability check. Everything served
# is either public trust material (operator and account JWTs, verified by every
# server in the network) or the caller's own credential, which it must already
# hold to connect at all. A Thing that will never run a leaf node can ask, and
# learns nothing it could not already read.
req POST /collections/things/auth-with-password "" \
  '{"identity":"thing1@test.local","password":"Password123!"}'
TLC=$(j "$RBODY" token)
[ -z "$TLC" ] && die "thing login for leaf-config failed: $RBODY"

req GET "/me/leaf-config" "$TLC"
expect "a thing CAN reach /api/me/leaf-config" 200 "$RCODE" "$RBODY"
LC_MISSING=$(jn "$RBODY" \
  '["code","domain","creds","account_jwt","account_pub","operator_jwt","sys_account_jwt","sys_account_pub","hub_leaf_url","hub_domain"].filter(k=>!o[k]).join(",")')
if [ -z "$LC_MISSING" ]; then
  ok "leaf-config carries code, domain, creds, account/operator/sys JWTs and pubkeys, and the hub's leaf URL and domain"
else
  no "leaf-config response missing: $LC_MISSING"
fi

# The domain is the Thing's code, computed rather than stored. buildLeafConf
# writes it into BOTH `server_name` and `jetstream { domain }`, and the console
# matches a leaf's reported server_name back to a Thing's code to show a site
# online -- so a divergence makes every gateway look offline.
LC_DOMAIN=$(jn "$RBODY" 'o.domain === o.code ? "same" : o.domain + "!=" + o.code')
if [ "$LC_DOMAIN" = "same" ]; then
  ok "leaf-config domain is the thing's own code"
else
  no "leaf-config domain and code disagree: $LC_DOMAIN"
fi

# Same trap the bootstrap route had: without the real $SYS account JWT the
# generated conf cannot resolve the system account the operator JWT names, and
# nats-server refuses to start before JetStream is ever reached.
LC_SYS_DISTINCT=$(jn "$RBODY" 'o.sys_account_pub !== o.account_pub ? "yes" : "no"')
if [ "$LC_SYS_DISTINCT" = "yes" ]; then
  ok "leaf-config sys_account_pub is the system account, not a copy of the org account"
else
  no "leaf-config sys_account_pub equals account_pub -- the system account lookup is wrong"
fi

# Console and anonymous callers are not edge boxes. An org owner holding this
# would not be an escalation (it is public trust material), but the route exists
# for devices and the binding should say so.
req GET "/me/leaf-config" "$TA"
expect "org owner cannot reach /api/me/leaf-config" "401|403|404" "$RCODE" "$RBODY"
req GET "/me/leaf-config" ""
expect "anonymous cannot reach /api/me/leaf-config" "401|403|404" "$RCODE" "$RBODY"

# The reverse binding: redeeming an invitation is for users. A membership is a
# user's, so a Thing token is turned away at the route (403) instead of reaching
# the handler and failing on the membership save. The token is bogus on purpose:
# the user's 404 is the handler answering, which shows the route admitted them.
req POST "/org/invites/accept" "$TLC" '{"token":"no-such-invitation"}'
expect "a thing cannot reach /api/org/invites/accept" 403 "$RCODE" "$RBODY"
req POST "/org/invites/accept" "$TA" '{"token":"no-such-invitation"}'
expect "a user CAN reach /api/org/invites/accept (unknown token)" 404 "$RCODE" "$RBODY"

# And the collection this replaced is actually gone, not merely unused. Asked as
# a SUPERUSER so a 404 can only mean the collection does not exist -- a rule
# denial would be indistinguishable from a deletion for any other caller, which
# is how a "removed" collection stays quietly in the schema for a year.
req GET "/collections/leaf_nodes/records" "$SU"
expect "the leaf_nodes collection is gone (a superuser gets 404)" 404 "$RCODE" "$RBODY"

echo ""
echo "=== 12b. /api/client-config is console-only, and every console role gets it ==="
# The deployment's browser-facing NATS WebSocket URLs. Not secret -- the
# credential is, and that is row-scoped in nats_users -- but there is no
# pre-login need for it either, since connect() already requires a session and a
# linked nats_user. So it is bound to RequireAuth("users"): no reason to hand an
# unauthenticated scanner the address of the bus.
#
# `dashboard` is the probe on the allow side deliberately. It is the
# zero-authority role AND the appliance login that most needs this value, so an
# over-tight guard here would strand exactly the deployment the setting exists
# for. Device identities are on the deny side: a Thing gets its bus address
# from its own config file, not from the console's.
req GET "/client-config" ""
expect "anonymous cannot read the client config" "401|403|404" "$RCODE" "$RBODY"
req GET "/client-config" "$TLC"
expect "a thing cannot read the console's client config" "401|403|404" "$RCODE" "$RBODY"
req GET "/client-config" "$TG"
expect "dashboard CAN read the client config" 200 "$RCODE" "$RBODY"
CC_URLS=$(jn "$RBODY" 'Array.isArray(o.natsWebsocketUrls)?"array":typeof o.natsWebsocketUrls')
if [ "$CC_URLS" = "array" ]; then
  ok "client config returns natsWebsocketUrls as an array when unset (not null)"
else
  no "client config natsWebsocketUrls should be an array, got: $CC_URLS"
fi

echo ""
echo ""
echo "=== 13. account + CA writes are operator-only; key ops are a route ==="
# Both updateRules used to carry an owner/admin branch commented "can only change
# rotate_keys", built from `:changed = false` on the limit fields. Deny-list: every
# field NOT named stayed writable -- on nats_accounts that included `jwt` and
# `revocations`, on nebula_ca the CA `certificate`. Now operator-only, with the
# three legitimate key operations behind POST /api/org/nats-account/keys.
req PATCH "/collections/nats_accounts/records/$ACCT" "$TA" '{"description":"owner edit"}'
expect "owner cannot update their org's NATS account" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/nats_accounts/records/$ACCT" "$TA" '{"revocations":{"*":1}}'
expect "owner cannot write the account's revocations list" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/nats_accounts/records/$ACCT" "$TO" '{"description":"operator edit"}'
expect "platform operator CAN update it (same field, so the deny was authz)" 200 "$RCODE" "$RBODY"

# nebula_ca stays operator-only for direct writes. It DOES now have a tenant
# operation -- pb-nebula v0.3.0 added the `rotate` trigger the old rule comment
# anticipated -- but it lives behind a route, checked in section 13b below.
req GET "/collections/nebula_ca/records?filter=(organization='$ORG')" "$SU"
CA=$(jn "$RBODY" 'o.items[0].id')
if [ -n "$CA" ]; then
  req PATCH "/collections/nebula_ca/records/$CA" "$TA" '{"name":"owner renamed CA"}'
  expect "owner cannot update their org's Nebula CA" "403|400|404" "$RCODE" "$RBODY"
  req PATCH "/collections/nebula_ca/records/$CA" "$TO" '{"name":"operator renamed CA"}'
  expect "platform operator CAN update the CA (same field)" 200 "$RCODE" "$RBODY"
else
  # Keep the count stable whether or not this deployment auto-provisions a CA.
  ok "nebula_ca not provisioned for this org; update-rule check skipped"
  ok "nebula_ca not provisioned for this org; operator check skipped"
fi

# Reads must survive: the console's account and CA detail views need them.
req GET "/collections/nats_accounts/records" "$TB"
expect "member can still read the org's NATS account" 200 "$RCODE" "$RBODY"

# The route is the replacement, so it has to actually work for owner/admin --
# and the trigger must reach pb-nats, not just persist a flag. `keymat` is every
# non-secret field a re-key should move.
keymat() { jn "$1" 'JSON.stringify([o.public_key,o.signing_public_key,o.signing_keys])'; }
req GET "/collections/nats_accounts/records/$ACCT" "$SU"
KEYS_BEFORE=$(keymat "$RBODY")
req POST "/org/nats-account/keys" "$TA" '{"action":"rotate"}'
expect "owner CAN rotate account keys through the route" 200 "$RCODE" "$RBODY"
sleep 1
req GET "/collections/nats_accounts/records/$ACCT" "$SU"
KEYS_AFTER=$(keymat "$RBODY")
if [ "$KEYS_AFTER" != "$KEYS_BEFORE" ]; then
  ok "rotation actually re-keyed the account (pb-nats acted on the trigger)"
else
  no "account key material unchanged after rotate: $KEYS_BEFORE"
fi

req POST "/org/nats-account/keys" "$TA" '{"action":"add_signing"}'
expect "owner CAN add a signing key through the route" 200 "$RCODE" "$RBODY"
sleep 1
req GET "/collections/nats_accounts/records/$ACCT" "$SU"
if [ "$(keymat "$RBODY")" != "$KEYS_AFTER" ]; then
  ok "add_signing appended a key (a distinct operation from rotate)"
else
  no "account key material unchanged after add_signing: $KEYS_AFTER"
fi

# ...and refuse everyone else, plus anything outside the action allowlist.
req POST "/org/nats-account/keys" "$TB" '{"action":"rotate"}'
expect "member cannot rotate account keys" "401|403|404" "$RCODE" "$RBODY"
req POST "/org/nats-account/keys" "$TG" '{"action":"rotate"}'
expect "dashboard cannot rotate account keys" "401|403|404" "$RCODE" "$RBODY"
req POST "/org/nats-account/keys" "" '{"action":"rotate"}'
expect "anonymous cannot rotate account keys" "401|403|404" "$RCODE" "$RBODY"
req POST "/org/nats-account/keys" "$TA" '{"action":"set_limits","max_payload":99999999}'
expect "an unknown action is rejected, not silently ignored" 400 "$RCODE" "$RBODY"
req POST "/org/nats-account/keys" "$TA" '{"action":"remove_signing"}'
expect "remove_signing without a public_key is rejected" 400 "$RCODE" "$RBODY"

# The route takes no record id, so it can only ever reach the caller's own org.
# eve owns OtherOrg; her rotate must not touch TestOrg's account.
req PATCH "/collections/users/records/$EVE" "$SU" "{\"current_organization\":\"$ORG2\"}"
TE=$(login eve@test.local)
req GET "/collections/nats_accounts/records/$ACCT" "$SU"
OTHER_BEFORE=$(j "$RBODY" signing_public_key)
req POST "/org/nats-account/keys" "$TE" '{"action":"rotate"}'
EVE_CODE="$RCODE"
sleep 1
req GET "/collections/nats_accounts/records/$ACCT" "$SU"
if [ "$(j "$RBODY" signing_public_key)" = "$OTHER_BEFORE" ]; then
  ok "another org's owner cannot re-key this org's account (HTTP $EVE_CODE, account untouched)"
else
  no "cross-tenant rotation reached TestOrg's account"
fi

echo ""
echo "=== 13b. Nebula CA rotation is a route ==="
# nebula_ca.updateRule has said since the authz hardening pass: "There is no
# tenant-triggered CA rotation today because there is no trigger field for one.
# If that changes, add a route rather than a branch here." pb-nebula v0.3.0 added
# the trigger field. This is that route.
#
# A rule branch would have to deny-list certificate, private_key,
# next_certificate, next_private_key, previous_certificate, expires_at, curve,
# validity_years, name and organization -- and silently re-open every field added
# afterwards. On the record holding the trust anchor for the tenant's whole mesh,
# that is the same deny-list shape this repo has already been bitten by twice.
req PATCH "/collections/nebula_ca/records/$CA" "$TA" '{"rotate":"prepare"}'
expect "owner cannot write the rotate trigger directly" "403|400|404" "$RCODE" "$RBODY"

# The three steps, in order, with the property each one exists to have.
#
# prepare publishing trust WITHOUT moving issuance is the reason rotation is
# three steps and not one: config distribution is pull-based, so a single write
# carrying both the new bundle and the new certificate splits the mesh for as
# long as propagation takes -- a host that has fetched presents a new-CA
# certificate to one that has not, and the handshake fails in both directions.
req GET "/collections/nebula_ca/records/$CA" "$SU"
CA_CERT_BEFORE=$(j "$RBODY" certificate)

req POST "/org/nebula-ca/rotate" "$TA" '{"step":"finish"}'
expect "finish on an idle CA is refused (nothing committed to finish)" 400 "$RCODE" "$RBODY"
req POST "/org/nebula-ca/rotate" "$TA" '{"step":"commit"}'
expect "commit with nothing prepared is refused" 400 "$RCODE" "$RBODY"
req POST "/org/nebula-ca/rotate" "$TA" '{"step":"reticulate"}'
expect "an unknown step is rejected, not silently ignored" 400 "$RCODE" "$RBODY"

# Those three matter more than they look. pb-nebula binds its rotation checks to
# the record-API request hooks, and this route calls app.Save() -- so before
# v0.3.2 none of them ran here, while the executor (AfterUpdateSuccess, past the
# point of refusing anything) ran regardless. The interlock that makes `finish`
# safe to expose was reachable only from the caller that needed it least.
req POST "/org/nebula-ca/rotate" "$TA" '{"step":"prepare"}'
expect "owner CAN prepare a rotation through the route" 200 "$RCODE" "$RBODY"
req GET "/collections/nebula_ca/records/$CA" "$SU"
if [ -n "$(j "$RBODY" next_certificate)" ]; then
  ok "prepare minted the incoming CA (trust published)"
else
  no "prepare did not mint an incoming CA"
fi
if [ "$(j "$RBODY" certificate)" = "$CA_CERT_BEFORE" ]; then
  ok "prepare left issuance on the current CA (reversible, no fingerprint moved)"
else
  no "prepare moved issuance -- a host that has not fetched yet cannot verify one that has"
fi

req POST "/org/nebula-ca/rotate" "$TA" '{"step":"prepare"}'
expect "a second prepare is refused while one is pending" 400 "$RCODE" "$RBODY"

req POST "/org/nebula-ca/rotate" "$TA" '{"step":"commit"}'
expect "owner CAN commit the rotation" 200 "$RCODE" "$RBODY"
req GET "/collections/nebula_ca/records/$CA" "$SU"
CA_CERT_AFTER=$(j "$RBODY" certificate)
if [ "$CA_CERT_AFTER" != "$CA_CERT_BEFORE" ] && [ -n "$(j "$RBODY" previous_certificate)" ]; then
  ok "commit swapped the incoming CA in and kept the outgoing one trusted"
else
  no "commit did not swap the CA while retaining the outgoing certificate"
fi

# The commit sweep re-signs every ACTIVE host, so the host minted in section 8
# must now be on the new CA. If it were not, the finish below would be refused
# by assertAllHostsMigrated -- which is exactly the interlock we want.
req POST "/org/nebula-ca/rotate" "$TA" '{"step":"finish"}'
expect "owner CAN finish once every active host has migrated" 200 "$RCODE" "$RBODY"
req GET "/collections/nebula_ca/records/$CA" "$SU"
if [ -z "$(j "$RBODY" previous_certificate)" ]; then
  ok "finish dropped the outgoing CA"
else
  no "finish left the outgoing CA in the bundle"
fi

# ...and refuse everyone else.
req POST "/org/nebula-ca/rotate" "$TB" '{"step":"prepare"}'
expect "member cannot rotate the CA" "401|403|404" "$RCODE" "$RBODY"
req POST "/org/nebula-ca/rotate" "$TG" '{"step":"prepare"}'
expect "dashboard cannot rotate the CA" "401|403|404" "$RCODE" "$RBODY"
req POST "/org/nebula-ca/rotate" "$TV" '{"step":"prepare"}'
expect "viewer cannot rotate the CA" "401|403|404" "$RCODE" "$RBODY"
req POST "/org/nebula-ca/rotate" "" '{"step":"prepare"}'
expect "anonymous cannot rotate the CA" "401|403|404" "$RCODE" "$RBODY"

# Like the NATS key route, this takes no record id: the CA is derived from the
# caller's own active organization, so eve cannot aim it at TestOrg.
req GET "/collections/nebula_ca/records/$CA" "$SU"
CA_CERT_GUARD=$(j "$RBODY" certificate)
req POST "/org/nebula-ca/rotate" "$TE" '{"step":"prepare"}'
EVE_CA_CODE="$RCODE"
req GET "/collections/nebula_ca/records/$CA" "$SU"
if [ "$(j "$RBODY" certificate)" = "$CA_CERT_GUARD" ] && [ -z "$(j "$RBODY" next_certificate)" ]; then
  ok "another org's owner cannot rotate this org's CA (HTTP $EVE_CA_CODE, CA untouched)"
else
  no "cross-tenant rotation reached TestOrg's CA"
fi

echo ""
echo "=== 14. regression: ordinary tenant reads still work ==="
req GET "/collections/organizations/records" "$TB"
expect "member can list their orgs" 200 "$RCODE" "$RBODY"
req GET "/collections/memberships/records" "$TB"
expect "member can list own memberships (org switcher)" 200 "$RCODE" "$RBODY"
req GET "/collections/users/records" "$TA"
expect "owner can list org users" 200 "$RCODE" "$RBODY"
req GET "/collections/things/records" "$TB"
expect "member can list things" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 15. deactivating a device actually takes it off the network ==="
# Runs last on purpose: it revokes DEV_NATS, which re-signs the org account JWT,
# and section 13 compares that account's key material.
#
# `active` is only worth having if it does more than turn a badge red. The
# cautionary example is in-tree: nats_users.active is read into pb-nats's model
# and consulted by nothing in JWT generation, so clearing it leaves the device
# publishing. These checks assert the three effects hooks/active_flag.go must
# have, because the authRule alone gives none of them -- PocketBase evaluates
# authRule at the auth endpoint only, so an already-issued token (7 day lifetime)
# would otherwise outlive the deactivation by a week.
req POST /collections/things/auth-with-password "" \
  '{"identity":"thing1@test.local","password":"Password123!"}'
expect "an active thing CAN authenticate" 200 "$RCODE" "$RBODY"
TT=$(j "$RBODY" token)
[ -z "$TT" ] && die "thing login failed: $RBODY"

# Link a Nebula host as well, so deactivation has both identities to reach. A
# device that holds only a certificate is the case the cascade used to skip:
# the hook returned early when nats_user was empty.
#
# The host is forced ACTIVE first, and that is asserted here rather than
# assumed. Section 8 now pins that pb-nebula mints hosts active, but this
# fixture deliberately does not lean on that: the deactivation assertion below
# is only meaningful if the host was active on the line immediately before it,
# and it once passed against a build with no Nebula cascade at all -- because
# host_payload omits the flag and PocketBase bools have no schema default, so
# the host was already inactive and there was nothing for the cascade to change.
# A check that cannot fail is worse than no check.
req PATCH "/collections/things/records/$THING" "$SU" "{\"nebula_host\":\"$HOST\"}"
THING_HOST=$(j "$RBODY" nebula_host)
req PATCH "/collections/nebula_hosts/records/$HOST" "$SU" '{"active":true}'
if [ "$THING_HOST" = "$HOST" ] && [ "$(j "$RBODY" active)" = "true" ]; then
  ok "fixture: the thing holds an ACTIVE Nebula host as well as a NATS identity"
else
  no "fixture setup failed -- thing/nebula_host link or the host active flag is wrong"
fi

# Who may flip it. Same roles as delete: taking a device out of service revokes
# its credential, so it is a management action, not inventory editing.
req PATCH "/collections/things/records/$THING" "$TG" '{"active":false}'
expect "dashboard cannot deactivate a thing" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$THING" "$TB" '{"active":false}'
expect "member cannot deactivate a thing" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$THING" "$TA" '{"active":false}'
expect "owner CAN deactivate a thing (same field, so the deny was authz)" 200 "$RCODE" "$RBODY"
sleep 1

# Effect 1: no new logins. This is the authRule.
req POST /collections/things/auth-with-password "" \
  '{"identity":"thing1@test.local","password":"Password123!"}'
expect "a deactivated thing cannot authenticate" "400|401|403" "$RCODE" "$RBODY"

# Effect 2: the token it already held is dead. This is RefreshTokenKey(), and it
# is the whole reason the hook exists -- without it the device keeps its API
# access until the token expires on its own.
req GET "/collections/things/records/$THING" "$TT"
expect "the thing's pre-existing auth token is rejected after deactivation" "401|403|404" "$RCODE" "$RBODY"

# Effect 3: the NATS credential is revoked. pb-nats sets active=false as part of
# handling the revoke trigger, so this also proves the trigger reached it.
req GET "/collections/nats_users/records/$DEV_NATS" "$SU"
if [ "$(j "$RBODY" active)" = "false" ]; then
  ok "deactivation revoked the thing's linked NATS identity"
else
  no "linked nats_user still active -- the NATS cascade did not fire"
fi

# Effect 4: the overlay-network certificate is revoked too. Nebula has no CRL,
# so `active = false` on the host is what pb-nebula writes into every OTHER
# host's pki.blocklist. Without this the console door and the NATS door closed
# and the mesh door stayed open until the certificate expired on its own.
#
# This asserts the platform half -- the flag reaching nebula_hosts. Whether a
# blocklist then appears in peer configs is pb-nebula behaviour and is tested
# there, against Nebula's own CA pool.
req GET "/collections/nebula_hosts/records/$HOST" "$SU"
if [ "$(j "$RBODY" active)" = "false" ]; then
  ok "deactivation revoked the thing's linked Nebula host"
else
  no "linked nebula_host still active -- a decommissioned device keeps mesh access"
fi

# Reactivation must issue a FRESH credential: the revocation cutoff in the
# account JWT is permanent, so re-enabling without re-minting would leave a
# device that looks enabled and cannot connect. Baseline is read on the line
# immediately before the call that should change it.
req GET "/collections/nats_users/records/$DEV_NATS" "$SU"
REACT_BEFORE=$(j "$RBODY" creds_file)
req PATCH "/collections/things/records/$THING" "$TA" '{"active":true}'
expect "owner CAN reactivate a thing" 200 "$RCODE" "$RBODY"
sleep 1
req POST /collections/things/auth-with-password "" \
  '{"identity":"thing1@test.local","password":"Password123!"}'
expect "a reactivated thing can authenticate again" 200 "$RCODE" "$RBODY"
req GET "/collections/nats_users/records/$DEV_NATS" "$SU"
if [ "$(j "$RBODY" active)" = "true" ] && [ -n "$(j "$RBODY" creds_file)" ] \
   && [ "$(j "$RBODY" creds_file)" != "$REACT_BEFORE" ]; then
  ok "reactivation re-minted the NATS credential (old .creds stays revoked)"
else
  no "nats_user not re-issued on reactivation -- device would look enabled and fail to connect"
fi
req GET "/collections/nebula_hosts/records/$HOST" "$SU"
if [ "$(j "$RBODY" active)" = "true" ]; then
  ok "reactivation put the Nebula host back on the mesh"
else
  no "nebula_host still inactive after reactivation -- it stays blocklisted by its peers"
fi

# things.manageRule. Without it, `password` on update requires `oldPassword`
# (forms/record_upsert.go), which nobody holds for a device -- so a Thing's
# PocketBase credential was mint-once with no recovery short of deleting the
# record. The member deny below is the pair that proves this is a role boundary
# and not just PocketBase refusing every password write.
req PATCH "/collections/things/records/$THING" "$TB" \
  '{"password":"NewPassword456!","passwordConfirm":"NewPassword456!"}'
expect "member cannot reset a thing's password" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$THING" "$TA" \
  '{"password":"NewPassword456!","passwordConfirm":"NewPassword456!"}'
expect "owner CAN reset a thing's password (same payload, so the deny was authz)" 200 "$RCODE" "$RBODY"
req POST /collections/things/auth-with-password "" \
  '{"identity":"thing1@test.local","password":"NewPassword456!"}'
expect "the reset password actually works" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 16. POST /api/org/things: two authority levels in one endpoint ==="
# The console used to create the nats_users record, the nebula_hosts record, and
# the Thing in three separate client calls. A failure on the last one orphaned a
# signed NATS credential, and the browser never sent `active`, so every Thing it
# made was locked out by things.authRule. The route does all of it in one
# transaction -- and because it writes with app.Save(), it bypasses the API rules
# entirely, so the role checks it makes are the ONLY thing standing here.
req POST "/org/things" "" '{"name":"Anon Thing","code":"anon-1"}'
expect "anonymous cannot create a thing through the route" 401 "$RCODE" "$RBODY"

req POST "/org/things" "$TG" '{"name":"Dash Route Thing","code":"dash-route-1"}'
expect "dashboard cannot create a thing through the route" "403|400" "$RCODE" "$RBODY"

req POST "/org/things" "$TB" '{"name":"Member Route Thing","code":"member-route-1"}'
expect "member CAN create a thing through the route (no identity)" 200 "$RCODE" "$RBODY"
# Only owner/admin is handed the generated password; see section 11 for why.
if [ -z "$(j "$RBODY" password)" ] && [ -n "$(j "$RBODY" id)" ]; then
  ok "...but is not handed the thing's password"
else
  no "the route returned a thing password to a member, or no thing at all: $RBODY"
fi
req POST "/org/things" "$TA" '{"name":"Owner Route Thing","code":"owner-route-1"}'
expect "owner CAN create a thing through the route and get its password" 200 "$RCODE" "$RBODY"
RT_EMAIL=$(j "$RBODY" email)
RT_PASS=$(j "$RBODY" password)

# The bug this route fixes: a bool column has no schema default, so the Thing the
# old client created read active = false and could not authenticate at all.
req POST /collections/things/auth-with-password "" \
  "{\"identity\":\"$RT_EMAIL\",\"password\":\"$RT_PASS\"}"
expect "a thing created through the route can authenticate (active was set)" 200 "$RCODE" "$RBODY"

# The identity half is owner/admin only -- the same boundary things.createRule
# draws by freezing nats_user/nebula_host for the member branch.
req POST "/org/things" "$TB" \
  "{\"name\":\"Member Auto\",\"code\":\"member-auto-1\",\"nats\":{\"mode\":\"auto\",\"role_id\":\"$NROLE\"}}"
expect "member cannot auto-provision an identity through the route" 403 "$RCODE" "$RBODY"
req POST "/org/things" "$TB" \
  "{\"name\":\"Member Link\",\"code\":\"member-link-1\",\"nats\":{\"mode\":\"link\",\"user_id\":\"$DEV_NATS\"}}"
expect "member cannot link an identity through the route" 403 "$RCODE" "$RBODY"

req POST "/org/things" "$TA" \
  "{\"name\":\"Owner Auto\",\"code\":\"owner-auto-1\",\"nats\":{\"mode\":\"auto\",\"role_id\":\"$NROLE\"}}"
expect "owner CAN auto-provision an identity through the route (same payload)" 200 "$RCODE" "$RBODY"
AUTO_THING=$(j "$RBODY" id)
req GET "/collections/things/records/$AUTO_THING" "$SU"
if [ -n "$(j "$RBODY" nats_user)" ]; then
  ok "auto-provisioning minted the identity and linked it to the thing"
else
  no "auto-provisioning returned 200 but left the thing unlinked"
fi

# Cross-tenant: the route resolves the org from the caller's own record, but the
# LINK target comes from the body, so it has to be verified separately.
req GET "/collections/nats_accounts/records?filter=(organization='$ORG2')" "$SU"
OTHER_ACCT=$(jn "$RBODY" 'o.items[0].id')
req GET "/collections/nats_roles/records?filter=(organization='$ORG2')" "$SU"
OTHER_ROLE=$(jn "$RBODY" 'o.items[0].id')
if [ -z "$OTHER_ROLE" ]; then
  req POST /collections/nats_roles/records "$SU" \
    "{\"name\":\"other-test-role\",\"organization\":\"$ORG2\",\"publish_permissions\":[\"test.>\"],\"subscribe_permissions\":[\"test.>\"]}"
  OTHER_ROLE=$(j "$RBODY" id)
fi
req POST /collections/nats_users/records "$SU" \
  "{\"email\":\"other-org-id@nats.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"nats_username\":\"other-org-id\",\"account_id\":\"$OTHER_ACCT\",\"role_id\":\"$OTHER_ROLE\",\"organization\":\"$ORG2\",\"active\":true}"
OTHER_NATS=$(j "$RBODY" id)
[ -z "$OTHER_NATS" ] && die "could not create an OtherOrg NATS identity: $RBODY"
req POST "/org/things" "$TA" \
  "{\"name\":\"Cross Tenant\",\"code\":\"cross-1\",\"nats\":{\"mode\":\"link\",\"user_id\":\"$OTHER_NATS\"}}"
expect "owner cannot link another org's NATS identity" 400 "$RCODE" "$RBODY"

# The same question asked of the CRUD endpoints rather than the provisioning
# route. nats_users.createRule pins the new record's own `organization` and says
# nothing about `account_id`, and pb-nats signs the user JWT with whatever that
# field names (internal/sync/manager.go, generateUserJWT) -- so without
# hooks/relation_tenancy.go an owner could mint a working credential inside
# another tenant's account. Only the account is wrong in these bodies; the role
# is the caller's own, so a rejection cannot be blamed on it.
req POST /collections/nats_users/records "$TA" \
  "{\"email\":\"borrower@nats.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"nats_username\":\"borrower\",\"account_id\":\"$OTHER_ACCT\",\"role_id\":\"$NROLE\",\"organization\":\"$ORG\",\"active\":true}"
expect "owner cannot mint a NATS user against another org's account" 400 "$RCODE" "$RBODY"

# The paired "can" on the same collection, without which the refusal above could
# be a blanket denial passing for the wrong reason.
req POST /collections/nats_users/records "$TA" \
  "{\"email\":\"resident@nats.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"nats_username\":\"resident\",\"account_id\":\"$ACCT\",\"role_id\":\"$NROLE\",\"organization\":\"$ORG\",\"active\":true}"
expect "owner can mint a NATS user against its own org's account" 200 "$RCODE" "$RBODY"
RESIDENT=$(j "$RBODY" id)

# Re-pointing is the same hole through a different door: updateRule freezes
# `organization` but leaves account_id free.
req PATCH "/collections/nats_users/records/$RESIDENT" "$TA" "{\"account_id\":\"$OTHER_ACCT\"}"
expect "owner cannot repoint a NATS user at another org's account" "400|404" "$RCODE" "$RBODY"

# Unlike the immutable-code guard, this one is a model hook, so it binds the
# superuser path too. A relation spanning two tenants is corrupt data whoever
# writes it, and there is no dashboard workflow that needs the exemption.
req POST /collections/nats_users/records "$SU" \
  "{\"email\":\"su-borrower@nats.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"nats_username\":\"su-borrower\",\"account_id\":\"$OTHER_ACCT\",\"role_id\":\"$NROLE\",\"organization\":\"$ORG\",\"active\":true}"
expect "not even a superuser can cross tenants with a relation" 400 "$RCODE" "$RBODY"

# Atomicity. An invalid `type` relation fails the Thing save AFTER the nats_users
# record was created inside the transaction. PocketBase defers the
# *AfterCreateSuccess hooks to commit (core/db.go), so a rollback means pb-nats
# never signed or published either -- but the record itself must also be gone.
req POST "/org/things" "$TA" \
  "{\"name\":\"Rollback Thing\",\"code\":\"rollback-1\",\"type\":\"nonexistenttype00\",\"nats\":{\"mode\":\"auto\",\"role_id\":\"$NROLE\"}}"
expect "a thing create that fails late is rejected" "400|404" "$RCODE" "$RBODY"
req GET "/collections/nats_users/records?filter=(nats_username='rollback-1')" "$SU"
if [ "$(jn "$RBODY" 'o.items.length')" = "0" ]; then
  ok "the rolled-back create left no orphaned NATS identity"
else
  no "rollback leaked a nats_users record -- the transaction is not covering provisioning"
fi


echo ""
echo "=== 17. removing a membership ends the reader's access ==="
# Runs last on purpose: it deletes bob's membership, which every earlier section
# depends on.
#
# Every read rule on the inventory collections is
# `organization = @request.auth.current_organization` with no membership check --
# deliberately, since reads are org-scoped rather than role-scoped. That makes
# users.current_organization the whole read boundary for a console user, and
# nothing was clearing it when the membership behind it went away. The rule then
# still matches, so a removed member keeps reading the tenant's inventory for as
# long as their token lasts, and re-login does not fix it: authRule on `users` is
# empty, so they can log back in and land in the org they were removed from.
#
# The fix is hooks/membership_lifecycle.go. The doctrine this platform wrote down
# for devices -- a flag is not a control unless something acts on it -- applies to
# humans too, and current_organization is that flag.

# Baseline on the line above the action, not borrowed from section 14: a check
# that an operation had an effect is worthless if anything in between could have
# caused it.
req GET "/collections/things/records" "$TB"
BEFORE=$(jn "$RBODY" 'o.items.length')
if [ "$RCODE" = "200" ] && [ "${BEFORE:-0}" -gt 0 ]; then
  ok "member reads $BEFORE thing(s) immediately before losing their membership"
else
  no "member could not read the inventory before the membership delete (HTTP $RCODE, ${BEFORE:-0} items) -- the rest of this section proves nothing"
fi

req DELETE "/collections/memberships/records/$MBOB" "$TA"
expect "owner CAN remove a member" "200|204" "$RCODE" "$RBODY"

# The token is deliberately NOT invalidated. PocketBase loads the auth record
# from the database on every request, so @request.auth.current_organization is
# read live and clearing it takes effect immediately -- unlike a device's
# authRule, which is only evaluated at the auth endpoint and therefore needs
# RefreshTokenKey(). Bob may also still be a legitimate member of other orgs;
# logging him out of those would be a second bug.
req GET "/collections/things/records" "$TB"
AFTER=$(jn "$RBODY" 'o.items.length')
if [ "${AFTER:-1}" = "0" ]; then
  ok "the removed member's inventory read returns nothing (was $BEFORE)"
else
  no "the removed member still reads $AFTER thing(s) -- current_organization was not cleared"
fi

req GET "/collections/things/records" "$TA"
if [ "$RCODE" = "200" ] && [ "$(jn "$RBODY" 'o.items.length')" != "0" ]; then
  ok "the owner still reads the inventory (so the deny above was scoping, not breakage)"
else
  no "the owner lost inventory reads too -- clearing context broke more than it fixed"
fi

req GET "/collections/users/records/$BOB" "$SU"
if [ -z "$(j "$RBODY" current_organization)" ]; then
  ok "current_organization was cleared on the removed member"
else
  no "current_organization still points at $(j "$RBODY" current_organization)"
fi

echo ""
echo "=== 18. code is a per-organization handle, and the database says so ==="
# `code` was documented as unique and used as one -- as a NATS KV key at the
# edge, as a digital-twin key prefix, as the argument to `stone thing get` --
# while nothing enforced it. Two Things sharing a code in one organization did
# not fail: a consumer falls back to keying by record id, so the KV key silently
# changes shape and every consumer looking up `thing.S01` finds nothing.
#
# UNIQUE (organization, code) is the enforcement. Scoped per organization, not
# global, because two tenants both calling a site "HQ" is the tenancy model
# working -- so the cross-tenant case below is as much the point as the
# duplicate one.
req POST /collections/locations/records "$SU" \
  "{\"name\":\"Unique Code A\",\"code\":\"UNIQ1\",\"organization\":\"$ORG\"}"
expect "a first location may take a code" 200 "$RCODE" "$RBODY"
req POST /collections/locations/records "$SU" \
  "{\"name\":\"Unique Code B\",\"code\":\"UNIQ1\",\"organization\":\"$ORG\"}"
expect "a second location in the SAME org cannot reuse it" 400 "$RCODE" "$RBODY"
req POST /collections/locations/records "$SU" \
  "{\"name\":\"Unique Code Other Org\",\"code\":\"UNIQ1\",\"organization\":\"$ORG2\"}"
expect "another ORGANIZATION may reuse it (the scoping is the point)" 200 "$RCODE" "$RBODY"

# A location saved without a code gets a generated one (ADR 0003), so two
# code-less saves must both land with DIFFERENT codes. The index stays partial
# (code != '') for rows that predate the generator.
req POST /collections/locations/records "$SU" \
  "{\"name\":\"No Code One\",\"organization\":\"$ORG\"}"
expect "a location may be saved without a code" 200 "$RCODE" "$RBODY"
NOCODE1=$(j "$RBODY" code)
req POST /collections/locations/records "$SU" \
  "{\"name\":\"No Code Two\",\"organization\":\"$ORG\"}"
expect "and so may a second one (each gets its own generated code)" 200 "$RCODE" "$RBODY"
NOCODE2=$(j "$RBODY" code)
if [ -n "$NOCODE1" ] && [ "$NOCODE1" != "$NOCODE2" ]; then
  ok "the two code-less saves were given distinct generated codes ($NOCODE1, $NOCODE2)"
else
  no "code-less saves were not given distinct generated codes: '$NOCODE1' / '$NOCODE2'"
fi

# A thing's code is frozen after creation, the same way its organization is.
# For a gateway it is also the JetStream domain its edge has already written
# under (GET /api/me/leaf-config computes the domain FROM the code), and it may
# be printed on a label screwed to the device -- so changing it centrally
# orphans everything at the site without any error to show for it. Paired with
# a permitted edit on the same record, so a blanket deny cannot pass.
req PATCH "/collections/things/records/$THING" "$TA" '{"code":"RENAMED"}'
expect "owner cannot change a thing's code" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$THING" "$TA" '{"name":"Thing One Renamed"}'
expect "owner CAN rename it (same record, so the deny was the frozen field)" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 19. the observability endpoints are unauthenticated by design ==="
# /api/ready and /metrics are reachable without a session on purpose: the
# callers are container orchestrators, load balancers and uptime checkers, none
# of which hold one. That is an authorization decision rather than an oversight,
# so it is pinned here -- if either endpoint ever starts requiring auth, every
# probe in the field breaks silently and this is the check that says so.
#
# The whole readiness body is public, including each check's detail and
# suggested fix. An operator who wants it closed puts it behind their proxy,
# the same lever that closes /metrics (or sets metrics.token).

req GET /ready ""
expect "anyone CAN probe readiness without a session" "200|503" "$RCODE" "$RBODY"
if [ -n "$(jn "$RBODY" 'o.checks && o.checks.length ? o.checks[0].name : ""')" ]; then
  ok "the readiness body names each check, so a probe can say what is wrong"
else
  no "the readiness body carried no check names"
fi

# Open by default and documented as such: the series carry no customer
# identifiers, and an endpoint needing a credential is one that does not get
# scraped. metrics.token closes it; this asserts the default, not a rule.
RAWCODE=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/metrics")
expect "metrics are scrapeable without a session (metrics.token is unset here)" 200 "$RAWCODE" ""

echo ""
echo "=== 20. a blank organization is not a tenancy match ==="
# Every inventory read rule scoped on `organization = @request.auth.
# current_organization`. Both sides are TEXT defaulting to an empty string, and
# in PocketBase an empty string equals an empty string -- so an orphaned record
# was readable by anyone whose own context was blank. Neither state was exotic:
# deleting an organization blanks `organization` on 15 non-cascade relations,
# and hooks/membership_lifecycle.go blanks `current_organization` on the way out
# of an org.
#
# ORPHAN is a dedicated record that stays blank for the whole section. An
# earlier draft blanked and then restored the shared THING fixture and put it
# back before the reads below, so they found nothing orphaned and passed
# against the unfixed rules too. A check that cannot fail is worse than no
# check, so the orphan is separate and permanent.
req POST /collections/things/records "$SU" \
  "{\"email\":\"orphan@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Orphan Thing\",\"code\":\"ORPH\",\"organization\":\"$ORG\"}"
ORPHAN=$(j "$RBODY" id)
[ -z "$ORPHAN" ] && die "orphan thing create failed: $RBODY"
req PATCH "/collections/things/records/$ORPHAN" "$SU" '{"organization":""}'
if [ -z "$(j "$RBODY" organization)" ]; then
  ok "fixture: a thing now has a blank organization (what an org delete leaves behind)"
else
  no "fixture setup failed -- could not blank the orphan organization"
fi

# A user who is authenticated but sits in no organization: a fresh invitee
# before acceptance, or anyone just removed from a tenant.
DRIFT=$(mkuser drifter@test.local)
[ -z "$DRIFT" ] && die "drifter create failed: $RBODY"
TD=$(login drifter@test.local)
[ -z "$TD" ] && die "drifter login failed: $RBODY"

req GET "/collections/things/records" "$TD"
DRIFT_THINGS=$(jn "$RBODY" 'o.items ? o.items.length : "err"')
if [ "$DRIFT_THINGS" = "0" ] || [[ "$RCODE" =~ ^(403|404)$ ]]; then
  ok "blank-context user sees no things (got ${DRIFT_THINGS:-$RCODE})"
else
  no "blank-context user read $DRIFT_THINGS thing(s) -- the sentinel still matches"
fi
req GET "/collections/nats_accounts/records" "$TD"
DRIFT_ACCTS=$(jn "$RBODY" 'o.items ? o.items.length : "err"')
if [ "$DRIFT_ACCTS" = "0" ] || [[ "$RCODE" =~ ^(403|404)$ ]]; then
  ok "blank-context user sees no nats_accounts (got ${DRIFT_ACCTS:-$RCODE})"
else
  no "blank-context user read $DRIFT_ACCTS nats_account(s) -- account JWTs are exposed"
fi

# Pair the denials with an allow on the same collection, or a blanket refusal
# would pass both of the above.
req GET "/collections/things/records" "$TA"
OWNER_THINGS=$(jn "$RBODY" 'o.items ? o.items.length : "err"')
if [ "$OWNER_THINGS" != "0" ] && [ "$OWNER_THINGS" != "err" ]; then
  ok "owner with a real context still reads her own inventory ($OWNER_THINGS row(s))"
else
  no "owner reads nothing -- the guard is too tight (got ${OWNER_THINGS:-$RCODE})"
fi
# ...and the orphan is not in what she reads, because it belongs to nobody now.
if grep -q "\"$ORPHAN\"" <<<"$RBODY"; then
  no "the owner can see the orphaned record -- a blank organization matched a real one"
else
  ok "the orphan is invisible to the owner too (it belongs to no organization)"
fi

echo ""
echo "=== 20b. cross-tenant reads (the class the suite never covered) ==="
# Eve's token appeared exactly once in this file before, for a write. Every
# read denial across a tenant boundary was untested -- which is the class both
# halves of the sentinel bug fell into.
req POST /collections/things/records "$SU" \
  "{\"email\":\"thing2@other.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Other Thing\",\"code\":\"TH2\",\"organization\":\"$ORG2\"}"
THING2=$(j "$RBODY" id)
[ -z "$THING2" ] && die "second-org thing create failed: $RBODY"

req GET "/collections/things/records?perPage=200" "$TE"
if grep -q "\"$THING\"" <<<"$RBODY"; then
  no "another tenant's owner can read this org's thing"
else
  ok "another tenant's owner cannot see this org's thing"
fi
if grep -q "\"$THING2\"" <<<"$RBODY"; then
  ok "...and CAN see her own org's thing (so the deny is scoping, not a refusal)"
else
  no "eve cannot read her own org's thing -- the read rule is broken, not strict"
fi
req GET "/collections/things/records/$THING" "$TE"
expect "another tenant's owner cannot view this org's thing by id" "403|404" "$RCODE" "$RBODY"

echo ""
echo "=== 20c. current_organization is not settable at registration ==="
# users.updateRule froze this field to orgs you hold a membership in; the create
# rule guarded only is_operator and the invite email match. An invited
# registrant could therefore name any organization's id and then read its
# inventory, because the read rules scope on exactly this field.
req POST /collections/invites/records "$TA" \
  "{\"email\":\"injector@test.local\",\"organization\":\"$ORG\",\"role\":\"member\"}"
expect "owner can invite the registrant used below" 200 "$RCODE" "$RBODY"
req POST /collections/users/records "" \
  "{\"email\":\"injector@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"name\":\"Injector\",\"emailVisibility\":true,\"current_organization\":\"$ORG2\"}"
expect "invited signup cannot name an organization it has no membership in" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/users/records "" \
  '{"email":"injector@test.local","password":"Password123!","passwordConfirm":"Password123!","name":"Injector","emailVisibility":true}'
expect "the same signup WITHOUT current_organization still works" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 20d. an admin token, and deleting an organization ==="
# Every owner/admin rule in this suite was proven for `owner` only -- an
# allowlist that had lost its "admin" term would have passed all of them.
# A dedicated fixture. Section 17 deletes bob's membership and clears his
# organization context, so reusing him here would fail for a reason that has
# nothing to do with the rule under test -- which is the same trap as capturing
# a baseline too early.
ADM=$(mkuser admin2@test.local)
[ -z "$ADM" ] && die "admin user create failed: $RBODY"
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$ADM\",\"organization\":\"$ORG\",\"role\":\"admin\"}"
[ -z "$(j "$RBODY" id)" ] && die "admin membership create failed: $RBODY"
req PATCH "/collections/users/records/$ADM" "$SU" "{\"current_organization\":\"$ORG\"}"
TADM=$(login admin2@test.local)
[ -z "$TADM" ] && die "admin login failed: $RBODY"
req POST /collections/thing_types/records "$TADM" \
  "{\"name\":\"AdminType\",\"code\":\"AT1\",\"organization\":\"$ORG\"}"
expect "admin (not just owner) CAN create thing_types" 200 "$RCODE" "$RBODY"
req POST /collections/nats_roles/records "$TADM" \
  "{\"name\":\"admin-role\",\"organization\":\"$ORG\",\"publish_permissions\":[\"a.>\"],\"subscribe_permissions\":[\"a.>\"]}"
expect "admin CAN create a nats_role" 200 "$RCODE" "$RBODY"

# Deleting an organization blanks 16 non-cascade relations rather than removing
# the rows, which is what manufactured the orphan above. It is an operator
# action, matching updateRule; a disposable org keeps the fixtures intact.
req POST /collections/organizations/records "$SU" \
  "{\"name\":\"DisposableOrg\",\"owner\":\"$ALICE\",\"active\":true}"
ORG3=$(j "$RBODY" id)
[ -z "$ORG3" ] && die "disposable org create failed: $RBODY"
sleep 2   # let its account/CA provisioning settle before deleting it
req DELETE "/collections/organizations/records/$ORG3" "$TA"
expect "an org owner cannot delete the organization record" "403|400|404" "$RCODE" "$RBODY"
# And an operator only once it is suspended and empty (hooks/org_active_flag.go).
# A delete blanks rather than cascades, so on a live tenant it left the NATS
# account published with a blank organization and its Things still signing in.
req DELETE "/collections/organizations/records/$ORG3" "$SU"
expect "an operator cannot delete an organization that is still active" "400|403" "$RCODE" "$RBODY"
req PATCH "/collections/organizations/records/$ORG3" "$SU" '{"active":false}'
req POST /collections/locations/records "$SU" \
  "{\"name\":\"Doomed Site\",\"code\":\"DS1\",\"organization\":\"$ORG3\"}"
DLOC=$(j "$RBODY" id)
req DELETE "/collections/organizations/records/$ORG3" "$SU"
expect "...nor a suspended one that still holds a location" "400|403" "$RCODE" "$RBODY"
req DELETE "/collections/locations/records/$DLOC" "$SU"
req DELETE "/collections/organizations/records/$ORG3" "$SU"
expect "an operator CAN delete it once suspended and empty (so the deny is the state, not a broken rule)" "200|204" "$RCODE" "$RBODY"
req PATCH "/collections/users/records/$ALICE" "$SU" "{\"current_organization\":\"$ORG\"}"

echo ""
echo "=== 21. the tenant activity feed ==="
# The feed mirrors other collections, so it inherits none of their scoping --
# that is the lesson audit_logs taught. Two properties matter: it is org-scoped
# like the inventory it describes, and NOBODY can write it through the API,
# because a forgeable log is not a log.
#
# This section is also the only coverage of the REQUEST-hook producer. The Go
# harness does record CRUD rather than serving HTTP, so the hooks that capture
# the actor only ever fire here, against a real server.
#
# Its own member, deliberately. Section 19 deletes bob\'s membership to exercise
# hooks/membership_lifecycle.go, which blanks his current_organization -- so a
# shared fixture is not a fixture by the time we get here. Same lesson the suite
# already learned about captured baselines.
MOLLY=$(mkuser molly@test.local)
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$MOLLY\",\"organization\":\"$ORG\",\"role\":\"member\"}"
[ -z "$(j "$RBODY" id)" ] && die "activity member membership failed: $RBODY"
req PATCH "/collections/users/records/$MOLLY" "$SU" "{\"current_organization\":\"$ORG\",\"name\":\"Molly Member\"}"
TM=$(login molly@test.local)

req POST /collections/locations/records "$TM" \
  "{\"name\":\"Activity Test Site\",\"organization\":\"$ORG\"}"
expect "member CAN create a location (the write the feed describes)" 200 "$RCODE" "$RBODY"
ACT_LOC=$(j "$RBODY" id)

# The feed entry is written AFTER e.Next(), which includes writing the HTTP
# response -- so the client can get its 200 before the row lands. That is
# inherent to best-effort post-commit logging and is not worth a transaction to
# remove; it does mean a read racing the write needs a beat.
sleep 1

req GET "/collections/activity/records?filter=(resource_id='$ACT_LOC')" "$TM"
expect "member can read the activity feed" 200 "$RCODE" "$RBODY"
if [ "$(jn "$RBODY" 'o.items.length')" = "1" ]; then
  ok "the create produced exactly one feed entry"
else
  no "expected one feed entry for the create, got $(jn "$RBODY" 'o.items.length')"
fi
if [ "$(jn "$RBODY" 'o.items[0].actor')" = "$MOLLY" ]; then
  ok "the entry is attributed to the acting member (request hooks carry the actor)"
else
  no "feed entry actor was $(jn "$RBODY" 'o.items[0].actor'), expected molly ($MOLLY)"
fi
if [ "$(jn "$RBODY" 'o.items[0].actor_label')" = "Molly Member" ]; then
  ok "the entry snapshots the actor name"
else
  no "actor_label was $(jn "$RBODY" 'o.items[0].actor_label')"
fi
if [ "$(jn "$RBODY" 'o.items[0].resource_label')" = "Activity Test Site" ]; then
  ok "the entry snapshots the record label"
else
  no "resource_label was $(jn "$RBODY" 'o.items[0].resource_label')"
fi

# Every role in the org reads it -- org-scoped, no role branch, same as the
# inventory it describes. dashboard included, deliberately: it can already read
# every record the feed names.
req GET "/collections/activity/records" "$TV"
expect "viewer can read the activity feed" 200 "$RCODE" "$RBODY"
req GET "/collections/activity/records" "$TG"
expect "dashboard can read the activity feed (org-scoped, not role-scoped)" 200 "$RCODE" "$RBODY"

# The boundary. Eve has her own organization and legitimately has her own feed,
# so the assertion is that none of what she sees belongs to THIS organization --
# not that she sees nothing, which would pass just as well if the feed were
# empty for everyone.
req GET "/collections/activity/records?perPage=200" "$TE"
expect "another tenant CAN read her own feed (so the deny below is scoping)" 200 "$RCODE" "$RBODY"
if [ "$(jn "$RBODY" "o.items.filter(function(i){return i.organization==='$ORG'}).length")" = "0" ]; then
  ok "another tenant sees none of this organization activity"
else
  no "cross-tenant leak: eve saw entries belonging to $ORG"
fi

# Append-only by construction: all three write rules are nil, so not even an
# owner can forge or rewrite history. Paired with the reads above, which prove
# the deny is a write restriction rather than the collection being unreachable.
req POST /collections/activity/records "$TA" \
  "{\"organization\":\"$ORG\",\"action\":\"created\",\"resource\":\"thing\",\"actor_label\":\"forged\"}"
expect "owner cannot forge a feed entry" "403|400|404" "$RCODE" "$RBODY"
req GET "/collections/activity/records?filter=(resource_id='$ACT_LOC')" "$TA"
ACT_FIRST=$(jn "$RBODY" 'o.items[0].id')
req PATCH "/collections/activity/records/$ACT_FIRST" "$TA" "{\"actor_label\":\"rewritten\"}"
expect "owner cannot rewrite a feed entry" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/activity/records/$ACT_FIRST" "$TA"
expect "owner cannot delete a feed entry" "403|400|404" "$RCODE" "$RBODY"

# Deleting the described record leaves the entry readable -- the labels are
# snapshots, which is why `actor` and `resource_id` are plain text rather than
# relations that would blank.
req DELETE "/collections/locations/records/$ACT_LOC" "$TA"
expect "owner CAN delete the location" "200|204" "$RCODE" "$RBODY"
req GET "/collections/activity/records?filter=(resource_id='$ACT_LOC')" "$TM"
if [ "$(jn "$RBODY" 'o.items[0].resource_label')" = "Activity Test Site" ]; then
  ok "the feed still names the deleted record (labels are snapshots)"
else
  no "resource_label after delete was $(jn "$RBODY" 'o.items[0].resource_label')"
fi

echo ""
echo "=== 22. uploaded files are protected, not just unguessable ==="
# Every file field on the platform is `protected` (schema.json).
# Without that flag PocketBase
# serves /api/files/... to ANYONE -- no auth, no expiry, no revocation -- and
# the only thing between a stranger and a customer's floor plan is the random
# suffix on the stored filename. That is a bearer credential leaking through
# every Referer header, screenshot and proxy log for the life of the record.
#
# This is checked here rather than in Go because the flag only means anything
# at the HTTP layer: a unit test can assert `protected: true` all day while
# apis/file.go serves the bytes regardless. Only a real request proves it.
#
# A location, because floorplan is the file that actually matters.
req POST /collections/locations/records "$TA" \
  "{\"name\":\"Protected File Site\",\"code\":\"PFS1\",\"organization\":\"$ORG\"}"
PF_LOC=$(j "$RBODY" id)
[ -z "$PF_LOC" ] && die "protected-file location create failed: $RBODY"

# A 1x1 PNG, uploaded multipart -- `req` only speaks JSON.
PF_PNG="$WORK/floorplan.png"
printf '\211PNG\r\n\032\n\0\0\0\rIHDR\0\0\0\1\0\0\0\1\10\6\0\0\0\37\25\304\211\0\0\0\nIDATx\234c\370\17\0\1\1\1\0\30\335\215\260\0\0\0\0IEND\256B`\202' > "$PF_PNG"
# curl here is a NATIVE Windows binary under Git Bash and cannot resolve an
# MSYS path like /tmp/xxx, so -F reads nothing and dies with exit 26 -- which
# surfaces as HTTP 000 and looks like a server problem rather than a path one.
# Same accommodation as the powershell process kill in cleanup().
PF_UPLOAD="$PF_PNG"
if [ -n "$EXT" ] && command -v cygpath >/dev/null 2>&1; then
  PF_UPLOAD="$(cygpath -w "$PF_PNG")"
fi
PF_UP=$(curl -s -w '\n%{http_code}' -X PATCH "$API/collections/locations/records/$PF_LOC" \
  -H "Authorization: $TA" -F "floorplan=@$PF_UPLOAD;type=image/png")
expect "owner can upload a floorplan" 200 "$(tail -n1 <<<"$PF_UP")" "$PF_UP"
PF_FILE=$(j "$(sed '$d' <<<"$PF_UP")" floorplan)
[ -z "$PF_FILE" ] && die "floorplan upload returned no filename: $PF_UP"
PF_URL="$API/files/locations/$PF_LOC/$PF_FILE"

# The whole point: the URL alone is not enough any more.
expect "anonymous cannot fetch the file by URL alone" "403|404" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$PF_URL")" ""

# The mistake the UI used to make. The AUTH token is not a FILE token, and
# /api/files does not accept one -- this passed silently while the field was
# unprotected because the param was simply ignored.
expect "the auth token is not accepted as a file token" "403|404" \
  "$(curl -s -o /dev/null -w "%{http_code}" "$PF_URL?token=$TA")" ""

# Paired allow, so the denials above cannot be a blanket refusal: a real file
# token from a member of the owning organization works.
req POST /files/token "$TA"
PF_TOK=$(j "$RBODY" token)
[ -z "$PF_TOK" ] && die "owner could not mint a file token: $RBODY"
expect "owner CAN fetch it with a real file token" 200 \
  "$(curl -s -o /dev/null -w '%{http_code}' "$PF_URL?token=$PF_TOK")" ""

# ...and so can a viewer, because locations reads are org-scoped with no role
# branch. A file token does not widen what its holder can read; it carries the
# holder's own identity into apis/file.go, which re-runs the collection's
# viewRule against it.
req POST /files/token "$TV"
PF_TOK_V=$(j "$RBODY" token)
expect "viewer CAN fetch it (reads are org-scoped, not role-scoped)" 200 \
  "$(curl -s -o /dev/null -w '%{http_code}' "$PF_URL?token=$PF_TOK_V")" ""

# The tenancy proof, and the reason this section exists. Eve owns OtherOrg, so
# she can mint a perfectly valid file token -- it just does not resolve to a
# record she may view. Before protection this same request returned the bytes.
TE=$(login eve@test.local)
[ -z "$TE" ] && die "eve login failed: $RBODY"
req POST /files/token "$TE"
PF_TOK_E=$(j "$RBODY" token)
[ -z "$PF_TOK_E" ] && die "eve could not mint a file token: $RBODY"
expect "another tenant's valid file token does NOT open the floorplan" "403|404" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$PF_URL?token=$PF_TOK_E")" ""

# The thumb path is a separate branch in apis/file.go; it must not bypass the
# check. `100x100` is PocketBase's built-in default size, served for any file
# field whether or not the field declares it.
expect "the thumbnail path is protected too" "403|404" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$PF_URL?thumb=100x100")" ""
expect "owner CAN fetch the thumbnail with a file token" 200 \
  "$(curl -s -o /dev/null -w '%{http_code}' "$PF_URL?thumb=100x100&token=$PF_TOK")" ""

req DELETE "/collections/locations/records/$PF_LOC" "$TA"

echo ""
echo "=== 23. inventory photos are an inventory field, not an admin one ==="
# `things.photo` and `locations.photo` were added with NO rule change, on the
# claim that the existing branches already say the right thing: the member
# branch of things.updateRule freezes organization, code, nats_user,
# nebula_host and active, and nothing else, so an ordinary inventory field is
# writable by member and not by viewer or dashboard.
#
# That claim is exactly the kind this suite exists to check. "No rule change
# needed" is a statement ABOUT the rules, and the only thing that can confirm
# it is a real request -- a reviewer reading the branch can reach the same
# wrong conclusion twice.

# Molly, not bob: section 17 deletes bob's membership on purpose, so $TB is no
# longer a member by the time we get here. Section 21 already had to mint its
# own member for the same reason -- reusing hers rather than making a third.
#
# A tiny PNG, and a native path for it: curl here is a Windows binary under Git
# Bash and cannot read an MSYS /tmp path (see section 22).
PH_PNG="$WORK/photo.png"
printf '\211PNG\r\n\032\n\0\0\0\rIHDR\0\0\0\1\0\0\0\1\10\6\0\0\0\37\25\304\211\0\0\0\nIDATx\234c\370\17\0\1\1\1\0\30\335\215\260\0\0\0\0IEND\256B`\202' > "$PH_PNG"
PH_UPLOAD="$PH_PNG"
if [ -n "$EXT" ] && command -v cygpath >/dev/null 2>&1; then
  PH_UPLOAD="$(cygpath -w "$PH_PNG")"
fi

# upload <token> <collection> <record-id> -> RCODE
upload_photo() {
  RCODE=$(curl -s -o /dev/null -w '%{http_code}' -X PATCH \
    "$API/collections/$2/records/$3" -H "Authorization: $1" \
    -F "photo=@$PH_UPLOAD;type=image/png")
}

upload_photo "$TM" things "$THING"
expect "member CAN set a thing photo (it is an inventory field)" 200 "$RCODE" ""
upload_photo "$TV" things "$THING"
expect "viewer cannot set a thing photo" "403|400|404" "$RCODE" ""
upload_photo "$TG" things "$THING"
expect "dashboard cannot set a thing photo" "403|400|404" "$RCODE" ""

# The same three on locations, whose update rule is a different branch.
req POST /collections/locations/records "$TM" \
  "{\"name\":\"Photo Site\",\"code\":\"PHS1\",\"organization\":\"$ORG\"}"
PH_LOC=$(j "$RBODY" id)
[ -z "$PH_LOC" ] && die "photo location create failed: $RBODY"
upload_photo "$TM" locations "$PH_LOC"
expect "member CAN set a location photo" 200 "$RCODE" ""
upload_photo "$TV" locations "$PH_LOC"
expect "viewer cannot set a location photo" "403|400|404" "$RCODE" ""

# Writing a photo must not be a way to reach the fields the member branch
# freezes: -F sends multipart, which is a different parse path from the JSON
# body every other check in this file uses, and the rule is evaluated against
# whatever that path produces.
RCODE=$(curl -s -o /dev/null -w '%{http_code}' -X PATCH \
  "$API/collections/things/records/$THING" -H "Authorization: $TM" \
  -F "photo=@$PH_UPLOAD;type=image/png" -F "active=false")
expect "member cannot smuggle the active flag in beside a photo upload" "403|400|404" "$RCODE" ""
# Read the CURRENT link immediately before the attempt, and aim at a different
# one. `nats_user:changed = false` is satisfied by re-sending the value a field
# already holds, so an attempt that names the existing link is allowed --
# correctly -- and proves nothing about the rule. The first version of this
# check did exactly that and passed for that reason.
req GET "/collections/things/records/$THING" "$TM"
PH_CUR_NATS=$(j "$RBODY" nats_user)
if [ "$PH_CUR_NATS" = "$DEV_NATS" ]; then PH_OTHER_NATS="$BOB_NATS"; else PH_OTHER_NATS="$DEV_NATS"; fi
RCODE=$(curl -s -o /dev/null -w '%{http_code}' -X PATCH \
  "$API/collections/things/records/$THING" -H "Authorization: $TM" \
  -F "photo=@$PH_UPLOAD;type=image/png" -F "nats_user=$PH_OTHER_NATS")
expect "member cannot smuggle a nats_user RELINK in beside a photo upload" "403|400|404" "$RCODE" ""

# And the file itself is protected, like every other upload field. This is the
# guard that would catch a new file field added without the flag -- the Go test
# checks the schema, this checks what the server actually serves.
req GET "/collections/things/records/$THING" "$TM"
PH_FILE=$(j "$RBODY" photo)
if [ -n "$PH_FILE" ]; then
  ok "the photo survived the member upload"
  PH_URL="$API/files/things/$THING/$PH_FILE"
  expect "a thing photo is not served without a file token" "403|404" \
    "$(curl -s -o /dev/null -w '%{http_code}' "$PH_URL")" ""
  req POST /files/token "$TM"
  PH_TOK=$(j "$RBODY" token)
  expect "...and IS served with one" 200 \
    "$(curl -s -o /dev/null -w '%{http_code}' "$PH_URL?token=$PH_TOK")" ""
  req POST /files/token "$TE"
  PH_TOK_E=$(j "$RBODY" token)
  expect "another tenant's file token does not open a thing photo" "403|404" \
    "$(curl -s -o /dev/null -w '%{http_code}' "$PH_URL?token=$PH_TOK_E")" ""
else
  no "the member upload did not stick, so the file checks below cannot run"
fi

req DELETE "/collections/locations/records/$PH_LOC" "$TA"

echo ""
echo "=== 24. ADR 0003: prefixes, generated codes, case, frozen types ==="
# Its own member, for the reason section 21 gives: earlier sections delete and
# re-point shared fixtures. Generated codes match the 30-symbol alphabet (A-Z and
# 0-9 without 0 O 1 I 2 Z) in two chunks.
GEN_RE='[3-9A-HJ-NP-Y]{3}-[3-9A-HJ-NP-Y]{3}'
PRIM=$(mkuser prim@test.local)
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$PRIM\",\"organization\":\"$ORG\",\"role\":\"member\"}"
[ -z "$(j "$RBODY" id)" ] && die "ADR 0003 member membership failed: $RBODY"
req PATCH "/collections/users/records/$PRIM" "$SU" "{\"current_organization\":\"$ORG\"}"
TP=$(login prim@test.local)

# Thing and Location prefixes are separate sets. The unique index on each
# collection covers its own half; hooks/codes.go covers the crossing.
req POST /collections/location_types/records "$TA" \
  "{\"name\":\"Building\",\"code\":\"adr3-building\",\"prefix\":\"BLD\",\"organization\":\"$ORG\"}"
expect "owner can create a location type with a prefix" 200 "$RCODE" "$RBODY"
LT_BLD=$(j "$RBODY" id)
req POST /collections/location_types/records "$TA" \
  "{\"name\":\"Room\",\"code\":\"adr3-room\",\"prefix\":\"RM\",\"organization\":\"$ORG\"}"
expect "and a second, with its own prefix" 200 "$RCODE" "$RBODY"
LT_RM=$(j "$RBODY" id)
req POST /collections/thing_types/records "$TA" \
  "{\"name\":\"Beacon\",\"code\":\"adr3-beacon\",\"prefix\":\"BLD\",\"organization\":\"$ORG\"}"
expect "a thing type cannot take a prefix a location type holds" 400 "$RCODE" "$RBODY"
req POST /collections/thing_types/records "$TA" \
  "{\"name\":\"Camera\",\"code\":\"adr3-camera\",\"prefix\":\"CA\",\"organization\":\"$ORG\"}"
expect "a thing type CAN take a prefix nobody holds (same body shape)" 200 "$RCODE" "$RBODY"
TT_CA=$(j "$RBODY" id)
req POST /collections/thing_types/records "$TA" \
  "{\"name\":\"Sensor\",\"code\":\"adr3-sensor\",\"prefix\":\"SN\",\"organization\":\"$ORG\"}"
expect "and a second thing type, with its own prefix" 200 "$RCODE" "$RBODY"
TT_SN=$(j "$RBODY" id)
req POST /collections/thing_types/records "$TA" \
  "{\"name\":\"Lower\",\"code\":\"adr3-lower\",\"prefix\":\"ca\",\"organization\":\"$ORG\"}"
expect "a lowercase prefix is refused by the field" 400 "$RCODE" "$RBODY"

# A blank code is generated under the type prefix, on the record API and on the
# provisioning route alike.
req POST /collections/locations/records "$TP" \
  "{\"name\":\"Generated Site\",\"type\":\"$LT_BLD\",\"organization\":\"$ORG\"}"
expect "member can create a location without a code" 200 "$RCODE" "$RBODY"
GEN_LOC=$(j "$RBODY" id)
GEN_CODE=$(j "$RBODY" code)
if [[ "$GEN_CODE" =~ ^BLD-$GEN_RE$ ]]; then
  ok "it was given a generated code under its type prefix ($GEN_CODE)"
else
  no "expected a BLD-XXX-XXX code, got '$GEN_CODE'"
fi
req POST "/org/things" "$TP" "{\"name\":\"Route Generated\",\"type\":\"$TT_CA\"}"
expect "the thing route accepts a blank code" 200 "$RCODE" "$RBODY"
RG_CODE=$(j "$RBODY" code)
if [[ "$RG_CODE" =~ ^CA-$GEN_RE$ ]]; then
  ok "the route generated the code under the thing type prefix ($RG_CODE)"
else
  no "expected a CA-XXX-XXX code from the route, got '$RG_CODE'"
fi

# Stored case is kept; uniqueness ignores it. cam-1 next to CAM-1 would be two
# identities and two subject namespaces nobody can tell apart by ear.
req POST /collections/locations/records "$TP" \
  "{\"name\":\"Case A\",\"code\":\"adr3-case\",\"organization\":\"$ORG\"}"
expect "a lowercase code is accepted as typed" 200 "$RCODE" "$RBODY"
req POST /collections/locations/records "$TP" \
  "{\"name\":\"Case B\",\"code\":\"ADR3-CASE\",\"organization\":\"$ORG\"}"
expect "a second code differing only by case is refused" 400 "$RCODE" "$RBODY"

# type is frozen once set. A blank type may be set once. Each deny is paired
# with a permitted edit on the same record.
req PATCH "/collections/locations/records/$GEN_LOC" "$TP" "{\"type\":\"$LT_RM\"}"
expect "member cannot retype a location" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/locations/records/$GEN_LOC" "$TA" "{\"type\":\"$LT_RM\"}"
expect "neither can the owner" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/locations/records/$GEN_LOC" "$TP" '{"name":"Generated Site Renamed"}'
expect "member CAN rename it (same record, so the deny was the frozen type)" 200 "$RCODE" "$RBODY"
req POST /collections/locations/records "$TP" \
  "{\"name\":\"Untyped\",\"code\":\"adr3-untyped\",\"organization\":\"$ORG\"}"
UNTYPED=$(j "$RBODY" id)
req PATCH "/collections/locations/records/$UNTYPED" "$TP" "{\"type\":\"$LT_RM\"}"
expect "a location with no type may be typed once" 200 "$RCODE" "$RBODY"
req PATCH "/collections/locations/records/$UNTYPED" "$TP" "{\"type\":\"$LT_BLD\"}"
expect "and after that its type is frozen" "403|400|404" "$RCODE" "$RBODY"
req POST "/org/things" "$TP" '{"name":"Untyped Thing","code":"adr3-thing"}'
UNTYPED_THING=$(j "$RBODY" id)
req PATCH "/collections/things/records/$UNTYPED_THING" "$TA" "{\"type\":\"$TT_CA\"}"
expect "a thing with no type may be typed once" 200 "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$UNTYPED_THING" "$TA" "{\"type\":\"$TT_SN\"}"
expect "and after that its type is frozen" "403|400|404" "$RCODE" "$RBODY"

echo "=== 25. ADR 0004: locations.path ==="
# The path is computed by hooks/location_path.go on every save. There is no rule
# term for it: a client-sent path is overwritten, never refused, so each check
# here reads the path back rather than expecting a status.
req POST /collections/locations/records "$TP" \
  "{\"name\":\"Path Root\",\"code\":\"adr4-root\",\"path\":\"/forged/\",\"organization\":\"$ORG\"}"
expect "member can create a location, sending a path" 200 "$RCODE" "$RBODY"
P_ROOT=$(j "$RBODY" id)
[ "$(j "$RBODY" path)" = "/adr4-root/" ] && ok "the server computed its path (/adr4-root/)" \
  || no "expected path /adr4-root/, got '$(j "$RBODY" path)'"
req POST /collections/locations/records "$TP" \
  "{\"name\":\"Path Child\",\"code\":\"adr4-child\",\"parent\":\"$P_ROOT\",\"organization\":\"$ORG\"}"
expect "and a child under it" 200 "$RCODE" "$RBODY"
P_CHILD=$(j "$RBODY" id)
[ "$(j "$RBODY" path)" = "/adr4-root/adr4-child/" ] && ok "the child's path runs from the root" \
  || no "expected path /adr4-root/adr4-child/, got '$(j "$RBODY" path)'"
req PATCH "/collections/locations/records/$P_CHILD" "$TP" '{"path":"/forged/","name":"Path Child Renamed"}'
expect "a PATCH carrying a path is not refused" 200 "$RCODE" "$RBODY"
[ "$(j "$RBODY" path)" = "/adr4-root/adr4-child/" ] && ok "and the path it carried was ignored" \
  || no "a client rewrote the path to '$(j "$RBODY" path)'"
req PATCH "/collections/locations/records/$P_ROOT" "$TP" "{\"parent\":\"$P_CHILD\"}"
expect "a location cannot be moved under its own child" 400 "$RCODE" "$RBODY"
req POST "/org/things" "$TP" "{\"name\":\"Path Thing\",\"code\":\"adr4-thing\",\"location\":\"$P_CHILD\"}"
req GET "/collections/things/records?filter=location.path~'%2Fadr4-root%2F'" "$TP"
[ "$(j "$RBODY" totalItems)" = "1" ] && ok "one filter finds a thing two levels under an ancestor" \
  || no "location.path filter returned '$(j "$RBODY" totalItems)' things, expected 1: $(head -c 200 <<<"$RBODY")"

echo ""
echo "=== 26. invite edits and deletes, and the NATS export/import records ==="
# Two rule sets nothing above exercised. Invites were proven for create only, and
# their update and delete rules walk organization.memberships_via_organization,
# a different path from the create rule. Exports and imports are copied into the
# account JWT pb-nats signs, so a write there changes what another account may
# read.
#
# SPLIT is the probe that matters most: admin in OtherOrg, dashboard here. The
# export and import rules test "a membership in this org" and "an owner or admin
# role" as two ?= terms, which is only safe while PocketBase applies both to the
# SAME membership row. If that ever stops being true, SPLIT passes as an admin
# here. dashboard alone cannot catch it, because all of its memberships agree.
SPLIT=$(mkuser split@test.local)
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$SPLIT\",\"organization\":\"$ORG\",\"role\":\"dashboard\"}"
[ -z "$(j "$RBODY" id)" ] && die "split dashboard membership failed: $RBODY"
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$SPLIT\",\"organization\":\"$ORG2\",\"role\":\"admin\"}"
[ -z "$(j "$RBODY" id)" ] && die "split admin membership failed: $RBODY"
req PATCH "/collections/users/records/$SPLIT" "$SU" "{\"current_organization\":\"$ORG\"}"
TS=$(login split@test.local)
[ -z "$TS" ] && die "split login failed: $RBODY"
req PATCH "/collections/users/records/$EVE" "$SU" "{\"current_organization\":\"$ORG2\"}"
TE=$(login eve@test.local)
[ -z "$TE" ] && die "eve login failed: $RBODY"

req POST /collections/invites/records "$TA" \
  "{\"email\":\"gap@test.local\",\"organization\":\"$ORG\",\"role\":\"member\"}"
INV=$(j "$RBODY" id)
[ -z "$INV" ] && die "invite create failed: $RBODY"
req GET "/collections/invites/records/$INV" "$TG"
expect "dashboard cannot read an invitation" 404 "$RCODE" "$RBODY"
req GET "/collections/invites/records/$INV" "$TADM"
expect "admin CAN read it" 200 "$RCODE" "$RBODY"
req PATCH "/collections/invites/records/$INV" "$TG" '{"role":"admin"}'
expect "dashboard cannot change an invitation's role" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/invites/records/$INV" "$TS" '{"role":"admin"}'
expect "an admin of another org cannot change it" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/invites/records/$INV" "$TE" '{"role":"admin"}'
expect "another org's owner cannot change it" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/invites/records/$INV" "$TADM" '{"role":"admin"}'
expect "admin CAN change it (same request, so the denials were authz)" 200 "$RCODE" "$RBODY"
req PATCH "/collections/invites/records/$INV" "$TA" '{"role":"owner"}'
expect "an invitation cannot offer owner" 400 "$RCODE" "$RBODY"
req PATCH "/collections/invites/records/$INV" "$TA" "{\"organization\":\"$ORG2\"}"
expect "owner cannot move an invitation to another org" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/invites/records/$INV" "$TA" '{"role":"viewer"}'
expect "owner CAN edit the same invitation" 200 "$RCODE" "$RBODY"
req DELETE "/collections/invites/records/$INV" "$TG"
expect "dashboard cannot revoke an invitation" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/invites/records/$INV" "$TS"
expect "an admin of another org cannot revoke it" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/invites/records/$INV" "$TADM"
expect "admin CAN revoke it" "200|204" "$RCODE" "$RBODY"

export_payload() { # <name> <org> <account id>
  echo "{\"name\":\"$1\",\"subject\":\"gap.$1.>\",\"type\":\"stream\",\"account_id\":\"$3\",\"organization\":\"$2\"}"
}
req POST /collections/nats_account_exports/records "$TG" "$(export_payload dash-exp "$ORG" "$ACCT")"
expect "dashboard cannot create an export" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nats_account_exports/records "$TS" "$(export_payload split-exp "$ORG" "$ACCT")"
expect "an admin of another org cannot create one here" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nats_account_exports/records "$TA" "$(export_payload xacct-exp "$ORG" "$OTHER_ACCT")"
expect "owner cannot attach an export to another tenant's account" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nats_account_exports/records "$TA" "$(export_payload owner-exp "$ORG" "$ACCT")"
expect "owner CAN create an export (same payload)" 200 "$RCODE" "$RBODY"
EXP=$(j "$RBODY" id)
[ -z "$EXP" ] && die "export create failed: $RBODY"
req GET "/collections/nats_account_exports/records/$EXP" "$TG"
expect "dashboard cannot read an export" 404 "$RCODE" "$RBODY"
req GET "/collections/nats_account_exports/records/$EXP" "$TE"
expect "another org's owner cannot read it" 404 "$RCODE" "$RBODY"
req GET "/collections/nats_account_exports/records/$EXP" "$TADM"
expect "admin CAN read it" 200 "$RCODE" "$RBODY"
req PATCH "/collections/nats_account_exports/records/$EXP" "$TS" '{"description":"edited"}'
expect "an admin of another org cannot edit it" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/nats_account_exports/records/$EXP" "$TA" "{\"organization\":\"$ORG2\"}"
expect "owner cannot move an export to another org" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/nats_account_exports/records/$EXP" "$TADM" '{"description":"edited"}'
expect "admin CAN edit it (same request as the other org's admin)" 200 "$RCODE" "$RBODY"
req DELETE "/collections/nats_account_exports/records/$EXP" "$TE"
expect "another org's owner cannot delete it" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/nats_account_exports/records/$EXP" "$TG"
expect "dashboard cannot delete it" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/nats_account_exports/records/$EXP" "$TADM"
expect "admin CAN delete it" "200|204" "$RCODE" "$RBODY"

req GET "/collections/nats_accounts/records/$OTHER_ACCT" "$SU"
OTHER_PUB=$(j "$RBODY" public_key)
[ -z "$OTHER_PUB" ] && die "OtherOrg's account has no public key: $RBODY"
import_payload() { # <name>
  echo "{\"name\":\"$1\",\"subject\":\"gap.>\",\"account\":\"$OTHER_PUB\",\"type\":\"stream\",\"account_id\":\"$ACCT\",\"organization\":\"$ORG\"}"
}
req POST /collections/nats_account_imports/records "$TG" "$(import_payload dash-imp)"
expect "dashboard cannot create an import" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nats_account_imports/records "$TS" "$(import_payload split-imp)"
expect "an admin of another org cannot create one here" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/nats_account_imports/records "$TA" "$(import_payload owner-imp)"
expect "owner CAN create an import (same payload)" 200 "$RCODE" "$RBODY"
IMP=$(j "$RBODY" id)
[ -z "$IMP" ] && die "import create failed: $RBODY"
req GET "/collections/nats_account_imports/records/$IMP" "$TG"
expect "dashboard cannot read an import" 404 "$RCODE" "$RBODY"
req GET "/collections/nats_account_imports/records/$IMP" "$TADM"
expect "admin CAN read it" 200 "$RCODE" "$RBODY"
req PATCH "/collections/nats_account_imports/records/$IMP" "$TA" "{\"organization\":\"$ORG2\"}"
expect "owner cannot move an import to another org" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/nats_account_imports/records/$IMP" "$TA" '{"description":"edited"}'
expect "owner CAN edit it" 200 "$RCODE" "$RBODY"
req DELETE "/collections/nats_account_imports/records/$IMP" "$TG"
expect "dashboard cannot delete an import" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/nats_account_imports/records/$IMP" "$TA"
expect "owner CAN delete it" "200|204" "$RCODE" "$RBODY"

# The other half of SPLIT: the same user, now in the org it administers. Without
# this, every SPLIT denial above could be a user who can do nothing anywhere.
req PATCH "/collections/users/records/$SPLIT" "$SU" "{\"current_organization\":\"$ORG2\"}"
req POST /collections/nats_account_exports/records "$TS" "$(export_payload split-home "$ORG2" "$OTHER_ACCT")"
expect "SPLIT CAN create an export in the org it administers" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 27. org_stats: counts for operators, and nothing for anyone else ==="
# A view's rule replaces the rules of the tables it reads. org_stats exists so
# an operator can see how big a tenant is without a read branch on things,
# locations or memberships; the old organization page counted through those
# rules and showed 0 for every org but the reader's own. The operator here holds
# no membership anywhere, which is exactly the reader that page got wrong.
req GET "/collections/org_stats/records/$ORG" "$TO"
expect "operator CAN read an organization's counts" 200 "$RCODE" "$RBODY"
STATS="$RBODY"
req GET "/collections/things/records?perPage=1&filter=(organization='$ORG')" "$SU"
WANT_THINGS=$(jn "$RBODY" 'o.totalItems')
req GET "/collections/locations/records?perPage=1&filter=(organization='$ORG')" "$SU"
WANT_LOCS=$(jn "$RBODY" 'o.totalItems')
req GET "/collections/memberships/records?perPage=1&filter=(organization='$ORG')" "$SU"
WANT_MEMBERS=$(jn "$RBODY" 'o.totalItems')
GOT="$(jn "$STATS" 'o.things'):$(jn "$STATS" 'o.locations'):$(jn "$STATS" 'o.members')"
if [ "$GOT" = "$WANT_THINGS:$WANT_LOCS:$WANT_MEMBERS" ] && [ "$WANT_THINGS" -gt 0 ]; then
  ok "...and they are that organization's, not the reader's (things:locations:members $GOT)"
else
  no "org_stats counts $GOT, the organization holds $WANT_THINGS:$WANT_LOCS:$WANT_MEMBERS"
fi
req GET "/collections/org_stats/records/$ORG" "$TA"
expect "the org's own owner cannot read it (same record, so the allow was the operator flag)" 404 "$RCODE" "$RBODY"
req GET "/collections/org_stats/records/$ORG" "$TG"
expect "dashboard cannot read it" 404 "$RCODE" "$RBODY"
req GET "/collections/org_stats/records" "$TA"
if [ "$RCODE" = "200" ] && [ "$(jn "$RBODY" 'o.items.length')" = "0" ]; then
  ok "an owner listing org_stats gets no rows"
else
  no "an owner listing org_stats got HTTP $RCODE: $(head -c 200 <<<"$RBODY")"
fi

echo ""
echo "=== 28. guards that replaced documented traps ==="
# Each of these was a warning in the docs before it was a refusal here. Every
# fixture is new, because the shared ones have been changed by earlier sections.

# 28a. Leaving. Originally only an owner or admin could
# delete a membership, so Leave Org failed for every other role. `dashboard`,
# the zero-authority role, is the probe for both halves.
LEAVER=$(mkuser leaver@test.local)
STAYER=$(mkuser stayer@test.local)
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$LEAVER\",\"organization\":\"$ORG\",\"role\":\"dashboard\"}"
MLEAVER=$(j "$RBODY" id)
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$STAYER\",\"organization\":\"$ORG\",\"role\":\"member\"}"
MSTAYER=$(j "$RBODY" id)
{ [ -z "$MLEAVER" ] || [ -z "$MSTAYER" ]; } && die "leave fixtures failed: $RBODY"
for u in "$LEAVER" "$STAYER"; do
  req PATCH "/collections/users/records/$u" "$SU" "{\"current_organization\":\"$ORG\"}"
done
TLV=$(login leaver@test.local)
TST=$(login stayer@test.local)

req DELETE "/collections/memberships/records/$MSTAYER" "$TLV"
expect "dashboard cannot delete another user's membership" "403|400|404" "$RCODE" "$RBODY"
req DELETE "/collections/memberships/records/$MSTAYER" "$TST"
expect "...but that member CAN leave (same record, so the deny was authz)" "200|204" "$RCODE" "$RBODY"
req DELETE "/collections/memberships/records/$MLEAVER" "$TLV"
expect "dashboard CAN leave the organization" "200|204" "$RCODE" "$RBODY"

# 28b. A REST create that left `active` out stored false, so the tenant was born
# suspended and its first Thing with a NATS identity failed.
NEWOWNER=$(mkuser newowner@test.local)
req POST /collections/organizations/records "$TO" \
  "{\"name\":\"Born Active\",\"owner\":\"$NEWOWNER\"}"
expect "operator creates an organization with no active field" 200 "$RCODE" "$RBODY"
BORN=$(j "$RBODY" id)
if [ "$(j "$RBODY" active)" = "true" ]; then
  ok "...and it is born active"
else
  no "an organization created with no active field is active=$(j "$RBODY" active), want true"
fi
req GET "/collections/nats_accounts/records?filter=(organization='$BORN')" "$SU"
if [ "$(jn "$RBODY" 'o.items[0].active')" = "true" ]; then
  ok "...and so is its NATS account (the symptom the default fixes)"
else
  no "the new organization's NATS account is active=$(jn "$RBODY" 'o.items[0].active'), want true"
fi
req POST /collections/organizations/records "$TO" \
  "{\"name\":\"Born Suspended\",\"owner\":\"$NEWOWNER\",\"active\":false}"
expect "operator creates an organization with active=false" 200 "$RCODE" "$RBODY"
if [ "$(j "$RBODY" active)" = "false" ]; then
  ok "...and the explicit false is kept (the default fills only an omission)"
else
  no "an explicit active=false came back as $(j "$RBODY" active)"
fi

# 28c. A Thing delete reaches neither identity, so it left the credential
# working. hooks/active_flag.go guardThingDelete now refuses it.
GUARD_NATS=$(mknats guard-dev)
req POST /collections/things/records "$SU" \
  "{\"email\":\"guard1@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Guarded\",\"code\":\"GUARD1\",\"organization\":\"$ORG\",\"nats_user\":\"$GUARD_NATS\"}"
GTHING=$(j "$RBODY" id)
{ [ -z "$GUARD_NATS" ] || [ -z "$GTHING" ]; } && die "guarded thing fixture failed: $RBODY"
req DELETE "/collections/things/records/$GTHING" "$TA"
expect "owner cannot delete a Thing whose NATS identity is active" 400 "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$GTHING" "$TA" '{"active":false}'
expect "owner deactivates that Thing" 200 "$RCODE" "$RBODY"
req DELETE "/collections/things/records/$GTHING" "$TA"
expect "...then CAN delete it (same record)" "200|204" "$RCODE" "$RBODY"

# 28d. Editing a used Thing Type's subject_prefix moved every subject of its
# Things. hooks/codes.go now refuses it while a Thing uses the type.
req POST /collections/thing_types/records "$TA" \
  "{\"name\":\"Guard Gate\",\"code\":\"guardgate\",\"organization\":\"$ORG\",\"subject_prefix\":\"gate.{thing}\"}"
expect "owner creates a thing type with a subject prefix" 200 "$RCODE" "$RBODY"
GTYPE=$(j "$RBODY" id)
req PATCH "/collections/thing_types/records/$GTYPE" "$TA" '{"subject_prefix":"gates.{thing}"}'
expect "owner CAN change the prefix while no Thing uses the type" 200 "$RCODE" "$RBODY"
req POST /collections/things/records "$SU" \
  "{\"email\":\"gate1@test.local\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"Gate 1\",\"code\":\"GATE1\",\"organization\":\"$ORG\",\"type\":\"$GTYPE\"}"
[ -z "$(j "$RBODY" id)" ] && die "typed thing fixture failed: $RBODY"
req PATCH "/collections/thing_types/records/$GTYPE" "$TA" '{"subject_prefix":"door.{thing}"}'
expect "owner cannot change the prefix once a Thing uses the type" 400 "$RCODE" "$RBODY"
req PATCH "/collections/thing_types/records/$GTYPE" "$TA" '{"name":"Guard Gate (north)"}'
expect "...but CAN still rename the same type" 200 "$RCODE" "$RBODY"

# 28e. Deleting a used type blanked the frozen type of every record that had it,
# and a blank type may be set again. hooks/codes.go now refuses the delete.
req DELETE "/collections/thing_types/records/$GTYPE" "$TA"
expect "owner cannot delete a thing type a Thing uses" 400 "$RCODE" "$RBODY"

# 28f. A type saved without a code could never get one: the freeze held while
# the code was blank. It may now be set once.
for c in thing_types location_types; do
  req POST "/collections/$c/records" "$TA" "{\"name\":\"No Code\",\"organization\":\"$ORG\"}"
  BLANK=$(j "$RBODY" id)
  [ -z "$BLANK" ] && die "blank $c fixture failed: $RBODY"
  req PATCH "/collections/$c/records/$BLANK" "$TP" '{"code":"late-code"}'
  expect "a member cannot set the blank code of a $c record" "403|400|404" "$RCODE" "$RBODY"
  req PATCH "/collections/$c/records/$BLANK" "$TA" '{"code":"late-code"}'
  expect "owner CAN set it once (same record)" 200 "$RCODE" "$RBODY"
  req PATCH "/collections/$c/records/$BLANK" "$TA" '{"code":"other-code"}'
  expect "...and after that it is frozen" "403|400|404" "$RCODE" "$RBODY"
done

echo ""
echo "=== 29. device-held keys: a Thing enrolls its own key ==="
# plans/device-held-keys.md. A device_key identity holds only the public half
# of its key, and the device enrolls it through POST /api/me/keys. The route
# writes with app.Save(), so its only checks are the caller lookup (Thing auth,
# no record id) and the libraries' invariants, which these exercise over HTTP.

# A NATS user public key, as `nk -gen user -pubout` prints it: base32 of the
# user prefix byte, the raw ed25519 public key and a CRC16 (XMODEM), no padding.
nkey_user() {
  node -e '
    const { generateKeyPairSync } = require("crypto");
    const raw = Buffer.from(generateKeyPairSync("ed25519").publicKey.export({ format: "jwk" }).x, "base64url");
    const body = Buffer.concat([Buffer.from([20 << 3]), raw]);
    let crc = 0;
    for (const b of body) { crc ^= b << 8; for (let i = 0; i < 8; i++) crc = crc & 0x8000 ? ((crc << 1) ^ 0x1021) & 0xffff : (crc << 1) & 0xffff; }
    const all = Buffer.concat([body, Buffer.from([crc & 0xff, crc >> 8])]);
    const A = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"; let bits = 0, val = 0, out = "";
    for (const b of all) { val = (val << 8) | b; bits += 8; while (bits >= 5) { out += A[(val >>> (bits - 5)) & 31]; bits -= 5; } }
    if (bits > 0) out += A[(val << (5 - bits)) & 31];
    process.stdout.write(out);'
}

req POST "/org/things" "$TA" \
  "{\"name\":\"Device Key Gateway\",\"code\":\"devkey-1\",\"nats\":{\"mode\":\"auto\",\"role_id\":\"$NROLE\",\"device_key\":true}}"
expect "owner CAN create a thing whose NATS key the device holds" 200 "$RCODE" "$RBODY"
DK_EMAIL=$(j "$RBODY" email)
DK_PASS=$(j "$RBODY" password)
req POST /collections/things/auth-with-password "" \
  "{\"identity\":\"$DK_EMAIL\",\"password\":\"$DK_PASS\"}"
TDK=$(j "$RBODY" token)
[ -z "$TDK" ] && die "device-key thing login failed: $RBODY"

# Before enrollment there is no JWT, and leaf-config names the route to call.
req GET "/me/leaf-config" "$TDK"
expect "leaf-config answers 409 until the device enrolls its key" 409 "$RCODE" "$RBODY"

DK_KEY=$(nkey_user)
req POST "/me/keys" "$TDK" "{\"nats_public_key\":\"$DK_KEY\"}"
expect "a thing CAN enroll its own NATS key" 200 "$RCODE" "$RBODY"

# After: the JWT is there and the creds are not. The seed never left the device.
req GET "/me/leaf-config" "$TDK"
DK_LC=$(jn "$RBODY" 'o.jwt && !o.creds ? "ok" : "jwt=" + !!o.jwt + " creds=" + !!o.creds')
if [ "$DK_LC" = "ok" ]; then
  ok "leaf-config serves the JWT and no creds for a device-held key"
else
  no "leaf-config for a device-held key: $DK_LC"
fi

req POST "/me/keys" "$TDK" "{\"nats_public_key\":\"$(nkey_user)\"}"
expect "a thing cannot enroll a different key over its enrolled one" 409 "$RCODE" "$RBODY"

# dashboard, the zero-authority probe: a console user is not a Thing.
req POST "/me/keys" "$TG" "{\"nats_public_key\":\"$(nkey_user)\"}"
expect "dashboard cannot call /api/me/keys" "401|403" "$RCODE" "$RBODY"

# device_key is frozen at create, by pb-nats, whoever writes.
req GET "/collections/things/records?filter=(code='devkey-1')" "$SU"
DK_NATS=$(jn "$RBODY" 'o.items[0].nats_user')
req PATCH "/collections/nats_users/records/$DK_NATS" "$TA" '{"device_key":false}'
expect "owner cannot change device_key on an identity" 400 "$RCODE" "$RBODY"

# A device with no agent: an owner pastes the key on a waiting row. The update
# rule says who (owner/admin), pb-nats says what.
req POST "/org/things" "$TA" \
  "{\"name\":\"Device Key Sensor\",\"code\":\"devkey-2\",\"nats\":{\"mode\":\"auto\",\"role_id\":\"$NROLE\",\"device_key\":true}}"
req GET "/collections/things/records?filter=(code='devkey-2')" "$SU"
DK_WAITING=$(jn "$RBODY" 'o.items[0].nats_user')
[ -z "$DK_WAITING" ] && die "waiting device-key identity fixture failed: $RBODY"
PASTE_KEY=$(nkey_user)
req PATCH "/collections/nats_users/records/$DK_WAITING" "$TB" "{\"public_key\":\"$PASTE_KEY\"}"
expect "member cannot paste a key on a waiting identity" "400|403|404" "$RCODE" "$RBODY"
req PATCH "/collections/nats_users/records/$DK_WAITING" "$TA" "{\"public_key\":\"$PASTE_KEY\"}"
expect "owner CAN paste a key on a waiting identity (same payload)" 200 "$RCODE" "$RBODY"

echo ""
echo "=== 30. ADR 0010: reads_inventory, and GET /api/me/inventory ==="
# The flag lets a Thing read its whole organization inventory, which no Thing
# could read before. A sensor keeps its password in its flash, so granting the
# read is a management action: owner/admin only, on create as on update. The
# route serves fixed fields by name and never a record id.
inv_thing() { # <code> <org> [extra json fields] -> id
  req POST /collections/things/records "$SU" \
    "{\"email\":\"${1,,}@inv.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"$1\",\"code\":\"$1\",\"organization\":\"$2\",\"active\":true${3:-}}"
  j "$RBODY" id
}
INV=$(inv_thing INV-1 "$ORG")
INV_PLAIN=$(inv_thing INV-2 "$ORG")
INV_OTHER=$(inv_thing INV-OTHER "$ORG2" ',"reads_inventory":true')
[ -z "$INV" ] || [ -z "$INV_PLAIN" ] || [ -z "$INV_OTHER" ] && die "inventory thing fixtures failed: $RBODY"

# bob left the organization in section 17, so a member made here does the
# member checks. Otherwise a member denial would pass for having no membership.
INV_MEMBER=$(mkuser inv-member@test.local)
req POST /collections/memberships/records "$SU" \
  "{\"user\":\"$INV_MEMBER\",\"organization\":\"$ORG\",\"role\":\"member\"}"
req PATCH "/collections/users/records/$INV_MEMBER" "$SU" "{\"current_organization\":\"$ORG\"}"
TINV_M=$(login inv-member@test.local)
[ -z "$TINV_M" ] && die "inventory member login failed: $RBODY"

req PATCH "/collections/things/records/$INV" "$TG" '{"reads_inventory":true}'
expect "dashboard cannot let a thing read the inventory" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$INV" "$TINV_M" '{"reads_inventory":true}'
expect "member cannot let a thing read the inventory" "403|400|404" "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$INV" "$TINV_M" '{"name":"INV-1 renamed"}'
expect "...but CAN rename the same thing" 200 "$RCODE" "$RBODY"
req PATCH "/collections/things/records/$INV" "$TA" '{"reads_inventory":true}'
expect "owner CAN let a thing read the inventory (same field, so the deny was authz)" 200 "$RCODE" "$RBODY"

inv_create_body() { # <code> [extra json fields]
  echo "{\"email\":\"${1,,}@inv.test\",\"password\":\"Password123!\",\"passwordConfirm\":\"Password123!\",\"emailVisibility\":true,\"name\":\"$1\",\"code\":\"$1\",\"organization\":\"$ORG\"${2:-}}"
}
req POST /collections/things/records "$TINV_M" "$(inv_create_body INV-3 ',"reads_inventory":true')"
expect "member cannot create a thing that reads the inventory" "403|400|404" "$RCODE" "$RBODY"
req POST /collections/things/records "$TINV_M" "$(inv_create_body INV-3)"
expect "member CAN create the same thing without the flag" 200 "$RCODE" "$RBODY"
req POST /collections/things/records "$TA" "$(inv_create_body INV-4 ',"reads_inventory":true')"
expect "owner CAN create a thing that reads the inventory" 200 "$RCODE" "$RBODY"

req POST /collections/things/auth-with-password "" '{"identity":"inv-1@inv.test","password":"Password123!"}'
TINV=$(j "$RBODY" token)
req POST /collections/things/auth-with-password "" '{"identity":"inv-2@inv.test","password":"Password123!"}'
TINV_PLAIN=$(j "$RBODY" token)
[ -z "$TINV" ] || [ -z "$TINV_PLAIN" ] && die "inventory thing login failed: $RBODY"
req GET "/collections/organizations/records/$ORG" "$SU"
ORG_CODE=$(j "$RBODY" code)

req GET "/me/inventory" "$TINV"
expect "a thing with reads_inventory CAN read the inventory" 200 "$RCODE" "$RBODY"
INV_ANSWER=$(jn "$RBODY" "o.organization === '$ORG_CODE' && o.things.some(t => t.code === 'INV-1') && o.things.some(t => t.code === 'TH1') && !JSON.stringify(o).includes('INV-OTHER') && !JSON.stringify(o).includes('$INV') && o.things.every(t => !('id' in t)) ? 'ok' : JSON.stringify(o).slice(0, 200)")
if [ "$INV_ANSWER" = "ok" ]; then
  ok "...its own organization, by code, with no record ids and nothing from another organization"
else
  no "the inventory answer is wrong: $INV_ANSWER"
fi
req GET "/me/inventory" "$TINV_PLAIN"
expect "a thing without reads_inventory cannot read the inventory" 403 "$RCODE" "$RBODY"
req GET "/me/inventory" "$TG"
expect "dashboard cannot call /api/me/inventory (a console user is not a thing)" "401|403" "$RCODE" "$RBODY"
req GET "/me/inventory" ""
expect "anonymous cannot call /api/me/inventory" 401 "$RCODE" "$RBODY"

req PATCH "/collections/things/records/$INV" "$TA" '{"reads_inventory":false}'
expect "owner CAN take the grant away" 200 "$RCODE" "$RBODY"
req GET "/me/inventory" "$TINV"
expect "...and the thing's next call is refused" 403 "$RCODE" "$RBODY"

# ----------------------------------------------------------------------- result

TOTAL=$((PASS + FAIL))
echo ""
if [ "$TOTAL" -ne "$EXPECTED_CHECKS" ]; then
  echo "  FAIL  ran $TOTAL checks, expected $EXPECTED_CHECKS -- a check exited early"
  FAIL=$((FAIL + 1))
fi
echo "==================== $PASS passed, $FAIL failed ===================="
[ "$FAIL" -gt 0 ] && exit 1
exit 0
