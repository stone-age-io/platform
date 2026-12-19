#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# run.sh: starts the demo. Every process runs under goreman, one Procfile line
# each, and stops on Ctrl-C. How each process is configured is in proc.sh.
#
#   demo/env/run.sh            start everything, in the foreground
#   demo/env/run.sh --check    start everything, check it end to end, stop,
#                              and exit non-zero on any miss (the nightly job)

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[[ -f $DEMO/.up ]] || die "nothing to run yet: run demo/env/up.sh first"

procs=(platform victoria-metrics victoria-logs history grafana accessd)
for c in $CONTROLLERS; do procs+=("${c%%:*}"); done
procs+=(rr-telemetry rr-access)

procfile=$DEMO/Procfile
: >"$procfile"
for p in "${procs[@]}"; do
	printf '%s: exec %q %s\n' "$p" "$ENV_DIR/proc.sh" "$p" >>"$procfile"
done

if [[ ${1:-} != --check ]]; then
	cat >&2 <<EOF
==> starting ${#procs[@]} processes (Ctrl-C stops them all)
    console   http://$PLATFORM_HTTP   dana@northwind.example / $DEMO_PASSWORD
    accessd   http://$ACCESSD_HTTP   admin@local.dev / $DEMO_PASSWORD
    grafana   http://127.0.0.1:$GRAFANA_PORT   admin / $DEMO_PASSWORD
EOF
	cd "$DEMO"
	exec "$BIN/goreman" -f "$procfile" -set-ports=false start
fi

# ---------------------------------------------------------------- check ----
#
# Each check names what it proves. Together they cross every repository
# boundary the demo has: the platform's seed and credentials, rule-router's
# rules on the seeded subjects, accessd and its controllers on one account,
# history's stream, inventory and stores, and Grafana's provisioning.

log "starting ${#procs[@]} processes for the check (output in $LOGS/run-check.log)"
(cd "$DEMO" && exec "$BIN/goreman" -f "$procfile" -set-ports=false start) >"$LOGS/run-check.log" 2>&1 &
runner=$!
trap 'kill $runner 2>/dev/null; wait $runner 2>/dev/null || true' EXIT

failed=0
# check <what> <seconds> <command...>
check() {
	local what=$1 secs=$2
	shift 2
	local end=$((SECONDS + secs))
	until "$@" >/dev/null 2>&1; do
		if ((SECONDS >= end)); then
			printf '    FAIL  %s (%ss)\n' "$what" "$secs" >&2
			failed=$((failed + 1))
			return 0
		fi
		sleep 3
	done
	printf '    ok    %s\n' "$what" >&2
}

ready() { curl -fs "http://$1/api/ready" | jq -e "$2"; }

# heard <subject> <seconds> <how many distinct subjects>
heard() {
	local tmp=$DEMO/dl/heard.json
	timeout "$2" "$BIN/stone" --context demo-northwind nats sub "$1" --json >"$tmp" 2>/dev/null || true
	(($(grep -o '"subject":"[^"]*"' "$tmp" | sort -u | wc -l) >= $3))
}
export XDG_CONFIG_HOME=$DEMO/.config

vm_has() {
	curl -fs "http://$VM_HTTP/api/v1/query" --data-urlencode "query=count($1)" |
		jq -e '.data.result | length > 0'
}

history_answers() {
	"$BIN/stone" --context demo-northwind nats req history.HIST-01.cmd.metrics.query \
		'{"query": "thing_celsius{thing=\"TP-001\"}"}' --timeout 5s | grep -q TP-001
}

# history_has_inventory: ready, every stream read, and the inventory it read
# as HIST-01 holds as many Things as the platform shows Dana. Counted, not
# written down: demo-seed's count moves, and up.sh adds HIST-01 and ACCESS-01.
history_has_inventory() {
	local want
	want=$("$BIN/stone" --context demo-northwind thing ls -o json | jq length)
	curl -fs "http://$HISTORY_HTTP/api/ready" | jq -e --arg want "$want things," \
		'.state == "ok" and (.checks[] | select(.name == "inventory") | .detail | startswith($want))'
}

vl_has_events() {
	curl -fs "http://$VL_HTTP/select/logsql/query" -d 'query=*' -d limit=1 | grep -q .
}

check "platform ready" 120 ready "$PLATFORM_HTTP" .ready
check "rule-router: TP-001 reads every 5s" 60 heard temp-probe.TP-001.telemetry.temperature 15 1
check "accessd ready" 120 ready "$ACCESSD_HTTP" .ready
check "four controllers heartbeating" 90 heard 'acc.*.heartbeat.ctrl.*' 40 4
check "history ready: every stream read, the platform's whole inventory" 180 history_has_inventory
check "VictoriaMetrics holds thing_celsius" 180 vm_has thing_celsius
check "VictoriaLogs holds events" 180 vl_has_events
check "history answers on history.HIST-01.cmd.metrics.query" 60 history_answers
check "grafana up" 120 curl -fs "http://127.0.0.1:$GRAFANA_PORT/api/health"

if ((failed)); then
	log "$failed check(s) failed. The processes' output is in $LOGS/run-check.log"
	exit 1
fi
log "every check passed"
