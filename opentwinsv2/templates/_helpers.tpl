{{/*
Expand the name of the chart.
*/}}
{{- define "opentwinsv2.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "opentwinsv2.fullname" -}}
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
{{- define "opentwinsv2.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "opentwinsv2.labels" -}}
helm.sh/chart: {{ include "opentwinsv2.chart" . }}
{{ include "opentwinsv2.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "opentwinsv2.selectorLabels" -}}
app.kubernetes.io/name: {{ include "opentwinsv2.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Namespace where the orchestration service runs the connections. Defaults to the release namespace.
*/}}
{{- define "opentwinsv2.connectionNamespace" -}}
{{- .Values.opentwinsv2.orchestration.connectionNamespace | default .Release.Namespace }}
{{- end }}

{{/*
Name of the connections Role and RoleBinding. It includes the release namespace so that several
releases can share the same connection namespace.
*/}}
{{- define "opentwinsv2.connectionsRoleName" -}}
{{- printf "%s-%s-connections" .Release.Namespace (include "opentwinsv2.fullname" .) }}
{{- end }}

{{/*
Comma-separated list of Kafka brokers. It is also evaluated from the kafka-ui subchart, so it must
only rely on global values and release data (redpanda values are not available there).
*/}}
{{- define "opentwinsv2.kafkaBrokers" -}}
{{- $kafka := .Values.global.opentwinsv2.kafka }}
{{- if eq $kafka.provider "external" }}
{{- $kafka.externalBrokers }}
{{- else if eq $kafka.provider "kafka" }}
{{- printf "opentwinsv2-kafka.%s.svc.cluster.local:9092" .Release.Namespace }}
{{- else }}
{{- printf "opentwinsv2-redpanda.%s.svc.cluster.local:%v" .Release.Namespace ((((.Values.redpanda).listeners).kafka).port | default 9093) }}
{{- end }}
{{- end }}

{{/*
Fail with a clear message when the Kafka settings are inconsistent.
*/}}
{{- define "opentwinsv2.validateKafka" -}}
{{- $kafka := .Values.global.opentwinsv2.kafka }}
{{- /* Redpanda is enabled unless explicitly set to false: its schema rejects the key when the subchart is enabled. */}}
{{- $redpandaEnabled := ne (toString .Values.redpanda.enabled) "false" }}
{{- if not (has $kafka.provider (list "redpanda" "kafka" "external")) }}
{{- fail "global.opentwinsv2.kafka.provider must be one of: redpanda, kafka, external" }}
{{- end }}
{{- if and (eq $kafka.provider "redpanda") (not $redpandaEnabled) }}
{{- fail "The redpanda provider requires Redpanda: remove redpanda.enabled=false. To use another Kafka, set global.opentwinsv2.kafka.provider to kafka or external" }}
{{- end }}
{{- if and (ne $kafka.provider "redpanda") $redpandaEnabled }}
{{- fail (printf "Set redpanda.enabled=false when global.opentwinsv2.kafka.provider is %s" $kafka.provider) }}
{{- end }}
{{- if and (eq $kafka.provider "external") (not $kafka.externalBrokers) }}
{{- fail "Set global.opentwinsv2.kafka.externalBrokers when global.opentwinsv2.kafka.provider is external" }}
{{- end }}
{{- end }}

{{/*
Host of the database used by the OpenTwins services: external if configured, bundled otherwise.
*/}}
{{- define "opentwinsv2.timescaledbHost" -}}
{{- if .Values.opentwinsv2.externalTimescaledb.host }}
{{- .Values.opentwinsv2.externalTimescaledb.host }}
{{- else if .Values.timescaledb.fullnameOverride }}
{{- .Values.timescaledb.fullnameOverride }}
{{- else if .Values.timescaledb.nameOverride }}
{{- printf "%s-%s" .Release.Name .Values.timescaledb.nameOverride }}
{{- else }}
{{- printf "%s-timescaledb" .Release.Name }}
{{- end }}
{{- end }}

{{/*
Connection string prefix without the password.
*/}}
{{- define "opentwinsv2.timescaledbConnectionPrefix" -}}
{{- $external := .Values.opentwinsv2.externalTimescaledb }}
{{- if $external.host }}
{{- printf "Host=%s;Port=%v;Database=%s;Username=%s;" $external.host $external.port $external.database $external.username }}
{{- else }}
{{- printf "Host=%s;Port=%v;Database=postgres;Username=postgres;" (include "opentwinsv2.timescaledbHost" .) (.Values.timescaledb.service.port | default 5432) }}
{{- end }}
{{- end }}

{{/*
Name of the user-provided Secret with the database password. Empty when there is none.
*/}}
{{- define "opentwinsv2.timescaledbExistingSecret" -}}
{{- if not .Values.opentwinsv2.connectionString }}
{{- if .Values.opentwinsv2.externalTimescaledb.host }}
{{- .Values.opentwinsv2.externalTimescaledb.existingSecret }}
{{- else }}
{{- (.Values.timescaledb.auth).existingSecret | default "" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Key of the user-provided Secret with the database password.
*/}}
{{- define "opentwinsv2.timescaledbExistingSecretKey" -}}
{{- if .Values.opentwinsv2.externalTimescaledb.host }}
{{- .Values.opentwinsv2.externalTimescaledb.existingSecretPasswordKey }}
{{- else }}
{{- .Values.timescaledb.auth.secretKeys.adminPasswordKey }}
{{- end }}
{{- end }}

{{/*
Environment variables with the PostgreSQL connection string.
*/}}
{{- define "opentwinsv2.postgresqlEnv" -}}
{{- $existingSecret := include "opentwinsv2.timescaledbExistingSecret" . }}
{{- if $existingSecret -}}
# Kubernetes replaces $(POSTGRESQL_PASSWORD) with the value of the previous variable.
- name: POSTGRESQL_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ $existingSecret | quote }}
      key: {{ include "opentwinsv2.timescaledbExistingSecretKey" . | quote }}
- name: PostgreSQL__connectionString
  value: {{ printf "%sPassword=$(POSTGRESQL_PASSWORD);" (include "opentwinsv2.timescaledbConnectionPrefix" .) | quote }}
{{- else -}}
- name: PostgreSQL__connectionString
  valueFrom:
    secretKeyRef:
      name: {{ include "opentwinsv2.fullname" . }}-postgresql-connection-string
      key: postgresql-connection-string
{{- end }}
{{- end }}

{{/*
Whether the database initialization job must run. Empty means no.
*/}}
{{- define "opentwinsv2.initTimescaledb" -}}
{{- $external := .Values.opentwinsv2.externalTimescaledb }}
{{- if or .Values.timescaledb.enabled (and $external.host $external.initSchema) }}true{{ end }}
{{- end }}

{{/*
Fail with a clear message when the settings of an external service are inconsistent.
*/}}
{{- define "opentwinsv2.validateExternalServices" -}}
{{- $ot := .Values.opentwinsv2 }}
{{- range $name, $external := dict "redis" $ot.externalRedis "dgraph" $ot.externalDgraph "timescaledb" $ot.externalTimescaledb }}
{{- $enabled := (index $.Values $name).enabled }}
{{- $key := printf "opentwinsv2.external%s.host" (title $name) }}
{{- if and $enabled $external.host }}
{{- fail (printf "Set %s.enabled=false when %s is set" $name $key) }}
{{- end }}
{{- if not (or $enabled $external.host (and (eq $name "timescaledb") $ot.connectionString)) }}
{{- fail (printf "Set %s when %s.enabled is false%s" $key $name (ternary " (or opentwinsv2.connectionString)" "" (eq $name "timescaledb"))) }}
{{- end }}
{{- end }}
{{- if and $ot.connectionString $ot.externalTimescaledb.host }}
{{- fail "Set either opentwinsv2.connectionString or opentwinsv2.externalTimescaledb.host, not both" }}
{{- end }}
{{- $db := $ot.externalTimescaledb }}
{{- if and $db.host (not $db.password) (not $db.existingSecret) }}
{{- fail "Set opentwinsv2.externalTimescaledb.password or opentwinsv2.externalTimescaledb.existingSecret" }}
{{- end }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "opentwinsv2.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "opentwinsv2.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
