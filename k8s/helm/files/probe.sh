#!/bin/sh
set -eu

timezone='{.spec.containers[0].env[?(@.name=="TZ")].value}'
zoneinfo='{.spec.containers[0].volumeMounts[?(@.mountPath=="/usr/share/zoneinfo")].mountPath}'
for attempt in $(seq 1 120); do
  injection=$(kubectl --namespace "$NAMESPACE" run k8tz-bootstrap-probe \
    --image="$PROBE_IMAGE" --restart=Never --labels=dogu.name=k8tz-bootstrap-probe \
    --dry-run=server -o "jsonpath=$timezone:$zoneinfo") || injection=''
  if [ "$injection" = "$EXPECTED_TIMEZONE:/usr/share/zoneinfo" ]; then
    echo 'k8tz injected the configured timezone and zoneinfo into the probe'
    exit 0
  fi
  sleep 2
done
echo 'k8tz did not inject the configured timezone and zoneinfo before the timeout' >&2
exit 1
