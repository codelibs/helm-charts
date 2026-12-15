{{- define "fess.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "fess.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := include "fess.name" . }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "fess.selectorLabels" -}}
app.kubernetes.io/name: {{ include "fess.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "fess.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
{{ include "fess.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "fess.image" -}}
{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}
{{- end }}

{{- define "fess.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "fess.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "fess.searchEngineUrl" -}}
{{- if .Values.opensearch.enabled -}}
http://{{ .Values.opensearch.clusterName }}-{{ .Values.opensearch.nodeGroup }}:9200
{{- else -}}
{{- required "searchEngine.url is required when opensearch.enabled is false" .Values.searchEngine.url -}}
{{- end -}}
{{- end }}

{{/* Fails the rendering on settings that would not work or would not be safe. */}}
{{- define "fess.validate" -}}
{{- $exposed := or .Values.ingress.enabled (ne .Values.service.type "ClusterIP") }}
{{- if and $exposed (not .Values.fess.adminPassword) (not .Values.fess.existingSecret) }}
{{- fail "Set fess.adminPassword or fess.existingSecret before exposing Fess: otherwise the first visitor can log in as admin/admin" }}
{{- end }}
{{- range $key := list "adminPassword" "cipherKey" }}
{{- if not (kindIs "string" (index $.Values.fess $key)) }}
{{- fail (printf "fess.%s must be a string: quote it, or pass it with --set-string" $key) }}
{{- end }}
{{- end }}
{{- if gt (len .Values.fess.adminPassword) 72 }}
{{- fail "fess.adminPassword must be at most 72 bytes" }}
{{- end }}
{{- if and .Values.fess.cipherKey (not (has (len .Values.fess.cipherKey) (list 16 24 32))) }}
{{- fail "fess.cipherKey must be 16, 24 or 32 bytes long" }}
{{- end }}
{{- end }}

{{- define "fess.searchEngineEnv" -}}
- name: SEARCH_ENGINE_HTTP_URL
  value: {{ include "fess.searchEngineUrl" . | quote }}
{{- if not .Values.opensearch.enabled }}
{{- with .Values.searchEngine.type }}
- name: SEARCH_ENGINE_TYPE
  value: {{ . | quote }}
{{- end }}
{{- with .Values.searchEngine.username }}
- name: SEARCH_ENGINE_USERNAME
  value: {{ . | quote }}
{{- end }}
{{- if or .Values.searchEngine.password .Values.searchEngine.existingSecret }}
- name: SEARCH_ENGINE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ .Values.searchEngine.existingSecret | default (printf "%s-search-engine" (include "fess.fullname" .)) }}
      key: password
{{- end }}
{{- end }}
{{- end }}
