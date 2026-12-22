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

{{/*
Machine learning helpers. Those used in the values of the subcharts (mlflow, kmlops and bentloy) are evaluated
from them, so they must only rely on global values and release data.
*/}}

{{/*
Namespace where the machine learning workloads (training Jobs, model Deployments and inference pipelines) run:
the configured one or the release namespace.
*/}}
{{- define "opentwinsv2.mlWorkloadNamespace" -}}
{{- .Values.global.opentwinsv2.machineLearning.workloadNamespace | default .Release.Namespace }}
{{- end }}

{{/*
Whether the machine learning workloads run in a namespace other than the release one. Empty means no.
*/}}
{{- define "opentwinsv2.mlCrossNamespace" -}}
{{- if ne (include "opentwinsv2.mlWorkloadNamespace" .) .Release.Namespace }}true{{ end }}
{{- end }}

{{/*
Host name used to reach a Service of the release from the machine learning workloads. It includes the namespace
only when the workloads run in another namespace, because short names do not resolve from there.
Usage: {{ include "opentwinsv2.mlServiceHost" (dict "name" "<service name>" "context" .) }}
*/}}
{{- define "opentwinsv2.mlServiceHost" -}}
{{- if include "opentwinsv2.mlCrossNamespace" .context }}
{{- printf "%s.%s.svc" .name .context.Release.Namespace }}
{{- else }}
{{- .name }}
{{- end }}
{{- end }}

{{/*
Tracking URI of MLflow: external if configured, bundled otherwise.
*/}}
{{- define "opentwinsv2.mlflowTrackingUri" -}}
{{- .Values.global.opentwinsv2.machineLearning.externalMlflow.trackingUri | default (printf "http://%s:5000" (include "opentwinsv2.mlServiceHost" (dict "name" (printf "%s-mlflow" .Release.Name) "context" .))) }}
{{- end }}

{{/*
MinIO endpoint (host:port, without scheme): external if configured, bundled otherwise.
*/}}
{{- define "opentwinsv2.minioEndpoint" -}}
{{- .Values.global.opentwinsv2.machineLearning.externalMinio.endpoint | default (printf "%s:9000" (include "opentwinsv2.mlServiceHost" (dict "name" (printf "%s-minio" .Release.Name) "context" .))) }}
{{- end }}

{{/*
Whether MinIO is reached over HTTPS ("true" or "false").
*/}}
{{- define "opentwinsv2.minioSecure" -}}
{{- $external := .Values.global.opentwinsv2.machineLearning.externalMinio }}
{{- if and $external.endpoint (eq (toString $external.secure) "true") -}}true{{- else -}}false{{- end -}}
{{- end }}

{{/*
MinIO URL, including the scheme.
*/}}
{{- define "opentwinsv2.minioUrl" -}}
{{- printf "%s://%s" (ternary "https" "http" (eq (include "opentwinsv2.minioSecure" .) "true")) (include "opentwinsv2.minioEndpoint" .) }}
{{- end }}

{{/*
Name of the Secret with the MinIO credentials (keys root-user and root-password).
*/}}
{{- define "opentwinsv2.minioSecretName" -}}
{{- $external := .Values.global.opentwinsv2.machineLearning.externalMinio }}
{{- if not $external.endpoint }}
{{- printf "%s-minio" .Release.Name }}
{{- else if $external.existingSecret }}
{{- $external.existingSecret }}
{{- else }}
{{- printf "%s-external-minio" .Release.Name }}
{{- end }}
{{- end }}

{{/*
Whether a machine learning component is deployed, following the Helm rules: `<component>.enabled` if it is set,
the tag otherwise. Empty means no.
Usage: {{ include "opentwinsv2.mlEnabled" (dict "name" "mlflow" "context" .) }}
*/}}
{{- define "opentwinsv2.mlEnabled" -}}
{{- $component := index .context.Values .name | default dict }}
{{- $enabled := (.context.Values.tags).machineLearning }}
{{- if hasKey $component "enabled" }}
{{- $enabled = $component.enabled }}
{{- end }}
{{- if eq (toString $enabled) "true" }}true{{ end }}
{{- end }}

{{/*
Port of the database used by the OpenTwins services: external if configured, bundled otherwise.
*/}}
{{- define "opentwinsv2.timescaledbPort" -}}
{{- if .Values.opentwinsv2.externalTimescaledb.host }}
{{- .Values.opentwinsv2.externalTimescaledb.port }}
{{- else }}
{{- .Values.timescaledb.service.port | default 5432 }}
{{- end }}
{{- end }}

{{/*
Environment variables to connect to the database as the configured user, read by the PostgreSQL client tools.
*/}}
{{- define "opentwinsv2.timescaledbAdminEnv" -}}
{{- $external := .Values.opentwinsv2.externalTimescaledb }}
- name: PGHOST
  value: {{ include "opentwinsv2.timescaledbHost" . | quote }}
{{- if $external.host }}
- name: PGPORT
  value: {{ $external.port | quote }}
- name: PGUSER
  value: {{ $external.username | quote }}
- name: PGDATABASE
  value: {{ $external.database | quote }}
- name: PGPASSWORD
  valueFrom:
    secretKeyRef:
      {{- if $external.existingSecret }}
      name: {{ $external.existingSecret | quote }}
      key: {{ $external.existingSecretPasswordKey | quote }}
      {{- else }}
      name: {{ include "opentwinsv2.fullname" . }}-postgresql-connection-string
      key: postgresql-password
      {{- end }}
{{- else }}
- name: PGPORT
  value: {{ .Values.timescaledb.service.port | quote }}
- name: PGUSER
  value: "postgres"
- name: PGDATABASE
  value: "postgres"
- name: PGPASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ .Values.timescaledb.auth.existingSecret | default (include "opentwinsv2.timescaledbHost" .) | quote }}
      key: {{ .Values.timescaledb.auth.secretKeys.adminPasswordKey | quote }}
{{- end }}
{{- end }}

{{/*
Whether the inference pipelines are deployed: `opentwinsv2.inferencePipelines.enabled` if it is set, and
together with Bentloy otherwise. Empty means no.
*/}}
{{- define "opentwinsv2.inferencePipelinesEnabled" -}}
{{- $enabled := include "opentwinsv2.mlEnabled" (dict "name" "bentloy" "context" .) }}
{{- if hasKey .Values.opentwinsv2.inferencePipelines "enabled" }}
{{- $enabled = .Values.opentwinsv2.inferencePipelines.enabled }}
{{- end }}
{{- if eq (toString $enabled) "true" }}true{{ end }}
{{- end }}

{{/*
Whether kMLOps uses a database of the OpenTwins PostgreSQL server. Empty means no.
*/}}
{{- define "opentwinsv2.kmlopsDatabase" -}}
{{- if include "opentwinsv2.mlEnabled" (dict "name" "kmlops" "context" .) }}
{{- $k := .Values.kmlops }}
{{- if and (eq $k.database.backend "postgres") (not $k.postgres.enabled) (not $k.externalPostgresql.host) }}true{{ end }}
{{- end }}
{{- end }}

{{/*
Fail with a clear message when the machine learning settings are inconsistent.
*/}}
{{- define "opentwinsv2.validateMachineLearning" -}}
{{- $ml := .Values.global.opentwinsv2.machineLearning }}
{{- $mlflow := include "opentwinsv2.mlEnabled" (dict "name" "mlflow" "context" .) }}
{{- $minio := include "opentwinsv2.mlEnabled" (dict "name" "minio" "context" .) }}
{{- $kmlops := include "opentwinsv2.mlEnabled" (dict "name" "kmlops" "context" .) }}
{{- $bentloy := include "opentwinsv2.mlEnabled" (dict "name" "bentloy" "context" .) }}
{{- $mlflowUsesMinio := and $mlflow (eq .Values.mlflow.artifacts.backend "s3") }}
{{- if and (or $mlflow $minio) (or (contains "mlflow" .Release.Name) (contains "minio" .Release.Name)) }}
{{- fail (printf "The release name '%s' must not contain 'mlflow' or 'minio' when the bundled MLflow or MinIO is deployed" .Release.Name) }}
{{- end }}
{{- if and $mlflow $ml.externalMlflow.trackingUri }}
{{- fail "Set mlflow.enabled=false when global.opentwinsv2.machineLearning.externalMlflow.trackingUri is set" }}
{{- end }}
{{- if and $minio $ml.externalMinio.endpoint }}
{{- fail "Set minio.enabled=false when global.opentwinsv2.machineLearning.externalMinio.endpoint is set" }}
{{- end }}
{{- if and (or $kmlops $bentloy) (not (or $mlflow $ml.externalMlflow.trackingUri)) }}
{{- fail "Set global.opentwinsv2.machineLearning.externalMlflow.trackingUri when MLflow is not deployed, because kMLOps and Bentloy need it" }}
{{- end }}
{{- if and (or $kmlops $mlflowUsesMinio) (not (or $minio $ml.externalMinio.endpoint)) }}
{{- fail "Set global.opentwinsv2.machineLearning.externalMinio.endpoint when MinIO is not deployed, because kMLOps and MLflow need it" }}
{{- end }}
{{- $external := $ml.externalMinio }}
{{- if contains "://" $external.endpoint }}
{{- fail "Set global.opentwinsv2.machineLearning.externalMinio.endpoint as host:port, without scheme, and use externalMinio.secure to enable HTTPS" }}
{{- end }}
{{- if and $external.endpoint (or $kmlops $mlflowUsesMinio) (not $external.existingSecret) (not (and $external.accessKey $external.secretKey)) }}
{{- fail "Set global.opentwinsv2.machineLearning.externalMinio.existingSecret, or both accessKey and secretKey" }}
{{- end }}
{{- $pipelines := include "opentwinsv2.inferencePipelinesEnabled" . }}
{{- if and $pipelines (not $bentloy) }}
{{- fail "Deploy Bentloy or set opentwinsv2.inferencePipelines.enabled=false, because the inference pipelines need Bentloy" }}
{{- end }}
{{- $kmlopsDatabase := include "opentwinsv2.kmlopsDatabase" . }}
{{- if or $kmlopsDatabase $pipelines }}
{{- if not (or .Values.timescaledb.enabled .Values.opentwinsv2.externalTimescaledb.host) }}
{{- fail "opentwinsv2.connectionString cannot be used for kMLOps and the inference pipelines: set opentwinsv2.externalTimescaledb instead" }}
{{- end }}
{{- $admin := "postgres" }}
{{- if .Values.opentwinsv2.externalTimescaledb.host }}
{{- $admin = .Values.opentwinsv2.externalTimescaledb.username }}
{{- end }}
{{- $users := list }}
{{- $databases := list }}
{{- if $kmlopsDatabase }}
{{- $users = append $users .Values.kmlops.externalPostgresql.user }}
{{- $databases = append $databases .Values.kmlops.externalPostgresql.database }}
{{- end }}
{{- if $pipelines }}
{{- $users = append $users .Values.opentwinsv2.inferencePipelines.postgresql.user }}
{{- $databases = append $databases .Values.opentwinsv2.inferencePipelines.postgresql.database }}
{{- end }}
{{- if or (has $admin $users) (has "postgres" $users) (has "" $users) (has "" $databases) }}
{{- fail "kmlops.externalPostgresql and opentwinsv2.inferencePipelines.postgresql need a database and a user of their own, other than the administrator" }}
{{- end }}
{{- if or (ne (len $databases) (len (uniq $databases))) (ne (len $users) (len (uniq $users))) }}
{{- fail "kMLOps and the inference pipelines must use different databases and users" }}
{{- end }}
{{- end }}
{{- if $mlflow }}
{{- if or .Values.mlflow.nameOverride .Values.mlflow.fullnameOverride (ne (int .Values.mlflow.service.port) 5000) }}
{{- fail "Do not set mlflow.nameOverride, mlflow.fullnameOverride or mlflow.service.port: kMLOps and Bentloy reach MLflow at <release>-mlflow:5000" }}
{{- end }}
{{- end }}
{{- if $minio }}
{{- if or .Values.minio.nameOverride .Values.minio.fullnameOverride (ne (int .Values.minio.service.port) 9000) }}
{{- fail "Do not set minio.nameOverride, minio.fullnameOverride or minio.service.port: kMLOps and MLflow reach MinIO at <release>-minio:9000" }}
{{- end }}
{{- if not .Values.minio.auth.rootPassword }}
{{- fail "Set minio.auth.rootPassword: the bundled MinIO needs a root password" }}
{{- end }}
{{- if not .Values.minio.auth.rootUser }}
{{- fail "Set minio.auth.rootUser: the bundled MinIO needs a root user" }}
{{- end }}
{{- $minioSecret := printf "%s-minio" .Release.Name }}
{{- if or (ne (tpl (toString .Values.minio.auth.existingSecret) .) $minioSecret) (ne .Values.minio.auth.existingSecretUserKey "root-user") (ne .Values.minio.auth.existingSecretPasswordKey "root-password") }}
{{- fail (printf "Do not change minio.auth.existingSecret, existingSecretUserKey or existingSecretPasswordKey: MinIO must use the Secret '%s' (keys root-user and root-password) created by this chart, which MLflow and kMLOps also read. Set the credentials with minio.auth.rootUser and minio.auth.rootPassword" $minioSecret) }}
{{- end }}
{{- end }}
{{- end }}

{{/*
In-cluster URL of the orchestration service, without trailing slash. It is the entry point of the platform.
*/}}
{{- define "opentwinsv2.orchestrationUrl" -}}
{{- printf "http://%s-orchestration.%s.svc.cluster.local:%v" (include "opentwinsv2.fullname" .) .Release.Namespace (.Values.opentwinsv2.orchestration.service.port | default 80) }}
{{- end }}

{{/*
In-cluster URL of the twins service, without trailing slash.
*/}}
{{- define "opentwinsv2.twinsUrl" -}}
{{- printf "http://%s-twins.%s.svc.cluster.local:%v" (include "opentwinsv2.fullname" .) .Release.Namespace (.Values.opentwinsv2.twins.service.port | default 80) }}
{{- end }}

{{/*
Address (host:port, without scheme) of the Dgraph Alpha HTTP endpoint: external if configured, bundled otherwise.
*/}}
{{- define "opentwinsv2.dgraphHttpAddress" -}}
{{- if .Values.opentwinsv2.externalDgraph.host }}
{{- printf "%s:%v" .Values.opentwinsv2.externalDgraph.host .Values.opentwinsv2.externalDgraph.httpPort }}
{{- else }}
{{- printf "%s-dgraph-alpha.%s.svc.cluster.local:%v" .Release.Name .Release.Namespace (.Values.dgraph.alpha.service.httpPort | default 8080) }}
{{- end }}
{{- end }}

{{/*
In-cluster URL of kMLOps, without the /api suffix and trailing slash.
*/}}
{{- define "opentwinsv2.kmlopsUrl" -}}
{{- printf "http://%s.%s.svc.cluster.local:%v" (include "kmlops.fullname" .Subcharts.kmlops) .Release.Namespace .Values.kmlops.service.port }}
{{- end }}

{{/*
In-cluster URL of the Bentloy gateway, without trailing slash.
*/}}
{{- define "opentwinsv2.bentloyUrl" -}}
{{- printf "http://%s.%s.svc.cluster.local:%v" (include "bentloy.gatewayName" .Subcharts.bentloy) .Release.Namespace .Values.bentloy.service.port }}
{{- end }}

{{/*
In-cluster URL of the inference pipelines API, without trailing slash.
*/}}
{{- define "opentwinsv2.inferencePipelinesUrl" -}}
{{- printf "http://%s-inference-pipelines.%s.svc.cluster.local:%v" (include "opentwinsv2.fullname" .) .Release.Namespace .Values.opentwinsv2.inferencePipelines.service.port }}
{{- end }}

{{/*
Whether the temporary patches that need TimescaleDB can run: bundled or external TimescaleDB. Empty means no.
*/}}
{{- define "opentwinsv2.hasTimescaledb" -}}
{{- if or .Values.timescaledb.enabled .Values.opentwinsv2.externalTimescaledb.host }}true{{ end }}
{{- end }}
