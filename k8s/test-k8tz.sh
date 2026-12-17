#!/usr/bin/env bash
set -euo pipefail

chart=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

render() {
  helm template core "$chart" --namespace ecosystem --api-versions k8s.cloudogu.com/v1/Component "$@"
}

reject() {
  if render "$@" > /dev/null 2> "$tmp/error"; then
    echo "Expected Helm to reject $*" >&2
    exit 1
  fi
  grep -qE 'k8tz|global\.timezone' "$tmp/error" || { cat "$tmp/error" >&2; exit 1; }
}

# --reuse-values replaces the parent defaults with those of the previous release.
cp -R "$chart" "$tmp/upgrade"
yq -i 'del(.k8tz)' "$tmp/upgrade/values.yaml"
legacy=components.k8s-dogu-operator.valuesObject.global.timezone=America/Phoenix
operator='select(.kind == "Component" and .metadata.name == "k8s-dogu-operator") | .spec.valuesYamlOverwrite | from_yaml'
chart="$tmp/upgrade" render --is-upgrade --set "$legacy" > "$tmp/old"
yq -e "$operator | .global.timezone == \"America/Phoenix\"" "$tmp/old" > /dev/null
if grep -qE 'charts/k8tz/|wait-for-k8tz' "$tmp/old"; then
  echo 'Upgrade enabled k8tz without an explicit opt-in' >&2
  exit 1
fi

reject --set-string k8tz.enabled=false
reject --set k8tz.enabled=null
reject --set k8tz.enabled=true --set "$legacy"
reject --set k8tz.enabled=true,k8tz.global.timezone=America/Phoenix
reject --set k8tz.enabled=true,components.k8s-dogu-operator.valuesConfigRef.name=overrides
reject --set k8tz.enabled=true --set-string k8tz.webhook.certManager.enabled=false
reject --set k8tz.enabled=true,k8tz.webhook.certManager.enabled=false,k8tz.webhook.crtPEM=cert
reject --set k8tz.enabled=true,k8tz.webhook.keyPEM=key

render --set k8tz.enabled=true > "$tmp/first"
render --set k8tz.enabled=true > "$tmp/second"
cmp "$tmp/first" "$tmp/second"
yq -e "$operator | .global.timezone == \"Europe/Berlin\"" "$tmp/first" > /dev/null
grep -q 'name: wait-for-k8tz' "$tmp/first"
yq -e 'select(.kind == "Component" and .metadata.name == "k8s-dogu-operator") | .metadata.annotations."argocd.argoproj.io/sync-wave" == "1"' "$tmp/first" > /dev/null
yq -e 'select(.kind == "Issuer") | .metadata.name == "core-k8tz-selfsigned"' "$tmp/first" > /dev/null
yq -e 'select(.kind == "Certificate") | (.spec.issuerRef.name == "core-k8tz-selfsigned" and .spec.dnsNames[0] == "core.k8tz.svc")' "$tmp/first" > /dev/null
yq -e 'select(.kind == "MutatingWebhookConfiguration") | .metadata.annotations."cert-manager.io/inject-ca-from" == "k8tz/core-k8tz-tls"' "$tmp/first" > /dev/null

render --is-upgrade --set k8tz.enabled=true,components.k8s-dogu-operator.disabled=true > "$tmp/staged"
grep -q 'name: wait-for-k8tz' "$tmp/staged"

render --set k8tz.enabled=true,k8tz.webhook.certManager.enabled=false \
  --set k8tz.webhook.crtPEM=cert,k8tz.webhook.keyPEM=key,k8tz.webhook.caBundle=ca > "$tmp/pem"
yq -e 'select(.kind == "Secret" and .metadata.name == "core-k8tz-tls") | (.data."tls.crt" == "Y2VydA==" and .data."tls.key" == "a2V5")' "$tmp/pem" > /dev/null
yq -e 'select(.kind == "MutatingWebhookConfiguration") | .webhooks[0].clientConfig.caBundle == "Y2E="' "$tmp/pem" > /dev/null

chart="$tmp/upgrade" render --is-upgrade --set "$legacy" --set k8tz.enabled=true,global.timezone=America/Phoenix,use-lop-idp=true > "$tmp/active"
if grep -q 'name: wait-for-k8tz' "$tmp/active"; then
  echo 'A regular upgrade must not depend on webhook availability' >&2
  exit 1
fi
yq -e "$operator | (.global.timezone == \"America/Phoenix\" and .controllerManager.env.authRegistrationEnabled)" "$tmp/active" > /dev/null
yq -e 'select(.kind == "Deployment" and .metadata.name == "core-k8tz") | .spec.template.spec.containers[0].args[2] == "America/Phoenix"' "$tmp/active" > /dev/null
yq -e 'select(.kind == "MutatingWebhookConfiguration") | .webhooks[0] |
  (.failurePolicy == "Ignore" and .objectSelector.matchExpressions[0].key == "dogu.name" and
  .namespaceSelector.matchExpressions[0].values[0] == "ecosystem")' "$tmp/active" > /dev/null
