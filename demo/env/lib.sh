# shellcheck shell=bash
# Shared by up.sh, run.sh and proc.sh. Sourced, never run.
#
# Everything the demo makes is under $DEMO (default: demo-env/ at the
# repository root), so `rm -rf demo-env` is the whole teardown.
#
# shellcheck disable=SC2034 # the variables below are for the scripts that source this

set -euo pipefail

ENV_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$ENV_DIR/../.." && pwd)
DEMO=${DEMO_ENV:-$REPO/demo-env}
BIN=$DEMO/bin
LOGS=$DEMO/logs
SECRETS=$DEMO/secrets
PLAT=$DEMO/platform
NW=$DEMO/orgs/northwind
MSP=$DEMO/orgs/msp

# Every seeded login, and the init admin, use this password.
DEMO_PASSWORD=${DEMO_PASSWORD:-demo1234}
ADMIN_EMAIL=admin@demo.local

# Everything listens on loopback. The demo's passwords are public, so reach it
# from another machine through `ssh -L`, never by binding it wider (README.md).
PLATFORM_HTTP=127.0.0.1:8090
NATS_SERVER=nats://127.0.0.1:4222
ACCESSD_HTTP=127.0.0.1:8091
HELPDESK_HTTP=127.0.0.1:8092
HISTORY_HTTP=127.0.0.1:8080
VM_HTTP=127.0.0.1:8428
VL_HTTP=127.0.0.1:9428
GRAFANA_PORT=3000

# Each tenant org's owner, and the console identity its rule-router runs as
# (demo/rules/README.md). Each org is its own account, so its own process.
# org:owner email:console user
TENANTS="northwind:dana@northwind.example:console-dana ironbridge:marcus@ironbridge.example:console-marcus galewind:sofia@galewind.example:console-sofia"

# The helpdesk's seed has its own password, and its own staff. Maya is an
# admin there, which creating a customer needs.
HD_PASSWORD=demo12345
HD_ADMIN=maya@msp.example

# The four controllers demo-seed creates as Things, and their sites.
CONTROLLERS="ctrl-kc-dc1-1:KC-DC1 ctrl-kc-dc1-2:KC-DC1 ctrl-kc-office-1:KC-OFFICE ctrl-sgf-xd2-1:SGF-XD2"

# The platform reads its nats.conf through this variable, in init and in
# serve alike. --nats-config is serve's flag only.
export STONE_AGE_NATS_EMBEDDED_CONFIG=$PLAT/nats-config/nats.conf

# Each organization's JetStream disk ceiling, applied when its account is
# made, so it matters from init on. The default is 5 GiB, and nats-server
# reserves every account's ceiling from its own, which is 75% of the free
# disk. On a disk with less than about 27 GB free the fourth account (msp)
# is refused JetStream, which only the platform's log says, and the helpdesk
# sees "no responders". The demo's streams hold far less than 2 GiB.
export STONE_AGE_NATS_DEFAULT_LIMITS_MAX_JETSTREAM_DISK_STORAGE=2147483648

log() { printf '==> %s\n' "$*" >&2; }
note() { printf '    %s\n' "$*" >&2; }
die() { printf 'demo: %s\n' "$*" >&2; exit 1; }

# stone with its contexts and creds kept under $DEMO, never in ~/.config.
stone() { XDG_CONFIG_HOME=$DEMO/.config "$BIN/stone" "$@"; }

# wait_for <what> <seconds> <command...>: polls, never sleeps blind.
wait_for() {
	local what=$1 secs=$2
	shift 2
	local end=$((SECONDS + secs))
	until "$@" >/dev/null 2>&1; do
		((SECONDS < end)) || die "gave up after ${secs}s waiting for $what"
		sleep 2
	done
}

# tcp_open <host:port>, with bash's /dev/tcp so nothing else is needed.
tcp_open() { (exec 3<>"/dev/tcp/${1%:*}/${1##*:}") 2>/dev/null; }

# The checkout a repository's files come from: <REPO>_SRC when set, else the
# pinned clone up.sh made.
src_dir() {
	local var
	var=$(printf '%s_SRC' "$1" | tr 'a-z-' 'A-Z_')
	if [[ -n ${!var:-} ]]; then
		(cd "${!var}" && pwd)
	else
		printf '%s\n' "$DEMO/src/$1"
	fi
}
