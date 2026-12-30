#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# proc.sh <name>: starts one of the demo's processes. Each Procfile line that
# run.sh writes is `exec proc.sh <name>`, so this file is the one place that
# says how each process is configured: by environment variable, over the
# config files already committed in each repository. Nothing here edits a
# config file.
#
# A process that needs the platform or NATS waits for it first, so starting
# everything at once never kills the runner on a refused connection.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

name=${1:?usage: proc.sh <name>}

after_platform() {
	wait_for "the platform" 120 curl -fs "http://$PLATFORM_HTTP/api/health"
	wait_for "NATS" 120 tcp_open 127.0.0.1:4222
}

# first_password <variable> <code> <session file>: the Thing's password, on
# its first start only. Once the session exists, up.sh deletes the password.
first_password() {
	if [[ ! -f $3 && -f $SECRETS/$2.password ]]; then
		export "$1=$(cat "$SECRETS/$2.password")"
	fi
}

case $name in
platform)
	cd "$PLAT"
	exec "$BIN/stone-age" --dir "$PLAT/pb_data" serve --nats --http "$PLATFORM_HTTP"
	;;

rr-*)
	# rr-<org> runs that org's telemetry rules, and rr-access access-control's
	# rules in Northwind. Each as the org owner's console identity.
	org=${name#rr-} rules=telemetry
	[[ $org == access ]] && org=northwind rules=access
	user=
	for t in $TENANTS; do
		IFS=: read -r o _ u <<<"$t"
		[[ $o == "$org" ]] && user=$u
	done
	[[ -n $user ]] || die "no organization named $org"
	after_platform
	export RR_NATS_CREDSFILE=$DEMO/orgs/$org/$user.creds
	# The link resolved: rule-router walks --rules without following a link at
	# its root, and finds no rule files in one.
	exec "$BIN/rule-router" --config "$REPO/demo/rules/rule-router.yaml" \
		--rules "$(readlink -f "$DEMO/orgs/$org/rules/$rules")"
	;;

accessd)
	after_platform
	cd "$NW/access"
	identity=$(cat "$NW/ACCESS-01.identity")
	export SA_ACCESSD_DATADIR=$NW/access/pb_data \
		SA_ACCESSD_CODE=ACCESS-01 \
		SA_NATS_URLS=$NATS_SERVER \
		SA_NATS_CREDSFILE=$NW/access/creds/accessd.creds \
		SA_PLATFORM_URL=http://$PLATFORM_HTTP \
		SA_PLATFORM_IDENTITY="$identity" \
		SA_PLATFORM_SESSIONFILE=$NW/access/creds/platform-session.json \
		SA_PLATFORM_ALLOWINSECURE=true \
		SA_LOGGING_ENCODING=console
	first_password SA_PLATFORM_PASSWORD ACCESS-01 "$SA_PLATFORM_SESSIONFILE"
	exec "$BIN/accessd" serve --http "$ACCESSD_HTTP"
	;;

helpdesk)
	after_platform
	cd "$MSP/helpdesk"
	identity=$(cat "$MSP/HD-01.identity")
	# The creds stay outside the data directory: PocketBase backups archive all
	# of it, and the helpdesk refuses a creds path inside it.
	export HELPDESK_DATA_DIR=$MSP/helpdesk/pb_data \
		HELPDESK_NATS_URLS=$NATS_SERVER \
		HELPDESK_NATS_CREDS_FILE=$MSP/helpdesk/creds/helpdesk.creds \
		HELPDESK_NATS_CODE=HD-01 \
		HELPDESK_NATS_ORG_CODE=msp \
		HELPDESK_PLATFORM_URL=http://$PLATFORM_HTTP \
		HELPDESK_PLATFORM_IDENTITY="$identity" \
		HELPDESK_PLATFORM_SESSION_FILE=$MSP/helpdesk/creds/platform-session.json \
		HELPDESK_PLATFORM_ALLOW_INSECURE=true
	first_password HELPDESK_PLATFORM_PASSWORD HD-01 "$HELPDESK_PLATFORM_SESSION_FILE"
	exec "$BIN/helpdesk" serve --http "$HELPDESK_HTTP"
	;;

ctrl-*)
	after_platform
	location=
	for c in $CONTROLLERS; do [[ ${c%%:*} == "$name" ]] && location=${c#*:}; done
	[[ -n $location ]] || die "no controller named $name"
	# Its own directory: a controller writes ./data/bindings.json.
	cd "$NW/access/$name"
	export SA_CONTROLLER_CODE=$name \
		SA_CONTROLLER_LOCATION=$location \
		SA_NATS_URLS=$NATS_SERVER \
		SA_NATS_CREDSFILE=$NW/access/$name.creds \
		SA_METRICS_ENABLED=false \
		SA_LOGGING_ENCODING=console
	exec "$BIN/access-controller"
	;;

victoria-metrics)
	exec "$BIN/victoria-metrics" -httpListenAddr="$VM_HTTP" \
		-storageDataPath="$NW/history/vm" -retentionPeriod=13M \
		-dedup.minScrapeInterval=1ms -promscrape.config="$REPO/demo/history/scrape.yaml"
	;;

victoria-logs)
	exec "$BIN/victoria-logs" -httpListenAddr="$VL_HTTP" \
		-storageDataPath="$NW/history/vl" -retentionPeriod=90d
	;;

history)
	after_platform
	identity=$(cat "$NW/HIST-01.identity")
	set -a
	# shellcheck source=../history/northwind.env
	source "$REPO/demo/history/northwind.env"
	set +a
	export NATS_URL=$NATS_SERVER \
		NATS_CREDS=$NW/history/creds/history.creds \
		SESSION_FILE=$NW/history/creds/platform-session.json \
		PLATFORM_URL=http://$PLATFORM_HTTP \
		PLATFORM_IDENTITY="$identity" \
		STREAMS=COLDCHAIN,ACC_EVENTS \
		METRICS_URL=http://$VM_HTTP \
		EVENTS_URL=http://$VL_HTTP \
		HTTP_ADDR=$HISTORY_HTTP
	first_password PLATFORM_PASSWORD HIST-01 "$SESSION_FILE"
	exec "$BIN/history"
	;;

grafana)
	cd "$DEMO/opt/grafana"
	export GF_PATHS_PROVISIONING=$REPO/demo/history/grafana \
		GF_PATHS_DATA=$NW/history/grafana \
		GF_PATHS_PLUGINS=$DEMO/opt/grafana-plugins \
		GF_PATHS_LOGS=$LOGS/grafana \
		GF_SERVER_HTTP_ADDR=127.0.0.1 \
		GF_SERVER_HTTP_PORT=$GRAFANA_PORT \
		GF_SECURITY_ADMIN_PASSWORD=$ADMIN_PASSWORD
	exec bin/grafana server --homepath "$DEMO/opt/grafana"
	;;

*)
	die "no process named $name"
	;;
esac
