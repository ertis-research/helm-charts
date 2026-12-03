<div align="center">
  <img src="https://github.com/ertis-research/opentwins/assets/48439828/74f974ba-3804-46de-9149-2c4fe7702e93" width="130" height="130" />

  <h3>OpenTwinsv2</h3>
  <h4>Official Helm Chart Repository</h4>

</br>
<a href='https://github.com/ertis-research/opentwins/tree/v2-development' target="_blank"><img alt='GitHub' src='https://img.shields.io/badge/github-100000?style=for-the-badge&logo=GitHub&logoColor=000000&labelColor=33d9b2&color=40407a'/></a>
</div>

</br>

> [!WARNING]
> **WORK IN PROGRESS**
> 
> **OpenTwins v2 is currently under active development and is NOT ready for production or general use.** 
>
> The backend services are still being stabilized, and **the front-end has not yet been implemented**. Deploying this chart today will give you the underlying infrastructure and services, but there is **no user interface** and the platform should be considered **work in progress**. If you need a stable release, please use **OpenTwins v1** instead.
>
> Contributions, testing, and feedback on the current v2 services are welcome, but expectations should be set accordingly.

---

## 📖 Overview

This Helm chart deploys the full stack for **OpenTwinsv2**, orchestrating all the components required to build, run, and monitor scalable composite digital twins.

## ⚙️ Prerequisites

Before you begin, ensure you have the following prerequisites installed and configured:

*   Kubernetes
*   Helm
*   Sufficient cluster resources to run multiple database and messaging services.

## 🚀 Installation

*Reminder: This chart is intended for development and testing purposes only.*

To install the chart with the release name `opentwinsv2-dev` into a dedicated namespace:

```bash
# 1. Add the ERTIS helm repository
helm repo add ertis https://ertis-research.github.io/helm-charts/
helm repo update

# 2. Install the chart
helm upgrade --install opentwinsv2-dev ertis/opentwinsv2 -n opentwinsv2
```

#### Clusters with Dapr already installed

Dapr is a cluster-wide control plane and must be installed only once per cluster. If your cluster already runs Dapr (for example, a `dapr` release in the `dapr-system` namespace), disable the bundled Dapr and Dapr Dashboard so that OpenTwinsv2 uses the existing installation:

```bash
helm upgrade --install opentwinsv2-dev ertis/opentwinsv2 -n opentwinsv2 \
  --set dapr.enabled=false \
  --set dapr-dashboard.enabled=false
```

Otherwise the installation fails because the Dapr CRDs already exist and are managed by the running Dapr operator, with an error similar to:

```text
Error: failed to install CRD crds/subscription.yaml: conflict occurred while applying object /subscriptions.dapr.io ... conflict with "operator"
```

> [!NOTE]
> The existing Dapr control plane should be a version compatible with the one bundled in this chart (see the [Dependencies](#-dependencies) table). If it is older, upgrade the existing Dapr release instead of installing a second one.

#### Several releases in the same cluster

The chart can be installed in several namespaces of the same cluster, even with the same release name. Install only one release per namespace, because some resources (such as Redpanda) have fixed names. Dapr is shared by the whole cluster, so only one release may install it: disable it in the others as described above.

#### Namespace for connections

The orchestration service creates its connections (Benthos pods with their ConfigMaps and Secrets) in the release namespace. To use another one, create it first and set `opentwinsv2.orchestration.connectionNamespace`. The chart then creates the required Role and RoleBinding in that namespace:

```bash
kubectl create namespace my-connections
helm upgrade --install opentwinsv2-dev ertis/opentwinsv2 -n opentwinsv2 --set opentwinsv2.orchestration.connectionNamespace=my-connections
```

#### Choosing the Kafka broker

`global.opentwinsv2.kafka.provider` selects the broker used by Dapr, the connections and Kafka UI:

| Provider | Description | Required values |
|---|---|---|
| `redpanda` (default) | Redpanda deployed by this chart | None |
| `kafka` | Single-node Apache Kafka deployed by this chart | `redpanda.enabled=false` |
| `external` | Existing Kafka-compatible broker, without TLS or authentication | `redpanda.enabled=false`, `global.opentwinsv2.kafka.externalBrokers` |

For example, to use an external broker:

```yaml
global:
  opentwinsv2:
    kafka:
      provider: external
      externalBrokers: <host>:<port>
redpanda:
  enabled: false
```

> [!IMPORTANT]
> Changing the provider does not migrate the stored data. Connections created before the change must be recreated.

#### Using external databases

TimescaleDB, Redis and Dgraph are deployed by default. Each one can be replaced independently by an external service by disabling the bundled one and setting its host:

```yaml
opentwinsv2:
  externalTimescaledb:
    host: <host>
    existingSecret: <secret with the password>
  externalRedis:
    host: <host>
  externalDgraph:
    host: <host>
timescaledb:
  enabled: false
redis:
  enabled: false
dgraph:
  enabled: false
```

| Service | Requirements | Authentication |
|---|---|---|
| TimescaleDB | Existing database with the `timescaledb` extension enabled | User and password |
| Redis | None | Optional user, password and TLS |
| Dgraph | Reachable without TLS | Not supported |

The chart creates the tables in the external TimescaleDB unless `opentwinsv2.externalTimescaledb.initSchema` is `false`. Passwords can be read from an existing Secret in the release namespace (`existingSecret`). See [values.yaml](values.yaml) for all the settings.

> [!IMPORTANT]
> Switching to an external service does not migrate the stored data. Do not share the same database, Redis or Dgraph between releases, because their data would be mixed.

#### Machine learning components

The machine learning components are not installed by default. Set `tags.machineLearning` to `true` to install them:

| Component | Purpose | Uses |
|---|---|---|
| MLflow | Tracks experiments and stores models | MinIO |
| MinIO | Object storage | - |
| kMLOps | Trains models | MinIO, MLflow and PostgreSQL |
| Bentloy | Serves the models registered in MLflow | MLflow, which gives it the model files |
| [Inference pipelines](https://github.com/ertis-research/opentwinsv2-inference-pipelines) | Runs models on a schedule with data from things | Bentloy, Things service, Kafka and PostgreSQL |

They all share the same MLflow and MinIO, and run in the release namespace. Bentloy requires a container registry where it can push the model images:

```yaml
tags:
  machineLearning: true
bentloy:
  registry:
    server: <registry-host>
    existingSecret: <secret of type kubernetes.io/dockerconfigjson>
```

> [!NOTE]
> - The chart does not install a registry. Use an existing one that is reachable both from the pods, which push the model images, and from the cluster nodes, which pull them.
> - It does not need to be the registry that hosts the Bentloy images. Those are public by default, so `bentloy.registry` only needs the credentials of the registry for the models, with push permission.
> - Credentials are always required: `existingSecret`, or `username` and `password`. If you replace the Bentloy images with private ones, use an `existingSecret` with the credentials of both registries.
> - Without a registry, set `bentloy.enabled: false`. Models can still be trained and stored, but not served with Bentloy. The inference pipelines are not deployed either.

> [!WARNING]
> Kaniko, which pushes the model images, only trusts the certificate authorities included in its own image. A registry certificate that is valid in browsers and other clients can still be rejected. The deployment then fails with `Registry push denied`, even if the credentials are correct, and the log of the `bentloy-build-*` pod shows `x509: certificate signed by unknown authority`. This happens, for example, with the GEANT/HARICA certificates rooted in HARICA TLS RSA Root CA 2021 and the default Kaniko image.
>
> To solve it, use one of these options:
> - Configure the registry to serve a certificate chain that leads to a CA trusted by the Kaniko image.
> - Set `bentloy.kaniko.image` and `bentloy.kaniko.tag` to a Kaniko image whose CA bundle includes the CA of the registry.
> - Set `bentloy.kaniko.skipTlsVerify: true`. Use it only on trusted networks: Kaniko sends the registry credentials without verifying the registry, so they could be intercepted.

To skip a single component, set `<component>.enabled` to `false`, for example `bentloy.enabled: false`.

kMLOps and the inference pipelines store their data in the same PostgreSQL server as OpenTwins (TimescaleDB, bundled or external). The chart creates a separate database and user for each one. With an external server, the configured user must be able to create databases and users; otherwise, create them beforehand and set `opentwinsv2.machineLearningDatabase.create: false` and `opentwinsv2.machineLearningDatabase.password`.

MLflow and MinIO can be replaced independently by external services, by disabling the bundled one and setting its address once:

```yaml
tags:
  machineLearning: true
mlflow:
  enabled: false
minio:
  enabled: false
global:
  opentwinsv2:
    machineLearning:
      externalMlflow:
        trackingUri: http://<host>:<port>
      externalMinio:
        endpoint: <host>:<port>
        secure: false # true for HTTPS
        existingSecret: <secret with the keys root-user and root-password>
```

| Service | Requirements | Authentication |
|---|---|---|
| MLflow | Artifact uploads enabled (`--serve-artifacts`). It keeps its own artifact storage | Not supported |
| MinIO | Account allowed to create buckets | `existingSecret`, or `accessKey` and `secretKey` |

The components are reachable only from inside the cluster by default. To expose them with fixed node ports:

```yaml
mlflow:
  service:
    type: NodePort
    nodePort: 30500
  extraAllowedHosts:
    - "<node>:30500" # MLflow rejects other hosts with HTTP 403
minio:
  service:
    type: NodePort
    nodePorts: # Quotes are required
      api: "30900"
      console: "30909"
kmlops:
  service:
    type: NodePort
    nodePort: 30800
bentloy:
  service:
    type: NodePort
    nodePort: 30801
```

The node ports must be free in the cluster. Leave them empty to let Kubernetes assign them. The internal ports (`service.port`) of MLflow and MinIO must not be changed.

> [!IMPORTANT]
> - MLflow has no authentication, so do not expose it publicly.
> - Switching to an external service does not migrate the stored data.
> - The inference pipelines API has no authentication either. Pipelines (CronJobs) created with it are not removed by `helm uninstall` and must be deleted manually.
> - Addresses and the worker image are copied to each pipeline when it is created. Save existing pipelines again to apply changes.
> - Models deployed by Bentloy are not removed by `helm uninstall` and must be deleted manually.
> - The release name must not contain `mlflow` or `minio` when the bundled MLflow or MinIO is deployed.

| Key | Type | Default | Description |
|---|---|---|---|
| `tags.machineLearning` | bool | `false` | Deploy MLflow, MinIO, kMLOps, Bentloy and the inference pipelines. |
| `global.opentwinsv2.machineLearning.externalMlflow.trackingUri` | string | `""` | Tracking URI of an external MLflow. Requires `mlflow.enabled: false`. |
| `global.opentwinsv2.machineLearning.externalMinio.endpoint` | string | `""` | Endpoint (`host:port`) of an external MinIO. Requires `minio.enabled: false`. |
| `global.opentwinsv2.machineLearning.externalMinio.secure` | bool | `false` | Use HTTPS (`true`) or plain HTTP (`false`). |
| `global.opentwinsv2.machineLearning.externalMinio.accessKey` | string | `""` | Access key. Ignored if `existingSecret` is set. |
| `global.opentwinsv2.machineLearning.externalMinio.secretKey` | string | `""` | Secret key. Ignored if `existingSecret` is set. |
| `global.opentwinsv2.machineLearning.externalMinio.existingSecret` | string | `""` | Existing Secret with the keys `root-user` and `root-password`. |
| `opentwinsv2.machineLearningDatabase.create` | bool | `true` | Create the databases and users of kMLOps and the inference pipelines. |
| `opentwinsv2.machineLearningDatabase.password` | string | `""` | Password of both users. Empty generates a random one. |
| `kmlops.database.backend` | string | `"postgres"` | Training store: `postgres` (OpenTwins server) or `sqlite` (file on a volume). |
| `kmlops.externalPostgresql.database` | string | `"kmlops"` | Database of kMLOps. |
| `kmlops.externalPostgresql.user` | string | `"kmlops"` | Database user of kMLOps. |
| `opentwinsv2.inferencePipelines.enabled` | bool | unset | Deploy the inference pipelines. If unset, they are deployed together with Bentloy. |
| `opentwinsv2.inferencePipelines.image.*` | object | see [values.yaml](values.yaml) | Image of the API. |
| `opentwinsv2.inferencePipelines.worker.image.*` | object | see [values.yaml](values.yaml) | Image of the worker, which must be public or pullable by the default ServiceAccount. |
| `opentwinsv2.inferencePipelines.postgresql.database` | string | `"inference_pipelines"` | Database of the pipelines. |
| `opentwinsv2.inferencePipelines.postgresql.user` | string | `"inference_pipelines"` | Database user of the pipelines. |
| `opentwinsv2.inferencePipelines.service.type` | string | `"ClusterIP"` | Service type: `ClusterIP`, `NodePort` or `LoadBalancer`. |
| `opentwinsv2.inferencePipelines.service.nodePort` | int | `""` | Node port. Empty lets Kubernetes assign one. |
| `bentloy.registry.server` | string | `""` | Registry host, without scheme. Required when Bentloy is deployed. |
| `bentloy.registry.namespace` | string | `""` | Path prefix inside the registry. |
| `bentloy.registry.username` | string | `""` | Registry user. Ignored if `existingSecret` is set. |
| `bentloy.registry.password` | string | `""` | Registry password or token. Ignored if `existingSecret` is set. |
| `bentloy.registry.existingSecret` | string | `""` | Existing registry Secret of type `kubernetes.io/dockerconfigjson`. |
| `mlflow.service.type` | string | `"ClusterIP"` | Service type: `ClusterIP` (internal), `NodePort` (every node) or `LoadBalancer` (external load balancer). |
| `mlflow.service.nodePort` | int | `""` | Node port. Empty lets Kubernetes assign one. |
| `mlflow.extraAllowedHosts` | list | `[]` | Additional `Host` headers accepted by MLflow. |
| `minio.service.type` | string | `"ClusterIP"` | Service type: `ClusterIP` (internal), `NodePort` (every node) or `LoadBalancer` (external load balancer). |
| `minio.service.nodePorts.api` | string | `""` | Node port of the API, between quotes. |
| `minio.service.nodePorts.console` | string | `""` | Node port of the web console, between quotes. |
| `kmlops.service.type` | string | `"ClusterIP"` | Service type: `ClusterIP` (internal), `NodePort` (every node) or `LoadBalancer` (external load balancer). |
| `kmlops.service.nodePort` | int | `""` | Node port. Empty lets Kubernetes assign one. |
| `bentloy.service.type` | string | `"ClusterIP"` | Service type: `ClusterIP` (internal), `NodePort` (every node) or `LoadBalancer` (external load balancer). |
| `bentloy.service.nodePort` | int | `""` | Node port. Empty lets Kubernetes assign one. |

### Accessing the platform

By default, the following services are exposed outside the cluster as `NodePort` services:

- **Orchestration**: the platform's entry point.
- **Mosquitto**: the MQTT broker that receives data from devices.
- **Kafka UI** and **Ratel** (Dgraph UI): web interfaces for inspecting the platform's data.
- **Dapr Dashboard**: web interface for inspecting Dapr (only when `dapr-dashboard.enabled` is `true`).

Their node ports are assigned by Kubernetes, so several releases can coexist in the same cluster. Every other component (databases, Redpanda, Grafana) uses `ClusterIP` and is only reachable from inside the cluster.

To find the assigned node ports:

```bash
kubectl get svc -n opentwinsv2 opentwinsv2-dev-orchestration opentwinsv2-dev-mosquitto opentwinsv2-dev-kafka-ui opentwinsv2-dev-dgraph-ratel

# Only if the bundled Dapr Dashboard is enabled
kubectl get svc -n opentwinsv2 dapr-dashboard
```

To fix a specific node port, set `opentwinsv2.orchestration.service.nodePort` or `mosquitto.service.mosquitto.ports.mqtt.nodePort`. Make sure no other Service in the cluster already uses it. To open an internal UI temporarily, use `kubectl port-forward`, for example:

```bash
kubectl port-forward -n opentwinsv2 svc/opentwinsv2-dev-grafana 3000:80
```

### Uninstallation

To completely remove the deployment and all its associated Kubernetes resources:

```bash
helm uninstall opentwinsv2-dev -n opentwinsv2
```
> [!NOTE]
> PVCs created by stateful applications are not deleted by Helm to prevent accidental data loss. You will need to delete these manually if you want a completely clean slate.

## 🛠️ Configuration

All configuration is managed through a `values.yaml` file following standard Helm conventions. The chart is highly modular, allowing you to:

- Enable or disable individual components using the `<dependency_name>.enabled` flag.
- Override any dependency's default configuration by declaring its top-level key in your custom `values.yaml`.

To deploy with your custom configuration:

```bash
helm upgrade --install opentwinsv2-dev ertis/opentwinsv2 -n opentwinsv2 -f values.yaml
```

> [!IMPORTANT]
> This chart does not document the full set of configurable values for each third-party dependency. For the complete and up-to-date list of configurable options (such as setting up custom passwords, resource limits, or persistence settings), please refer to **each dependency's official Helm chart documentation**, linked in the table below.
 
## 📦 Dependencies

This chart is a composite of several open-source subcharts. Components marked as **Essential** are required for the core platform to function properly, the rest are optional add-ons. Dgraph, Redis and TimescaleDB can be replaced by external services (see [Using external databases](#using-external-databases)).
 
| Component | Chart | Version | Repository | Status |
|---|---|---|---|---|
| Grafana | `grafana` | 13.2.4 | [Link](https://artifacthub.io/packages/helm/grafana-community/grafana/13.2.4) | Essential |
| Mosquitto (MQTT broker) | `app-template` (alias `mosquitto`) | ~5.1.0 | [Link](https://github.com/bjw-s-labs/helm-charts/tree/main/charts/other/app-template) | Essential |
| Redpanda | `redpanda` | 26.2.3 | [Link](https://artifacthub.io/packages/helm/redpanda-data/redpanda/26.2.3) | Default Kafka provider |
| Dgraph | `dgraph` | ~24.1.4 | [Link](https://artifacthub.io/packages/helm/dgraph/dgraph/24.1.4) | Essential |
| Redis | `redis` | ~0.34.32 | [Link](https://artifacthub.io/packages/helm/cloudpirates-redis/redis/0.34.32) | Essential |
| TimescaleDB | `timescaledb` | 0.13.10 | [Link](https://artifacthub.io/packages/helm/cloudpirates-timescaledb/timescaledb/0.13.10) | Essential |
| Dapr | `dapr` | 1.18.4 | [Link](https://artifacthub.io/packages/helm/dapr/dapr/1.18.4) | Essential |
| Kafka UI | `kafka-ui` | 1.6.5 | [Link](https://artifacthub.io/packages/helm/kafka-ui/kafka-ui/1.6.5) | Optional |
| Dapr Dashboard | `dapr-dashboard` | ~0.15.0 | [Link](https://artifacthub.io/packages/helm/dapr/dapr-dashboard/0.15.0) | Optional |
| MLflow | `mlflow` | 0.0.1 | [Link](https://github.com/ertis-research/helm-charts/tree/main/mlflow) | Optional (machine learning) |
| MinIO | `minio` | ~0.14.0 | [Link](https://artifacthub.io/packages/helm/cloudpirates-minio/minio) | Optional (machine learning) |
| kMLOps | `kmlops` | 0.0.3 | [Link](https://github.com/ertis-research/helm-charts/tree/main/kmlops) | Optional (machine learning) |
| Bentloy | `bentloy` | 0.0.2 | [Link](https://github.com/ertis-research/helm-charts/tree/main/bentloy) | Optional (machine learning) |
 
**Optional components:** `kafka-ui` and `dapr-dashboard` are observability UIs and are **not required** for the platform to run. Disable them via `kafka-ui.enabled: false` and `dapr-dashboard.enabled: false` if you don't need them. The machine learning components are installed only with `tags.machineLearning: true` (see [Machine learning components](#machine-learning-components)).
 
For the full list of configurable values, defaults, and advanced options for any dependency, consult that dependency's own repository/documentation linked above. This README does not duplicate that information, as it can change independently of this chart.
 
## 📄 License

See the repository's main `LICENSE` file for licensing terms of OpenTwins itself. Each dependency listed above retains its own license, please review them individually before deploying to a production environment.

> **A note on Redpanda:** Its Community Edition operates under the **Business Source License (BSL)** (which is free and source-available, converting to Apache 2.0 after 4 years, but restricts offering it as a commercial managed streaming service to third parties). If these terms conflict with your use case, you can use Apache Kafka or an external broker instead (see [Choosing the Kafka broker](#choosing-the-kafka-broker)).
