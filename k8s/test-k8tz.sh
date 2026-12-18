#!/usr/bin/env bash
set -euo pipefail

chart=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
operatorOverride=()

render() {
  helm template core "$chart" --namespace ecosystem --api-versions k8s.cloudogu.com/v1/Component "${operatorOverride[@]}" "$@"
}

reject() {
  if render "$@" > /dev/null 2> "$tmp/error"; then
    echo "Expected Helm to reject $*" >&2
    exit 1
  fi
  grep -qE 'k8tz|global\.timezone' "$tmp/error" || { cat "$tmp/error" >&2; exit 1; }
}

# Released operators through 3.40.1 ignore the probe and do not mark V3 Pods.
for version in 3.39.2 3.40.1 3.40.1-local.1 latest; do
  reject --set "k8tz.enabled=true,components.k8s-dogu-operator.version=$version"
  grep -q 'timezoneProbe' "$tmp/error"
done
reject --is-upgrade --set k8tz.enabled=true,components.k8s-dogu-operator.version=3.40.1
render > "$tmp/default"
if grep -Eq 'charts/k8tz/|timezoneProbe' "$tmp/default"; then
  echo 'Do not enable k8tz by default until the pinned Dogu Operator supports it' >&2
  exit 1
fi

# Exercise the integration with a local prerelease until the operator is published.
operatorOverride=(--set-string components.k8s-dogu-operator.version=3.40.2-local.63672)

# --reuse-values replaces the parent defaults with those of the previous release.
cp -R "$chart" "$tmp/upgrade"
yq -i 'del(.k8tz) | .components.k8s-dogu-operator-crd.version = "3.5.0"' "$tmp/upgrade/values.yaml"
legacy=components.k8s-dogu-operator.valuesObject.global.timezone=America/Phoenix
operator='select(.kind == "Component" and .metadata.name == "k8s-dogu-operator") | .spec.valuesYamlOverwrite | from_yaml'
chart="$tmp/upgrade" render --is-upgrade --set "$legacy" > "$tmp/old"
yq -e "$operator | .global.timezone == \"America/Phoenix\"" "$tmp/old" > /dev/null
if grep -qE 'charts/k8tz/|wait-for-k8tz' "$tmp/old"; then
  echo 'Upgrade enabled k8tz without an explicit opt-in' >&2
  exit 1
fi

chart="$tmp/upgrade" reject --is-upgrade --set k8tz.enabled=true
grep -q 'k8s-dogu-operator-crd.version' "$tmp/error"
for version in 3.7.0 4.0.0-rc.1 latest; do
  reject --set "k8tz.enabled=true,components.k8s-dogu-operator-crd.version=$version"
  grep -q 'k8s-dogu-operator-crd.version' "$tmp/error"
done

reject --set-string k8tz.enabled=false
reject --set k8tz.enabled=null
reject --set k8tz.enabled=true --set "$legacy"
reject --is-upgrade --set k8tz.enabled=false,global.timezone=Asia/Kathmandu --set "$legacy"
reject --set k8tz.enabled=true,k8tz.global.timezone=America/Phoenix
reject --set k8tz.enabled=true,components.k8s-dogu-operator.valuesConfigRef.name=overrides
reject --set k8tz.enabled=true,components.k8s-dogu-operator.deployNamespace=elsewhere
reject --set k8tz.enabled=true --kube-version 1.29.0
reject --set k8tz.enabled=true --set-string k8tz.webhook.certManager.enabled=false
reject --set k8tz.enabled=true,k8tz.webhook.certManager.enabled=false,k8tz.webhook.crtPEM=cert
reject --set k8tz.enabled=true,k8tz.webhook.keyPEM=key

render --set k8tz.enabled=true > "$tmp/first"
render --set k8tz.enabled=true > "$tmp/second"
cmp "$tmp/first" "$tmp/second"
yq -e "$operator | .global.timezone == \"Europe/Berlin\"" "$tmp/first" > /dev/null
probe=$(yq -e 'select(.kind == "ConfigMap" and .metadata.name == "core-k8tz-probe") | .data."probe.sh"' "$tmp/first")
grep -q -- '--dry-run=server' <<< "$probe"
grep -qF -- '--labels=dogu.name=' <<< "$probe"
grep -qF -- '--annotations=k8s.cloudogu.com/dogu-pod=true' <<< "$probe"
checksum=$(printf '%s' "$probe" | sha256sum | cut -d ' ' -f1)
yq -e "$operator | (.timezoneProbe.configMap == \"core-k8tz-probe\" and .timezoneProbe.sha256 == \"$checksum\")" "$tmp/first" > /dev/null
yq -e 'select(.kind == "MutatingWebhookConfiguration") | .webhooks[0].failurePolicy == "Ignore"' "$tmp/first" > /dev/null
yq -e 'select(.kind == "Job" and .metadata.name == "core-k8tz-tls") | .metadata.annotations."helm.sh/hook" == null' "$tmp/first" > /dev/null
if grep -qE '^kind: (Certificate|Issuer)$' "$tmp/first"; then
  echo 'Initial install cannot require cert-manager APIs before Core installs them' >&2
  exit 1
fi
grep -q 'name: wait-for-k8tz' "$tmp/first"
yq -e 'select(.kind == "Component" and .metadata.name == "k8s-dogu-operator") | .metadata.annotations."argocd.argoproj.io/sync-wave" == "1"' "$tmp/first" > /dev/null
yq -e 'select(.kind == "MutatingWebhookConfiguration") | .metadata.annotations."cert-manager.io/inject-ca-from" == "k8tz/core-k8tz-tls"' "$tmp/first" > /dev/null

render --set k8tz.enabled=true --api-versions cert-manager.io/v1/Certificate --api-versions cert-manager.io/v1/Issuer > "$tmp/managed"
yq -e 'select(.kind == "Issuer") | .metadata.name == "core-k8tz-selfsigned"' "$tmp/managed" > /dev/null
yq -e 'select(.kind == "Certificate") | (.spec.issuerRef.name == "core-k8tz-selfsigned" and .spec.dnsNames[0] == "core.k8tz.svc")' "$tmp/managed" > /dev/null
if grep -q 'name: issue-certificate' "$tmp/managed"; then
  echo 'Core must manage the certificate directly when cert-manager APIs are available' >&2
  exit 1
fi

render --is-upgrade --set k8tz.enabled=false,global.timezone=America/Phoenix,use-lop-idp=true > "$tmp/off"
yq -e "$operator | (.global.timezone == \"America/Phoenix\" and .controllerManager.env.authRegistrationEnabled)" "$tmp/off" > /dev/null
render --is-upgrade > "$tmp/legacy"
yq -e "$operator | .global.timezone == null" "$tmp/legacy" > /dev/null
if grep -Eq 'charts/k8tz/|wait-for-k8tz|timezoneProbe|core-k8tz-' "$tmp/off" "$tmp/legacy"; then
  echo 'Explicit opt-out and legacy upgrade must omit all k8tz resources' >&2
  exit 1
fi

render --is-upgrade --set k8tz.enabled=true,components.k8s-dogu-operator.disabled=true > "$tmp/staged"
grep -q 'name: wait-for-k8tz' "$tmp/staged"

render --set k8tz.enabled=true,k8tz.webhook.certManager.enabled=false \
  --set k8tz.webhook.crtPEM=cert,k8tz.webhook.keyPEM=key,k8tz.webhook.caBundle=ca > "$tmp/pem"
yq -e 'select(.kind == "Secret" and .metadata.name == "core-k8tz-tls") | (.data."tls.crt" == "Y2VydA==" and .data."tls.key" == "a2V5")' "$tmp/pem" > /dev/null
yq -e 'select(.kind == "MutatingWebhookConfiguration") | .webhooks[0].clientConfig.caBundle == "Y2E="' "$tmp/pem" > /dev/null

chart="$tmp/upgrade" render --is-upgrade --set "$legacy" --set components.k8s-dogu-operator-crd.version=3.8.0 \
  --set k8tz.enabled=true,global.timezone=America/Phoenix,use-lop-idp=true > "$tmp/active"
if grep -q 'name: wait-for-k8tz' "$tmp/active"; then
  echo 'A regular upgrade must not depend on webhook availability' >&2
  exit 1
fi
yq -e "$operator | (.global.timezone == \"America/Phoenix\" and .controllerManager.env.authRegistrationEnabled)" "$tmp/active" > /dev/null
yq -e 'select(.kind == "Deployment" and .metadata.name == "core-k8tz") | .spec.template.spec.containers[0].args[2] == "America/Phoenix"' "$tmp/active" > /dev/null
yq -e 'select(.kind == "MutatingWebhookConfiguration") | .webhooks[0] |
  (.failurePolicy == "Ignore" and .objectSelector == null and
  (.matchConditions[0].expression | contains("dogu.name")) and
  (.matchConditions[0].expression | contains("k8s.cloudogu.com/dogu-pod")) and
  .namespaceSelector.matchExpressions[0].values[0] == "ecosystem")' "$tmp/active" > /dev/null
