{{/*
Expand the name of the chart.
*/}}
{{- define "ecosystem-core.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "ecosystem-core.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "ecosystem-core.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "ecosystem-core.labels" -}}
helm.sh/chart: {{ include "ecosystem-core.chart" . }}
{{ include "ecosystem-core.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "ecosystem-core.selectorLabels" -}}
app.kubernetes.io/name: {{ include "ecosystem-core.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "ecosystem-core.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "ecosystem-core.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}


{{/*
Require a Secret or ConfigMap and (optionally) a list of keys inside it.
- If .keys is omitted or empty, only the resource's existence is validated.

resourceType is limited to "Secret" or "ConfigMap" when keys need to be validated, because of the "data" key used for
validation.

Usage:
  {{ include "ecosystem-core.requireSecretOrConfigMap" (dict
  		"namespace" .Release.Namespace
  		"resourceType" "Secret"
        "name" "my-secret"
        "keys" (list "username" "password")
     ) }}

  # Only check that the Secret exists:
  {{ include "ecosystem-core.requireSecretOrConfigMap" (dict "namespace" .Release.Namespace "resourceType" "Secret" "name" "my-secret") }}
*/}}
{{- define "ecosystem-core.requireSecretOrConfigMap" -}}
  {{- $ns   := required "missing namespace" .namespace -}}
  {{- $type := required "missing resource type" .resourceType -}}
  {{- $name := required "requireSecret: missing 'name' parameter" .name -}}
  {{- $keys := .keys | default (list) -}}

  {{- $obj := lookup "v1" $type $ns $name -}}
  {{- if not $obj -}}
    {{- fail (printf "%s '%s' does not exist in namespace '%s'." $type $name $ns) -}}
  {{- end -}}

  {{- if gt (len $keys) 0 -}}
    {{- $data   := (index $obj "data") | default (dict) -}}
    {{- $missing := list -}}
    {{- range $i, $k := $keys -}}
      {{- if not (hasKey $data $k) -}}
        {{- $missing = append $missing $k -}}
      {{- end -}}
    {{- end -}}
    {{- if gt (len $missing) 0 -}}
      {{- fail (printf "%s '%s' in namespace '%s' is missing required key(s): %s."
                      $type $name $ns (join ", " $missing)) -}}
    {{- end -}}
  {{- end -}}
{{- end -}}


{{- define "printCloudoguLogo" }}
{{- printf "\n" }}
...
                    ./////,
                ./////==//////*
               ////.  ___   ////.
        ,**,. ////  ,////A,  */// ,**,.
   ,/////////////*  */////*  *////////////A
  ////'        \VA.   '|'   .///'       '///*
 *///  .*///*,         |         .*//*,   ///*
 (///  (//////)**--_./////_----*//////)   ///)
  V///   '°°°°      (/////)      °°°°'   ////
   V/////(////////\. '°°°' ./////////(///(/'
      'V/(/////////////////////////////V'
{{- printf "\n" }}
{{- end }}

{{- define "ecosystem-core.kubectlImage" -}}
{{- with .Values.cleanup.image -}}
{{- printf "%s/%s:%s" (.registry | default "docker.io") (.repository | default "alpine/kubectl") .tag -}}
{{- end -}}
{{- end -}}

{{/*
Builds the effective components map with the k8tz and use-lop-idp overrides.
The $_* assignments are required to suppress the return value of `set`, which would otherwise
be rendered as text output into the generated YAML.
*/}}
{{- define "ecosystem-core.effectiveComponents" -}}
{{- $comps := deepCopy .Values.components -}}
{{- $doguOp := index $comps "k8s-dogu-operator" -}}
{{- $values := $doguOp.valuesObject | default dict -}}
{{- $global := $values.global | default dict -}}
{{- $timezone := get (.Values.global | default dict) "timezone" -}}
{{- if and .Subcharts.k8tz (include "k8tz.enabled" .Subcharts.k8tz) -}}
  {{- $timezone = include "k8tz.timezone" . -}}
  {{- if ne (include "k8tz.timezone" .Subcharts.k8tz) $timezone -}}
    {{- fail "Set the instance timezone with global.timezone, not k8tz.global.timezone." -}}
  {{- end -}}
  {{- $crd := index $comps "k8s-dogu-operator-crd" -}}
  {{- $crdVersion := $crd.version | default "latest" -}}
  {{- if and (not $crd.disabled) (or (eq $crdVersion "latest") (not (semverCompare ">=3.8.0-0 <4.0.0-0" $crdVersion))) -}}
    {{- fail "k8tz requires components.k8s-dogu-operator-crd.version pinned to 3.8.0 or newer within 3.x for V3 status.descriptor." -}}
  {{- end -}}
  {{- if not $doguOp.disabled -}}
    {{- $version := $doguOp.version | default "latest" -}}
    {{- if or (eq $version "latest") (le ((semver $version).Compare (semver "3.40.1")) 0) -}}
      {{- fail "k8tz requires components.k8s-dogu-operator.version pinned to a build with timezoneProbe and the V3 dogu-pod annotation. Releases through 3.40.1 lack both." -}}
    {{- end -}}
    {{- if and $doguOp.deployNamespace (ne $doguOp.deployNamespace .Release.Namespace) -}}
      {{- fail "With k8tz enabled, deploy the Dogu Operator in the Core release namespace." -}}
    {{- end -}}
  {{- end -}}
  {{- if and $doguOp.valuesConfigRef (not (hasKey $global "timezone")) (not .Values.global.timezone) -}}
    {{- fail "Dogu Operator uses valuesConfigRef; set global.timezone to the current instance timezone before enabling k8tz." -}}
  {{- end -}}
  {{- $image := include "ecosystem-core.kubectlImage" . -}}
  {{- $checksum := .Files.Get "files/probe.sh" | trim | sha256sum -}}
  {{- $_ := set $values "timezoneProbe" (dict "configMap" (include "k8tz.probeName" .) "image" $image "sha256" $checksum) -}}
{{- end -}}
{{- if $timezone -}}
  {{- if and (hasKey $global "timezone") (ne ($global.timezone | default "UTC") $timezone) -}}
    {{- fail "Move the existing Dogu Operator timezone override to global.timezone and remove the conflicting override." -}}
  {{- end -}}
  {{- $_ := set $doguOp "valuesObject" (mergeOverwrite $values (dict "global" (dict "timezone" $timezone))) -}}
{{- end -}}
{{- if index .Values "use-lop-idp" -}}
  {{- $_authReg := set (index $comps "k8s-auth-registration-crd") "disabled" false -}}
  {{- $_lopidp := set (index $comps "lop-idp") "disabled" false -}}
  {{- $_postfix := set (index $comps "postfix") "disabled" false -}}

  {{- $doguOpPatch := dict "controllerManager" (dict "env" (dict "authRegistrationEnabled" true "disablePostfixDependencyCheck" true)) -}}
  {{- $_doguOp := set $doguOp "valuesObject" (mergeOverwrite $values $doguOpPatch) -}}

  {{- $bpOp := index $comps "k8s-blueprint-operator" -}}
  {{- $bpOpPatch := dict "manager" (dict "env" (dict "authRegistrationEnabled" true "disablePostfixDependencyCheck" true)) -}}
  {{- $_bpOp := set $bpOp "valuesObject" (mergeOverwrite (index $bpOp "valuesObject" | default dict) $bpOpPatch) -}}

  {{- $svcDisc := index $comps "k8s-service-discovery" -}}
  {{- $svcDiscPatch := dict "exposition" (dict "discoverExpositionCR" true) -}}
  {{- $_svcDisc := set $svcDisc "valuesObject" (mergeOverwrite (index $svcDisc "valuesObject" | default dict) $svcDiscPatch) -}}
{{- end -}}
{{- $comps | toYaml -}}
{{- end -}}


{{/* Renders a single Component CR from a map entry (name + component spec) */}}
{{- define "ecosystem-core.renderComponent" -}}
{{- $name := .name -}}
{{- $c := .component -}}
{{- if not $c.disabled }}
apiVersion: k8s.cloudogu.com/v1
kind: Component
metadata:
  name: {{ $c.name | default $name }}
  {{- if and (eq $name "k8s-dogu-operator") .root.Subcharts.k8tz (include "k8tz.enabled" .root.Subcharts.k8tz) }}
  annotations:
    argocd.argoproj.io/sync-wave: "1"
  {{- end }}
spec:
  name: {{ $c.name | default $name }}
  namespace: {{ $c.helmNamespace | default "k8s" }}
  version: {{ (ternary "" $c.version (eq $c.version "latest")) | quote }}
  {{- if $c.deployNamespace }}
  deployNamespace: {{ $c.deployNamespace }}
  {{- end }}
  {{- if $c.valuesConfigRef }}
  valuesConfigRef:
    name: {{ $c.valuesConfigRef.name }}
    key: {{ $c.valuesConfigRef.key }}
  {{- end }}
  {{- if $c.mainLogLevel }}
  mappedValues:
    mainLogLevel: {{ $c.mainLogLevel }}
  {{- end }}
  {{- with $c.valuesObject }}
  valuesYamlOverwrite: |-
  {{- toYaml $c.valuesObject | nindent 4 -}}
  {{- end }}
{{- end }}
{{- end }}

{{/* Renders all Component CRs from a map[string]component */}}
{{- define "ecosystem-core.renderComponentsMap" -}}
{{- $m := .map -}}
{{- $root := .root -}}
{{- range $n, $comp := $m }}
  {{- if eq $n "k8s-service-discovery" }}
    {{ include "ecosystem-core.renderServiceDiscovery" (dict "name" $n "component" $comp "root" $root) }}
  {{- else }}
    {{ include "ecosystem-core.renderComponent" (dict "name" $n "component" $comp "root" $root) }}
  {{- end }}
---
{{- end }}
{{- end }}

{{/* Renders Component CR for k8s-service-discovery by merging values from components and the loadbalancer-annotations */}}
{{- define "ecosystem-core.renderServiceDiscovery" -}}
  {{- $name := .name -}}
  {{- $comp := .component -}}
  {{- $root := .root -}}

  {{- $vals := (index $comp "valuesObject") | default dict -}}
  {{- $lbs  := (get $vals "loadBalancerService") | default dict -}}
  {{- $ann := (get $lbs "annotations") | default dict -}}
  {{- $lbAnn := index $root.Values "loadbalancer-annotations" | default dict -}}

  {{- $valsEff := $vals -}}
  {{- if and (empty $ann) (not (empty $lbAnn)) }}
    {{- $lbsEff  := merge (deepCopy $lbs)  (dict "annotations" $lbAnn) -}}
    {{- $valsEff = merge (deepCopy $vals) (dict "loadBalancerService" $lbsEff) -}}
  {{- end }}

  {{- $compEff := merge (deepCopy $comp) (dict "valuesObject" $valsEff) -}}

  {{ include "ecosystem-core.renderComponent" (dict "name" $name "component" $compEff) }}
{{- end }}
