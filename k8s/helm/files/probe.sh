#!/bin/sh
set -eu

timezone='{.spec.containers[0].env[?(@.name=="TZ")].value}'
zoneinfo='{.spec.containers[0].volumeMounts[?(@.mountPath=="/usr/share/zoneinfo")].mountPath}'
injected() {
  injection=$(kubectl --namespace "$NAMESPACE" run k8tz-bootstrap-probe \
    --image="$PROBE_IMAGE" --restart=Never "$1" \
    --dry-run=server -o "jsonpath=$timezone:$zoneinfo") || return 1
  [ "$injection" = "$EXPECTED_TIMEZONE:/usr/share/zoneinfo" ]
}

for attempt in $(seq 1 120); do
  if injected --labels=dogu.name=k8tz-bootstrap-probe && injected --annotations=k8s.cloudogu.com/dogu-pod=true; then
    echo 'k8tz injected the configured timezone and zoneinfo into both V2 and V3 probes'
    exit 0
  fi
  sleep 2
done
echo 'k8tz did not inject the configured timezone and zoneinfo before the timeout' >&2
exit 1
