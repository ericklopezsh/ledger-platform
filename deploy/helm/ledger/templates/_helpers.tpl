{{/* Common labels. `app` is kept short because NetworkPolicies select on it. */}}
{{- define "ledger.labels" -}}
app.kubernetes.io/part-of: ledger
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Values.appVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
ledger.platform/environment: {{ .Values.environment }}
{{- end }}

{{/* <registry>/<repository>@<digest>. Fails the render if a digest is missing. */}}
{{- define "ledger.image" -}}
{{- $registry := required "image.registry is required" .root.Values.image.registry -}}
{{- $digest := required (printf "%s.image.digest is required (sha256:...)" .name) .image.digest -}}
{{- if not (hasPrefix "sha256:" $digest) -}}
{{- fail (printf "%s.image.digest must start with sha256:" .name) -}}
{{- end -}}
{{- printf "%s/%s@%s" $registry .image.repository $digest -}}
{{- end }}

{{- define "ledger.containerSecurity" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities:
  drop: [ALL]
{{- end }}
