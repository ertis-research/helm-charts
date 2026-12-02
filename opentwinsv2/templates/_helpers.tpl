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
Create the name of the service account to use
*/}}
{{- define "opentwinsv2.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "opentwinsv2.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
