{{/* Modified by Cloudogu: use a namespaced issuer unless an external issuer is configured. */}}
{{- define "k8tz.certificates" -}}
{{- $fqdn := printf "%s.%s.svc" (include "k8tz.serviceName" .) (include "k8tz.namespace" .) }}
{{- $issuer := printf "%s-selfsigned" (include "k8tz.fullname" .) }}
{{- if not .Values.webhook.certManager.issuerRef }}
apiVersion: cert-manager.io/v1
kind: Issuer
metadata:
  name: {{ $issuer }}
  {{- include "k8tz.certificateMetadata" . | nindent 2 }}
spec:
  selfSigned: {}
---
{{- end }}
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: {{ include "k8tz.fullname" . }}-tls
  {{- include "k8tz.certificateMetadata" . | nindent 2 }}
spec:
  secretName: {{ include "k8tz.fullname" . }}-tls
  {{- with .Values.webhook.certManager.secretTemplate }}
  secretTemplate:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  dnsNames: {{ (list $fqdn) }}
  duration: {{ .Values.webhook.certManager.duration }}
  renewBefore: {{ .Values.webhook.certManager.renewBefore }}
  issuerRef:
    {{- .Values.webhook.certManager.issuerRef | default (dict "kind" "Issuer" "name" $issuer) | toYaml | nindent 4 }}
{{- end }}

{{- define "k8tz.certificateMetadata" -}}
namespace: {{ include "k8tz.namespace" . }}
labels:
  {{- include "k8tz.labels" . | nindent 2 }}
{{- if not (include "k8tz.certificateAPIs" .) }}
annotations:
  meta.helm.sh/release-name: {{ .Release.Name | quote }}
  meta.helm.sh/release-namespace: {{ .Release.Namespace | quote }}
ownerReferences:
  - apiVersion: v1
    kind: Service
    name: {{ include "k8tz.serviceName" . }}
    uid: SERVICE_UID
{{- end }}
{{- end }}

{{- define "k8tz.certificateAPIs" -}}
{{- if and (.Capabilities.APIVersions.Has "cert-manager.io/v1/Certificate") (or .Values.webhook.certManager.issuerRef (.Capabilities.APIVersions.Has "cert-manager.io/v1/Issuer")) -}}
  true
{{- end -}}
{{- end }}
