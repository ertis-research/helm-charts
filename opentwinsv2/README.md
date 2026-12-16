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

They all share the same MLflow and MinIO, and run in the release namespace (the workloads they create can run in [another one](#running-the-machine-learning-workloads-in-another-namespace)). Bentloy requires a container registry where it can push the model images:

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

The bundled MinIO credentials are stored in the Secret `<release>-minio` (keys `root-user` and `root-password`), which this chart creates from `minio.auth.rootUser` and `minio.auth.rootPassword`. MinIO, MLflow and kMLOps read it. The default password is `password`: change it before using the platform. The stored data can be opened only with the credentials it was created with, so keep the same password when you reinstall over a kept volume.

```yaml
minio:
  auth:
    rootPassword: <password>
```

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

##### Running the machine learning workloads in another namespace

By default, everything runs in the release namespace. The workloads that the components create at runtime can run in a different one, shared by all of them: the training Jobs of kMLOps, the model Deployments and Services and the build and deletion Jobs of Bentloy, and the CronJobs and Jobs of the inference pipelines. The components themselves (MLflow, MinIO, kMLOps, Bentloy and the inference pipelines API) stay in the release namespace.

```yaml
global:
  opentwinsv2:
    machineLearning:
      workloadNamespace: <workloads-namespace>
```

Requirements:

- The namespace must already exist (`kubectl create namespace <workloads-namespace>`). The chart does not create it.
- The user installing the chart must be allowed to create Roles, RoleBindings and Secrets in it. The chart creates there the Roles and RoleBindings of kMLOps, Bentloy and the inference pipelines (their ServiceAccounts stay in the release namespace), the Secret `<release>-minio` with the MinIO credentials (or the equivalent Secret for an external MinIO given with `accessKey` and `secretKey`), and the registry Secret generated for Bentloy.
- Secrets you provide yourself are not copied: with `global.opentwinsv2.machineLearning.externalMinio.existingSecret` or `bentloy.registry.existingSecret`, a Secret with the same name and keys must also exist in the workloads namespace.
- The workloads reach MLflow and MinIO through their fully qualified names (`<release>-mlflow.<release namespace>.svc`), and the inference pipelines reach the Things service and Bentloy the same way. External MLflow, MinIO and Kafka addresses must be reachable from the workloads namespace.
- The workers of the inference pipelines use the default ServiceAccount of the workloads namespace and no image pull secrets, so their image (`opentwinsv2.inferencePipelines.worker.image`) must be public or pullable by that ServiceAccount.
- Changing it does not move existing workloads, which stay in the previous namespace and must be removed manually.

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
| `global.opentwinsv2.machineLearning.workloadNamespace` | string | `""` | Namespace where the training Jobs, model Deployments and Services, build Jobs and inference pipeline CronJobs run. Empty uses the release namespace. It must already exist. |
| `minio.auth.rootUser` | string | `"admin"` | MinIO root user, also used as access key by MLflow and kMLOps. |
| `minio.auth.rootPassword` | string | `"password"` | MinIO root password, also used as secret key by MLflow and kMLOps. Required; change it. |
| `minio.auth.existingSecret` | string | `"{{ .Release.Name }}-minio"` | Secret with the MinIO credentials, created by this chart. Do not change it. |
| `minio.auth.existingSecretUserKey` | string | `"root-user"` | Key of the Secret with the user. Do not change it. |
| `minio.auth.existingSecretPasswordKey` | string | `"root-password"` | Key of the Secret with the password. Do not change it. |
| `kmlops.workloadNamespace` | string | `'{{ include "opentwinsv2.mlWorkloadNamespace" . }}'` | Namespace of the training Jobs. Follows the global value; do not change it here. |
| `bentloy.workloadNamespace` | string | `'{{ include "opentwinsv2.mlWorkloadNamespace" . }}'` | Namespace of the models and build Jobs. Follows the global value; do not change it here. |
| `global.opentwinsv2.machineLearning.externalMlflow.trackingUri` | string | `""` | Tracking URI of an external MLflow. Requires `mlflow.enabled: false`. |
| `global.opentwinsv2.machineLearning.externalMinio.endpoint` | string | `""` | Endpoint (`host:port`) of an external MinIO. Requires `minio.enabled: false`. |
| `global.opentwinsv2.machineLearning.externalMinio.secure` | bool | `false` | Use HTTPS (`true`) or plain HTTP (`false`). |
| `global.opentwinsv2.machineLearning.externalMinio.accessKey` | string | `""` | Access key. Ignored if `existingSecret` is set. |
| `global.opentwinsv2.machineLearning.externalMinio.secretKey` | string | `""` | Secret key. Ignored if `existingSecret` is set. |
| `global.opentwinsv2.machineLearning.externalMinio.existingSecret` | string | `""` | Existing Secret with the keys `root-user` and `root-password`. With `workloadNamespace`, it must also exist there. |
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
| `bentloy.registry.existingSecret` | string | `""` | Existing registry Secret of type `kubernetes.io/dockerconfigjson`. With `workloadNamespace`, it must also exist there. |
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

By default, only **Grafana** is exposed outside the cluster, as a `NodePort` service. Every other component (orchestration, Mosquitto, Kafka UI, Ratel, Dapr Dashboard, databases and Redpanda) uses `ClusterIP` and is only reachable from inside the cluster.

Grafana is created with the default credentials `admin` / `admin`.

> [!WARNING]
> The default Grafana password is insecure. Change it in production with `grafana.adminPassword`, or better, with an existing Secret (`grafana.admin.existingSecret`). With persistence enabled, changing the password after the first start does not change the one stored in the Grafana database.

The node port is assigned by Kubernetes, so several releases can coexist in the same cluster. To find it:

```bash
kubectl get svc -n opentwinsv2 opentwinsv2-dev-grafana -o jsonpath='{.spec.ports[0].nodePort}'
```

Then open `http://<node-ip>:<node-port>`. To fix the node port, set `grafana.service.nodePort`.

To open the `ClusterIP` services temporarily from your computer, use `kubectl port-forward`:

```bash
kubectl port-forward -n opentwinsv2 svc/opentwinsv2-dev-orchestration 8080:80
kubectl port-forward -n opentwinsv2 svc/opentwinsv2-dev-mosquitto 1883:1883
kubectl port-forward -n opentwinsv2 svc/opentwinsv2-dev-kafka-ui 8081:80
kubectl port-forward -n opentwinsv2 svc/opentwinsv2-dev-dgraph-ratel 8083:80

# Only if the bundled Dapr Dashboard is enabled
kubectl port-forward -n opentwinsv2 svc/dapr-dashboard 8082:8080
```

Devices and clients outside the cluster need the orchestration service and Mosquitto to be reachable, so expose them with `NodePort`, `LoadBalancer` or an Ingress. To expose any service on every node, set its type to `NodePort`:

```yaml
opentwinsv2:
  orchestration:
    service:
      type: NodePort
      nodePort: 30080 # Optional. Empty lets Kubernetes assign one
mosquitto:
  service:
    mosquitto:
      type: NodePort
      ports:
        mqtt:
          nodePort: 30883 # Optional. Empty lets Kubernetes assign one
kafka-ui:
  service:
    type: NodePort
dgraph:
  ratel:
    service:
      type: NodePort
dapr-dashboard:
  serviceType: NodePort
```

The node ports must be free in the cluster. Check the assigned ports with `kubectl get svc -n opentwinsv2`.

#### Grafana

Grafana is configured out of the box with:

- The [Unity panel](https://github.com/ertis-research/grafana-panel-unity) plugin (`ertis-unity-panel`, version `1.0.0`) preinstalled at startup. It is unsigned, so `grafana.grafana.ini.plugins.allow_loading_unsigned_plugins` allows it.
- Persistence enabled (`1Gi`), so dashboards, data sources and users survive restarts.
- The OpenTwins v2 app plugin (`ertis-opentwinsv2-app`) is not configured yet.

To install more plugins, add entries to `grafana.plugins`. Because Helm replaces lists, the list must include the Unity panel entry too. A plugin from the Grafana catalog is written as `<id>` or `<id>@<version>`, and a plugin from a ZIP archive as `<id>@<version>@<url>`. Unsigned plugins must also be listed in `allow_loading_unsigned_plugins` (comma-separated):

```yaml
grafana:
  plugins:
    - ertis-unity-panel@1.0.0@https://github.com/ertis-research/grafana-panel-unity/releases/download/1.0.0/ertis-unity-panel.zip
    - <plugin-id>@<version>@<archive-url>
  grafana.ini:
    plugins:
      allow_loading_unsigned_plugins: ertis-unity-panel,<plugin-id>
```

#### Storage

The stateful components request these volumes by default:

| Component | Default size | Key |
|---|---|---|
| Dgraph Alpha | `10Gi` | `dgraph.alpha.persistence.size` |
| Dgraph Zero | `2Gi` | `dgraph.zero.persistence.size` |
| Redpanda | `10Gi` | `redpanda.storage.persistentVolume.size` |
| Grafana | `1Gi` | `grafana.persistence.size` |
| Mosquitto | `1Gi` | `mosquitto.persistence.data.size` |
| Apache Kafka (only with provider `kafka`) | `8Gi` | `opentwinsv2.apacheKafka.persistence.size` |
| Dapr Scheduler (only with `dapr.enabled`) | `16Gi` × 3 replicas | `dapr.dapr_scheduler.cluster.storageSize` |

The Dapr Scheduler size must be decided before the first installation: the Dapr chart keeps the size of the existing claims on upgrades. If they fill up, the Scheduler fails and the actor reminders of the OpenTwins services stop working.

With the machine learning components (`tags.machineLearning: true`), MinIO requests `8Gi` (`minio.persistence.size`) and MLflow `1Gi` (`mlflow.persistence.size`).

`helm uninstall` keeps the claims of Dgraph, Redpanda, TimescaleDB, Redis and the Dapr Scheduler, which are created by StatefulSets, and those of Grafana, MinIO and MLflow, which carry the `helm.sh/resource-policy: keep` annotation (`grafana.persistence.annotations`, `minio.persistence.annotations` and `mlflow.persistence.annotations`). A new installation with the same release name and namespace reuses them. The Mosquitto and Apache Kafka claims are deleted with the release unless you set `mosquitto.persistence.data.retain` or `opentwinsv2.apacheKafka.persistence.retain` to `true` (they are commented out in `values.yaml`). To remove kept data, delete the claims manually after uninstalling:

```bash
kubectl get pvc -n opentwinsv2
kubectl delete pvc -n opentwinsv2 <claim>
```

> [!NOTE]
> Use the same `minio.auth.rootPassword` in a new installation to open the kept MinIO data with the same credentials.

The values that control access, Grafana and storage are:

| Key | Type | Default | Description |
|---|---|---|---|
| `opentwinsv2.orchestration.service.type` | string | `"ClusterIP"` | Service type: `ClusterIP` (internal), `NodePort` (every node) or `LoadBalancer` (external load balancer). |
| `kafka-ui.service.type` | string | `"ClusterIP"` | Service type of Kafka UI. |
| `dgraph.ratel.service.type` | string | `"ClusterIP"` | Service type of Ratel. |
| `dapr-dashboard.serviceType` | string | `"ClusterIP"` | Service type of Dapr Dashboard. |
| `mosquitto.service.mosquitto.type` | string | `"ClusterIP"` | Service type of Mosquitto. |
| `grafana.service.type` | string | `"NodePort"` | Service type of Grafana: `NodePort`, `ClusterIP` or `LoadBalancer`. |
| `grafana.service.nodePort` | string | `""` | Node port of Grafana. Empty lets Kubernetes assign one. |
| `grafana.adminUser` | string | `"admin"` | Grafana administrator name. |
| `grafana.adminPassword` | string | `"admin"` | Grafana administrator password. Change it in production. |
| `grafana.plugins` | list | Unity panel `1.0.0` | Plugins installed at startup (`<id>@<version>@<url>` for ZIP archives). |
| `grafana.grafana.ini.plugins.allow_loading_unsigned_plugins` | string | `"ertis-unity-panel"` | Comma-separated ids of unsigned plugins allowed to load. |
| `grafana.persistence.enabled` | bool | `true` | Store the Grafana data in a PersistentVolumeClaim. |
| `grafana.persistence.size` | string | `"1Gi"` | Size of the Grafana claim. |
| `grafana.persistence.annotations` | object | `{helm.sh/resource-policy: keep}` | Annotations of the Grafana claim. The default keeps it on uninstall. |
| `dgraph.alpha.persistence.enabled` | bool | `true` | Store the Dgraph Alpha data in a persistent volume. |
| `dgraph.alpha.persistence.size` | string | `"10Gi"` | Size of the Dgraph Alpha claim. |
| `dgraph.zero.persistence.size` | string | `"2Gi"` | Size of the Dgraph Zero claim. |
| `redpanda.storage.persistentVolume.size` | string | `"10Gi"` | Size of the claim of each Redpanda broker. |
| `dapr.dapr_scheduler.cluster.storageSize` | string | `"16Gi"` | Size of the claim of each of the 3 Dapr Scheduler replicas. Set it before the first installation. |
| `mosquitto.persistence.data.retain` | bool | unset (commented) | Set to `true` to keep the Mosquitto claim on uninstall. Unset deletes it with the release. |
| `opentwinsv2.apacheKafka.persistence.retain` | bool | unset (commented) | Set to `true` to keep the Apache Kafka claim on uninstall. Unset deletes it with the release. |
| `minio.persistence.enabled` | bool | `true` | Store the MinIO data in a PersistentVolumeClaim. |
| `minio.persistence.size` | string | `"8Gi"` | Size of the MinIO claim. |
| `minio.persistence.annotations` | object | `{helm.sh/resource-policy: keep}` | Annotations of the MinIO claim. The default keeps it on uninstall. |
| `mlflow.persistence.enabled` | bool | `true` | Store the MLflow database in a PersistentVolumeClaim. |
| `mlflow.persistence.size` | string | `"1Gi"` | Size of the MLflow claim. |
| `mlflow.persistence.annotations` | object | `{helm.sh/resource-policy: keep}` | Annotations of the MLflow claim. The default keeps it on uninstall. |

### Uninstallation

To completely remove the deployment and all its associated Kubernetes resources:

```bash
helm uninstall opentwinsv2-dev -n opentwinsv2
```
> [!NOTE]
> The persistent volume claims are kept to prevent accidental data loss (see [Storage](#storage)). Delete them manually if you want a completely clean slate.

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
| MLflow | `mlflow` | 0.0.2 | [Link](https://github.com/ertis-research/helm-charts/tree/main/mlflow) | Optional (machine learning) |
| MinIO | `minio` | ~0.14.0 | [Link](https://artifacthub.io/packages/helm/cloudpirates-minio/minio) | Optional (machine learning) |
| kMLOps | `kmlops` | 0.0.4 | [Link](https://github.com/ertis-research/helm-charts/tree/main/kmlops) | Optional (machine learning) |
| Bentloy | `bentloy` | 0.0.3 | [Link](https://github.com/ertis-research/helm-charts/tree/main/bentloy) | Optional (machine learning) |
 
**Optional components:** `kafka-ui` and `dapr-dashboard` are observability UIs and are **not required** for the platform to run. Disable them via `kafka-ui.enabled: false` and `dapr-dashboard.enabled: false` if you don't need them. The machine learning components are installed only with `tags.machineLearning: true` (see [Machine learning components](#machine-learning-components)).
 
For the full list of configurable values, defaults, and advanced options for any dependency, consult that dependency's own repository/documentation linked above. This README does not duplicate that information, as it can change independently of this chart.
 
## 📄 License

See the repository's main `LICENSE` file for licensing terms of OpenTwins itself. Each dependency listed above retains its own license, please review them individually before deploying to a production environment.

> **A note on Redpanda:** Its Community Edition operates under the **Business Source License (BSL)** (which is free and source-available, converting to Apache 2.0 after 4 years, but restricts offering it as a commercial managed streaming service to third parties). If these terms conflict with your use case, you can use Apache Kafka or an external broker instead (see [Choosing the Kafka broker](#choosing-the-kafka-broker)).
