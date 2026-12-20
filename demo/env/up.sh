#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# up.sh: everything the demo needs before it runs. Downloads, the platform and
# its seed, each organization's credentials, streams and buckets, and the
# Things the services sign in as. Safe to run again: every step checks first,
# and nothing here deletes data. `rm -rf demo-env` is the reset.
#
#   demo/env/up.sh            then   demo/env/run.sh
#
# Phases 1 and 2 of plans/demo-env.md: the platform, its three tenant
# organizations, and the operator org MSP with the helpdesk.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

for tool in curl tar git jq sha256sum sha1sum go; do
	command -v "$tool" >/dev/null || die "needs $tool on PATH"
done
[[ $(uname -s)/$(uname -m) == Linux/x86_64 ]] || die "linux/amd64 only (this is $(uname -s)/$(uname -m))"

mkdir -p "$BIN" "$LOGS" "$DEMO/dl" "$DEMO/src" "$DEMO/opt" "$DEMO/.stamp"
install -d -m 700 "$SECRETS"

# ---------------------------------------------------------------- fetch ----

# lock_line <name> [<kind>]: a repository can have a release line and a
# source line under one name (helpdesk does).
lock_line() { awk -v n="$1" -v k="${2:-}" '$1 == n && (k == "" || $2 == k) { print; exit }' "$ENV_DIR/versions.lock"; }

# verify <file> <algorithm:hex>
verify() {
	local algo=${2%%:*} want=${2#*:} got
	got=$("${algo}sum" "$1" | cut -d' ' -f1)
	[[ $got == "$want" ]] || die "$(basename "$1"): $algo is $got, versions.lock says $want. Refusing it."
}

# stamp <name> [value]: what is installed for <name>, so a re-run skips it
# and a changed lock or *_SRC replaces it.
stamp() {
	if (($# == 2)); then printf '%s\n' "$2" >"$DEMO/.stamp/$1"; else cat "$DEMO/.stamp/$1" 2>/dev/null || true; fi
}

# fetch_release <name>: download, verify and unpack into dl/<name>/.
# Prints the unpacked directory.
fetch_release() {
	local name=$1 kind version url sum
	read -r _ kind version url sum <<<"$(lock_line "$name" release)"
	[[ $kind == release ]] || die "versions.lock has no release named $name"
	local file=$DEMO/dl/${url##*/} out=$DEMO/dl/$name
	if [[ ! -f $file ]]; then
		note "downloading ${url##*/}"
		curl -fL --retry 3 --progress-bar -o "$file.part" "$url"
		mv "$file.part" "$file"
	fi
	verify "$file" "$sum"
	rm -rf "$out" && mkdir -p "$out"
	tar -xzf "$file" -C "$out"
	printf '%s\n' "$out"
}

# install_bin <name> <file in the archive> [<*_SRC variable> <go package>]
# A binary from its pinned release, or built from a checkout when the
# repository's *_SRC variable is set.
install_bin() {
	local name=$1 file=$2 var=${3:-} pkg=${4:-}
	local version
	version=$(lock_line "$name" release | awk '{ print $3 }')
	if [[ -n $var && -n ${!var:-} ]]; then
		log "$name: building from ${!var}"
		go build -C "${!var}" -o "$BIN/$name" "$pkg"
		stamp "$name" "src:${!var}"
		return
	fi
	[[ $(stamp "$name") == "$version" && -x $BIN/$name ]] && return
	log "$name $version"
	local dir path
	dir=$(fetch_release "$name")
	path=$(find "$dir" -type f -name "$file" | head -n1)
	[[ -n $path ]] || die "${name}'s archive has no $file"
	install -m 755 "$path" "$BIN/$name"
	stamp "$name" "$version"
}

# The platform from a checkout needs its console built first: without Node,
# pb_public holds only a placeholder page (.gitignore says why).
install_platform() {
	if [[ -n ${PLATFORM_SRC:-} ]]; then
		command -v npm >/dev/null || die "PLATFORM_SRC needs npm, to build the console"
		log "stone-age: building from $PLATFORM_SRC, console included"
		(cd "$PLATFORM_SRC/ui" && npm ci --silent && npm run build --silent)
		go build -C "$PLATFORM_SRC" -o "$BIN/stone-age" .
		stamp stone-age "src:$PLATFORM_SRC"
	else
		install_bin stone-age stone-age
	fi
}

# fetch_source <repo>: the pinned tag, checked against its commit.
fetch_source() {
	local name=$1 var kind version url sum
	var=$(printf '%s_SRC' "$name" | tr 'a-z-' 'A-Z_')
	[[ -n ${!var:-} ]] && return
	read -r _ kind version url sum <<<"$(lock_line "$name" source)"
	[[ $kind == source ]] || die "versions.lock has no source named $name"
	local dir=$DEMO/src/$name want=${sum#commit:}
	if [[ $(git -C "$dir" rev-parse HEAD 2>/dev/null) == "$want" ]]; then return; fi
	log "$name $version (source)"
	rm -rf "$dir"
	git clone -q --depth 1 --branch "$version" -c advice.detachedHead=false "$url" "$dir"
	[[ $(git -C "$dir" rev-parse HEAD) == "$want" ]] ||
		die "$name $version is not commit $want. Was the tag moved? Refusing it."
}

install_grafana() {
	local v
	v=$(lock_line grafana | awk '{ print $3 }')/$(lock_line vl-datasource | awk '{ print $3 }')
	[[ $(stamp grafana) == "$v" && -x $DEMO/opt/grafana/bin/grafana ]] && return
	log "grafana and the VictoriaLogs data source (Grafana is about 500 MB)"
	local dir
	dir=$(fetch_release grafana)
	rm -rf "$DEMO/opt/grafana"
	mv "$(find "$dir" -mindepth 1 -maxdepth 1 -type d | head -n1)" "$DEMO/opt/grafana"
	dir=$(fetch_release vl-datasource)
	rm -rf "$DEMO/opt/grafana-plugins" && mkdir -p "$DEMO/opt/grafana-plugins"
	mv "$dir"/* "$DEMO/opt/grafana-plugins/"
	stamp grafana "$v"
}

log "fetching into $DEMO"
install_platform
install_bin stone stone STONE_CLI_SRC .
install_bin rule-router rule-router RULE_ROUTER_SRC ./cmd/rule-router
install_bin accessd accessd ACCESS_CONTROL_SRC ./cmd/accessd
install_bin access-controller access-controller ACCESS_CONTROL_SRC ./cmd/access-controller
install_bin history history SERVICES_SRC ./cmd/history
install_bin helpdesk helpdesk HELPDESK_SRC ./cmd/helpdesk
install_bin victoria-metrics victoria-metrics-prod
install_bin victoria-logs victoria-logs-prod
install_grafana
fetch_source access-control
fetch_source services
fetch_source helpdesk
goreman_version=$(lock_line goreman | awk '{ print $3 }')
if [[ $(stamp goreman) != "$goreman_version" ]]; then
	log "goreman $goreman_version"
	GOBIN=$BIN go install "github.com/mattn/goreman@$goreman_version"
	stamp goreman "$goreman_version"
fi

ACCESS_DIR=$(src_dir access-control)
SERVICES_DIR=$(src_dir services)
HELPDESK_DIR=$(src_dir helpdesk)

# ------------------------------------------------------------- platform ----

mkdir -p "$PLAT"
# Run from $PLAT so the platform never picks up the repository's config.yaml.
platform() { (cd "$PLAT" && "$BIN/stone-age" --dir "$PLAT/pb_data" "$@"); }

if [[ ! -f $STONE_AGE_NATS_EMBEDDED_CONFIG ]]; then
	log "platform: init (admin $ADMIN_EMAIL, operator org MSP)"
	STONE_AGE_BOOTSTRAP_PASSWORD=$DEMO_PASSWORD platform init --email "$ADMIN_EMAIL" --operator-org MSP \
		>>"$LOGS/up-platform.log" 2>&1 || die "init failed: see $LOGS/up-platform.log"
fi
if [[ ! -f $PLAT/.seeded ]]; then
	log "platform: demo-seed"
	platform demo-seed --confirm >>"$LOGS/up-platform.log" 2>&1 || die "demo-seed failed: see $LOGS/up-platform.log"
	touch "$PLAT/.seeded"
fi

# The rest needs a running platform. It stops when this script exits.
if curl -fs "http://$PLATFORM_HTTP/api/health" >/dev/null 2>&1; then
	die "something already answers on $PLATFORM_HTTP. Stop run.sh before running up.sh."
fi
log "platform: starting it for the rest of setup"
(cd "$PLAT" && exec "$BIN/stone-age" --dir "$PLAT/pb_data" serve --nats --http "$PLATFORM_HTTP") \
	>>"$LOGS/up-platform.log" 2>&1 &
platform_pid=$!
trap 'kill $platform_pid 2>/dev/null; wait $platform_pid 2>/dev/null || true' EXIT
wait_for "the platform on $PLATFORM_HTTP" 60 curl -fs "http://$PLATFORM_HTTP/api/health"

# ---------------------------------------------------------- organizations ----

# owner_login <org> <owner email>: a stone context, demo-<org>, signed in as
# the org's owner.
owner_login() {
	local org=$1 email=$2 ctx=demo-$1
	stone context create "$ctx" --url "http://$PLATFORM_HTTP" --nats-url "$NATS_SERVER" >/dev/null 2>&1 || true
	printf '%s' "$DEMO_PASSWORD" | stone --context "$ctx" auth login --email "$email" --password-stdin >/dev/null
	stone --context "$ctx" org switch "$org" >/dev/null
}

# owner_creds <org> <console user>: the console credential linked to the
# owner's membership, as a file for the rule-routers, once the account is live.
owner_creds() {
	local org=$1 user=$2 ctx=demo-$1 creds
	# Sync first: login sets up the NATS context only for a membership that
	# already has an identity, and the init admin's in msp gets one after.
	creds=$(stone --context "$ctx" nats sync-context | awk '$1 == "creds:" { print $2 }')
	[[ -f $creds ]] || die "stone wrote no creds file for $org"
	# For up to 30s after serve starts, pb-nats holds every account back
	# (plans/e2e-suite.md, "Found in Phase 0"). Poll until this one is live.
	# A core publish returns before NATS could refuse it for permissions, so
	# this proves the connection, and _INBOX is a subject every role here has.
	wait_for "${org}'s NATS account" 90 stone --context "$ctx" nats pub _INBOX.demo.up.ping up
	mkdir -p "$DEMO/orgs/$org"
	install -m 600 "$creds" "$DEMO/orgs/$org/$user.creds"
}

owner_context() {
	owner_login "$1" "$2"
	owner_creds "$1" "$3"
}

# twin <org>: the bucket the rules write reported state into.
twin() {
	local ctx=demo-$1
	stone --context "$ctx" kv bucket info twin >/dev/null 2>&1 && return
	printf '{"history": 10}\n' >"$DEMO/dl/twin.json"
	stone --context "$ctx" kv bucket create twin --config "$DEMO/dl/twin.json" >/dev/null
	note "$1: created the twin bucket"
}

# provision <org> <code> <name> <type> <role>: a Thing for a service that
# signs in as itself. Its password is shown once, so it goes to $SECRETS
# until the service's first start has saved a session.
provision() {
	local org=$1 code=$2 name=$3 type=$4 role=$5 ctx=demo-$1
	local id=$DEMO/orgs/$org/$code.identity
	if stone --context "$ctx" thing get "$code" >/dev/null 2>&1; then
		[[ -f $id ]] || die "$org has a Thing $code that this demo-env did not make. Delete it, or start from an empty demo-env."
		return
	fi
	local out
	out=$(stone --context "$ctx" thing provision --code "$code" --name "$name" \
		--type "$type" --nats-mode auto --nats-role "$role")
	awk '$1 == "email:" { print $2 }' <<<"$out" >"$id"
	(umask 077 && awk '$1 == "password:" { printf "%s", $2 }' <<<"$out" >"$SECRETS/$code.password")
	[[ -s $id && -s $SECRETS/$code.password ]] || die "could not read ${code}'s login from stone's output"
	note "$org: provisioned $code"
}

log "northwind: Dana's credential, twin, COLDCHAIN"
owner_context northwind dana@northwind.example console-dana
twin northwind
stone --context demo-northwind js stream info COLDCHAIN >/dev/null 2>&1 ||
	stone --context demo-northwind js stream create COLDCHAIN --config "$REPO/demo/history/coldchain.json" >/dev/null

log "northwind: the services and access-control contracts"
# demo-seed already wrote access-control's device types. The dry run records
# what the contract would change on top of them (plans/demo-env.md, "Still
# open").
{
	echo "--- $(date -u +%FT%TZ)"
	stone --context demo-northwind apply --template "$SERVICES_DIR/contract/"
	echo "--- access-control contract, dry run"
	stone --context demo-northwind apply --template --dry-run "$ACCESS_DIR/contract/"
	stone --context demo-northwind apply --template "$ACCESS_DIR/contract/"
} >>"$LOGS/up-apply.log"

log "northwind: the history and accessd Things"
provision northwind HIST-01 History history history
stone --context demo-northwind thing update HIST-01 --reads-inventory >/dev/null
provision northwind ACCESS-01 "Access Control" access-server accessd

log "northwind: the controllers' credentials"
mkdir -p "$NW/access"
for c in $CONTROLLERS; do
	code=${c%%:*}
	mkdir -p "$NW/access/$code"
	(umask 077 && stone --context demo-northwind nats-user get "$code" --fields creds_file -o json |
		jq -er .creds_file >"$NW/access/$code.creds")
done

if [[ ! -f $NW/access/.seeded ]]; then
	log "northwind: accessd demo-seed"
	(cd "$NW/access" && export SA_ACCESSD_DATADIR=$NW/access/pb_data &&
		"$BIN/accessd" migrate up && "$BIN/accessd" demo-seed --confirm) \
		>>"$LOGS/up-accessd.log" 2>&1 || die "accessd seed failed: see $LOGS/up-accessd.log"
	touch "$NW/access/.seeded"
fi

# The rules stay in their repositories, linked into the org's directory, so
# an edit there is what runs.
mkdir -p "$NW/rules" "$NW/history/vm" "$NW/history/vl" "$NW/history/grafana"
# history v0.7.0's keeper writes its creds into this directory but does not
# create it (accessd creates its own). Fixed in services after v0.7.0. Drop
# this line once versions.lock pins a release with the fix.
install -d -m 700 "$NW/history/creds"
ln -sfn "$REPO/demo/rules/northwind" "$NW/rules/telemetry"
ln -sfn "$ACCESS_DIR/demo/rules" "$NW/rules/access"

# --------------------------------------------- ironbridge and galewind ----

# Only a credential, twin and their rules: neither has a service of its own.
for t in $TENANTS; do
	IFS=: read -r org email user <<<"$t"
	[[ $org == northwind ]] && continue
	log "$org: ${email%%@*}'s credential, twin, rules"
	owner_context "$org" "$email" "$user"
	twin "$org"
	mkdir -p "$DEMO/orgs/$org/rules"
	ln -sfn "$REPO/demo/rules/$org" "$DEMO/orgs/$org/rules/telemetry"
done

# ------------------------------------------------------ msp and helpdesk ----

# The operator org. Its owner is the init admin, and its account is where the
# managed orgs' helpdesk.> export arrives, as helpdesk.<org>.> (feature 11).
log "msp: the admin's console identity, the helpdesk contract and Thing"
owner_login msp "$ADMIN_EMAIL"
{
	echo "--- $(date -u +%FT%TZ) helpdesk contract and msp-console, in msp"
	stone --context demo-msp apply --template "$HELPDESK_DIR/contract/"
	stone --context demo-msp apply --template "$ENV_DIR/msp/"
} >>"$LOGS/up-apply.log"
# demo-seed gives each tenant owner a console identity, and the platform gives
# the init admin none. This one may watch helpdesk.> and file tickets only as
# the operator (demo/env/msp/nats_roles/msp-console.yaml says why).
if ! stone --context demo-msp nats-user get console-admin >/dev/null 2>&1; then
	stone --context demo-msp nats-user create --nats-username console-admin \
		--email console-admin@msp.nats.local --password "$(head -c 24 /dev/urandom | base64)" \
		--account-id MSP --role-id msp-console --active=true >/dev/null
fi
msp_id=$(stone --context demo-msp org ls -o json | jq -er '.[] | select(.code == "msp") | .id')
membership=$(stone --context demo-msp membership ls -o json |
	jq -er --arg o "$msp_id" '.[] | select(.organization == $o and .nats_user == "") | .id' || true)
[[ -n $membership ]] && stone --context demo-msp membership update "$membership" --nats-user console-admin >/dev/null
owner_creds msp console-admin
provision msp HD-01 Helpdesk helpdesk-server helpdesk

hd() { (cd "$MSP/helpdesk" && HELPDESK_DATA_DIR=$MSP/helpdesk/pb_data exec "$BIN/helpdesk" "$@"); }
mkdir -p "$MSP/helpdesk"
if [[ ! -f $MSP/helpdesk/.seeded ]]; then
	log "msp: helpdesk seed-demo"
	hd seed-demo --confirm >>"$LOGS/up-helpdesk.log" 2>&1 || die "helpdesk seed failed: see $LOGS/up-helpdesk.log"
	touch "$MSP/helpdesk/.seeded"
fi

# A ticket on helpdesk.cmd.tickets.create, with no org in the subject, is the
# operator's own, and is filed under the customer whose code is msp. The seed
# has eight customers and none for the operator, and a ticket with no customer
# is logged and dropped. The record goes through the API as a staff admin,
# from a helpdesk started without NATS for the purpose.
hd_api() {
	local method=$1 path=$2
	shift 2
	curl -fsS -X "$method" -H "Authorization: $hd_token" -H 'Content-Type: application/json' \
		"http://$HELPDESK_HTTP$path" "$@"
}
if [[ ! -f $MSP/helpdesk/.customer ]]; then
	log "msp: the helpdesk's customer for msp"
	tcp_open "$HELPDESK_HTTP" && die "something already answers on $HELPDESK_HTTP. Stop run.sh before running up.sh."
	# Not through hd: a function run in the background is a subshell of its
	# own, and $! would name it rather than the helpdesk.
	(cd "$MSP/helpdesk" && HELPDESK_DATA_DIR=$MSP/helpdesk/pb_data exec "$BIN/helpdesk" serve --http "$HELPDESK_HTTP") \
		>>"$LOGS/up-helpdesk.log" 2>&1 &
	hd_pid=$!
	trap 'kill $hd_pid $platform_pid 2>/dev/null; wait 2>/dev/null || true' EXIT
	wait_for "the helpdesk on $HELPDESK_HTTP" 60 curl -fs "http://$HELPDESK_HTTP/api/health"
	hd_token=$(jq -n --arg e "$HD_ADMIN" --arg p "$HD_PASSWORD" '{identity: $e, password: $p}' |
		curl -fsS -H 'Content-Type: application/json' -d @- \
			"http://$HELPDESK_HTTP/api/collections/staff/auth-with-password" | jq -er .token)
	if [[ $(hd_api GET "/api/collections/customers/records?filter=(code='msp')" | jq .totalItems) == 0 ]]; then
		hd_api POST /api/collections/customers/records -d '{"name": "MSP", "code": "msp", "active": true}' >/dev/null
	fi
	kill "$hd_pid"
	wait "$hd_pid" 2>/dev/null || true
	touch "$MSP/helpdesk/.customer"
fi

# A password is needed only until the service has saved a session.
[[ -f $NW/history/creds/platform-session.json ]] && rm -f "$SECRETS/HIST-01.password"
[[ -f $NW/access/creds/platform-session.json ]] && rm -f "$SECRETS/ACCESS-01.password"
[[ -f $MSP/helpdesk/creds/platform-session.json ]] && rm -f "$SECRETS/HD-01.password"

date -u +%FT%TZ >"$DEMO/.up"
log "done. Start it with: demo/env/run.sh"
cat >&2 <<EOF
    console   http://$PLATFORM_HTTP   dana@northwind.example, marcus@ironbridge.example,
                                    sofia@galewind.example, $ADMIN_EMAIL / $DEMO_PASSWORD
    accessd   http://$ACCESSD_HTTP   admin@local.dev / $DEMO_PASSWORD
    helpdesk  http://$HELPDESK_HTTP   $HD_ADMIN / $HD_PASSWORD
    grafana   http://127.0.0.1:$GRAFANA_PORT   admin / $DEMO_PASSWORD
EOF
