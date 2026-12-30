#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# run.sh: starts the demo. Every process runs under goreman, one Procfile line
# each, and stops on Ctrl-C. How each process is configured is in proc.sh.
#
#   demo/env/run.sh            start everything, in the foreground
#   demo/env/run.sh --check    start everything, check it end to end, stop,
#                              and exit non-zero on any miss (the demo-env
#                              workflow runs this on every push to main)

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[[ -f $DEMO/.up ]] || die "nothing to run yet: run demo/env/up.sh first"

procs=(platform victoria-metrics victoria-logs history grafana accessd helpdesk)
for c in $CONTROLLERS; do procs+=("${c%%:*}"); done
for t in $TENANTS; do procs+=("rr-${t%%:*}"); done
procs+=(rr-access)

procfile=$DEMO/Procfile
: >"$procfile"
for p in "${procs[@]}"; do
	printf '%s: exec %q %s\n' "$p" "$ENV_DIR/proc.sh" "$p" >>"$procfile"
done

if [[ ${1:-} != --check ]]; then
	cat >&2 <<EOF
==> starting ${#procs[@]} processes (Ctrl-C stops them all)
    console   http://$PLATFORM_HTTP   dana@northwind.example, marcus@ironbridge.example,
                                    sofia@galewind.example / $DEMO_PASSWORD
                                    $ADMIN_EMAIL / $ADMIN_PASSWORD
    accessd   http://$ACCESSD_HTTP   admin@local.dev / $DEMO_PASSWORD
    helpdesk  http://$HELPDESK_HTTP   $HD_ADMIN / $HD_PASSWORD
    grafana   http://127.0.0.1:$GRAFANA_PORT   admin / $ADMIN_PASSWORD
EOF
	cd "$DEMO"
	exec "$BIN/goreman" -f "$procfile" -set-ports=false start
fi

# ---------------------------------------------------------------- check ----
#
# Each check names what it proves. Together they cross every repository
# boundary the demo has: the platform's seed and credentials, rule-router's
# rules on the seeded subjects in all three accounts, accessd and its
# controllers on one account, history's stream, inventory and stores,
# Grafana's provisioning, and a ticket crossing from a managed org's account
# into the operator's, to the helpdesk.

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

# heard <org> <subject> <seconds> <how many distinct subjects>, in that org's
# account.
heard() {
	local tmp=$DEMO/dl/heard.json
	timeout "$3" "$BIN/stone" --context "demo-$1" nats sub "$2" --json >"$tmp" 2>/dev/null || true
	(($(grep -o '"subject":"[^"]*"' "$tmp" | sort -u | wc -l) >= $4))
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

# ticket_filed <org> <customer code>: a ticket published in <org>'s account
# on helpdesk.cmd.tickets.create is filed under that customer. From
# northwind it crosses the managed-org export into msp's account as
# helpdesk.northwind.cmd.tickets.create. From msp it is the operator's own,
# filed under nats.org_code. Each try publishes again, and the dedupe_key
# makes a repeat a count on the first ticket, not a second ticket.
run_id=$(date +%s)
ticket_filed() {
	local title="demo check $run_id from $1" body token
	body=$(jq -nc --arg t "$title" '{title: $t, dedupe_key: $t, body: "run.sh --check"}')
	"$BIN/stone" --context "demo-$1" nats pub helpdesk.cmd.tickets.create "$body" >/dev/null
	token=$(jq -n --arg e "$HD_ADMIN" --arg p "$HD_PASSWORD" '{identity: $e, password: $p}' |
		curl -fsS -H 'Content-Type: application/json' -d @- \
			"http://$HELPDESK_HTTP/api/collections/staff/auth-with-password" | jq -er .token)
	curl -fsS -G -H "Authorization: $token" "http://$HELPDESK_HTTP/api/collections/tickets/records" \
		--data-urlencode "filter=(title='$title')" --data-urlencode expand=customer |
		jq -e --arg c "$2" '.items[0].expand.customer.code == $c'
}

vl_has_events() {
	curl -fs "http://$VL_HTTP/select/logsql/query" -d 'query=*' -d limit=1 | grep -q .
}

check "platform ready" 120 ready "$PLATFORM_HTTP" .ready
check "northwind rule-router: TP-001 reads every 5s" 60 heard northwind temp-probe.TP-001.telemetry.temperature 15 1
# PM-001's readings follow the shift (weekdays 06-21 New York, and every 15s
# overnight), so none arrive on a weekend afternoon. Its heartbeat never stops.
check "ironbridge rule-router: PM-001 heartbeats every 30s" 90 heard ironbridge power-meter.PM-001.heartbeat 40 1
check "galewind rule-router: TC-114 reads every 5s" 60 heard galewind turbine-ctl.TC-114.telemetry.generation 15 1
check "accessd ready" 120 ready "$ACCESSD_HTTP" .ready
check "four controllers heartbeating" 90 heard northwind 'acc.*.heartbeat.ctrl.*' 40 4
check "history ready: every stream read, the platform's whole inventory" 180 history_has_inventory
check "VictoriaMetrics holds thing_celsius" 180 vm_has thing_celsius
check "VictoriaLogs holds events" 180 vl_has_events
check "history answers on history.HIST-01.cmd.metrics.query" 60 history_answers
check "grafana up" 120 curl -fs "http://127.0.0.1:$GRAFANA_PORT/api/health"
check "helpdesk ready, taking tickets from NATS" 120 ready "$HELPDESK_HTTP" \
	'.ready and (.checks[] | select(.name == "nats_ingest") | .state == "ok")'
check "a northwind ticket crosses into msp, filed under northwind" 90 ticket_filed northwind northwind
check "an msp ticket is filed under msp" 90 ticket_filed msp msp

if ((failed)); then
	log "$failed check(s) failed. The processes' output is in $LOGS/run-check.log"
	exit 1
fi
log "every check passed"
