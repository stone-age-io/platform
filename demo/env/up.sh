#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# up.sh: everything the demo needs before it runs. Downloads, the platform and
# its seed, each organization's credentials, streams and buckets, and the
# Things the services sign in as. Safe to run again: every step checks first,
# and nothing here deletes data. `rm -rf demo-env` is the reset.
#
#   demo/env/up.sh            then   demo/env/run.sh
#
# Phase 1 of plans/demo-env.md: the platform and Northwind.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

for tool in curl tar git jq sha256sum sha1sum go; do
	command -v "$tool" >/dev/null || die "needs $tool on PATH"
done
[[ $(uname -s)/$(uname -m) == Linux/x86_64 ]] || die "linux/amd64 only (this is $(uname -s)/$(uname -m))"

mkdir -p "$BIN" "$LOGS" "$DEMO/dl" "$DEMO/src" "$DEMO/opt" "$DEMO/.stamp"
install -d -m 700 "$SECRETS"

# ---------------------------------------------------------------- fetch ----

lock_line() { awk -v n="$1" '$1 == n { print; exit }' "$ENV_DIR/versions.lock"; }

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
	read -r _ kind version url sum <<<"$(lock_line "$name")"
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
	version=$(lock_line "$name" | awk '{ print $3 }')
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
	read -r _ kind version url sum <<<"$(lock_line "$name")"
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
install_bin victoria-metrics victoria-metrics-prod
install_bin victoria-logs victoria-logs-prod
install_grafana
fetch_source access-control
fetch_source services
goreman_version=$(lock_line goreman | awk '{ print $3 }')
if [[ $(stamp goreman) != "$goreman_version" ]]; then
	log "goreman $goreman_version"
	GOBIN=$BIN go install "github.com/mattn/goreman@$goreman_version"
	stamp goreman "$goreman_version"
fi

ACCESS_DIR=$(src_dir access-control)
SERVICES_DIR=$(src_dir services)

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

# owner_context <org> <owner email> <console user>: a stone context signed in
# as the org's owner, and the owner's console credential for the
# rule-routers.
owner_context() {
	local org=$1 email=$2 user=$3 ctx=demo-$1
	stone context create "$ctx" --url "http://$PLATFORM_HTTP" --nats-url "$NATS_SERVER" >/dev/null 2>&1 || true
	printf '%s' "$DEMO_PASSWORD" | stone --context "$ctx" auth login --email "$email" --password-stdin >/dev/null
	stone --context "$ctx" org switch "$org" >/dev/null
	# For up to 30s after serve starts, pb-nats holds every account back
	# (plans/e2e-suite.md, "Found in Phase 0"). Poll until this one is live.
	wait_for "${org}'s NATS account" 90 stone --context "$ctx" nats pub demo.up.ping up
	local creds
	creds=$(stone --context "$ctx" nats sync-context | awk '$1 == "creds:" { print $2 }')
	[[ -f $creds ]] || die "stone wrote no creds file for $email"
	mkdir -p "$DEMO/orgs/$org"
	install -m 600 "$creds" "$DEMO/orgs/$org/$user.creds"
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

# A password is needed only until the service has saved a session.
[[ -f $NW/history/creds/platform-session.json ]] && rm -f "$SECRETS/HIST-01.password"
[[ -f $NW/access/creds/platform-session.json ]] && rm -f "$SECRETS/ACCESS-01.password"

date -u +%FT%TZ >"$DEMO/.up"
log "done. Start it with: demo/env/run.sh"
cat >&2 <<EOF
    console   http://$PLATFORM_HTTP   dana@northwind.example / $DEMO_PASSWORD
    accessd   http://$ACCESSD_HTTP   admin@local.dev / $DEMO_PASSWORD
    grafana   http://127.0.0.1:$GRAFANA_PORT   admin / $DEMO_PASSWORD
EOF
