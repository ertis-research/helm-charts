# bentloy

![Version: 0.0.2](https://img.shields.io/badge/Version-0.0.2-informational?style=flat-square) ![AppVersion: 0.0.1](https://img.shields.io/badge/AppVersion-0.0.1-informational?style=flat-square)

This chart deploys [Bentloy](https://github.com/ertis-research/bentloy), an API gateway and model-serving stack for Kubernetes built on [MLflow](https://mlflow.org) and [BentoML](https://www.bentoml.com). Bentloy serves the models registered in MLflow through a single gateway API (`/predict`, `/list_models`, `/deploy_model`...). Each model runs in its own model service (one Deployment and Service per model), and the container images are built asynchronously inside the cluster by a [Kaniko](https://github.com/GoogleContainerTools/kaniko) build pipeline and pushed to a container registry.

## What the chart creates

All resource names are derived from the release name, so several releases can be installed in the same namespace.

- A `Deployment` running the Bentloy gateway (1 replica, `Recreate` strategy, because the gateway keeps the state of the build and deploy operations in memory) and a `Service` exposing it (`<fullname>-gateway`, `ClusterIP`, port `8000` forwarding to the container port `3000`). Optionally an `Ingress` or a Gateway API `HTTPRoute`.
- A `ServiceAccount`, plus a `Role` and `RoleBinding` (`rbac.create`) with the minimal permissions the gateway uses in the namespace of the model workloads (the release namespace unless `workloadNamespace` is set): manage Services, Deployments and Jobs, and read pods and their logs. The model, build and deletion pods are created and removed by the Kubernetes Deployment and Job controllers.
- A `ConfigMap` with the gateway configuration.
- A `Secret` of type `kubernetes.io/dockerconfigjson` with the registry credentials, unless `registry.existingSecret` is set. It is used to pull the gateway image, by Kaniko to push the model images and by the image deletion Jobs.
- A bundled MLflow tracking server (`<release>-mlflow`, enabled by default), deployed with the [ertis/mlflow](https://github.com/ertis-research/helm-charts/tree/main/mlflow) chart as a dependency: a `Deployment`, a `Service` on port `5000` and a `PersistentVolumeClaim` holding the SQLite metadata and the local artifacts.

### Resources not managed by the chart

The gateway creates resources at runtime through the Kubernetes API. They are not part of the Helm release and **survive `helm uninstall`**:

- Model `Deployment`s and `Service`s named `<models.servicePrefix>-<model>`.
- Image build Jobs (`bentloy-build-*`) and image deletion Jobs (`bentloy-delete-img-*`).

These Jobs pull the following images at runtime:

- Kaniko, configurable with `kaniko.image` and `kaniko.tag`.
- `gcr.io/go-containerregistry/crane:debug` and `python:3.12-slim`, fixed in the application code and not configurable through this chart.

## Prerequisites

- A Kubernetes cluster and [Helm](https://helm.sh/) 4.
- The gateway and model base images available in a registry. By default they are `docker.ertis.uma.es/bentloy/model-gateway` and `docker.ertis.uma.es/bentloy/model-service-base`, with the tag set to the chart `appVersion` (`0.0.1`). Alternatively, build and push your own images with `python bentloy.py build` from the [Bentloy repository](https://github.com/ertis-research/bentloy) and set `image.*` and `modelBaseImage.*`.
- A container registry where the gateway can push the model images, and credentials with push permission.
- A default `StorageClass` when the bundled MLflow is enabled (it creates a `PersistentVolumeClaim`).
- An external MLflow tracking server when `mlflow.enabled` is `false`.
- To use the `bentloy` CLI, note that it port-forwards to `svc/bentloy-gateway`: install with the release name `bentloy` and set its `GATEWAY_PORT` to `service.port` (`8000`).

> [!WARNING]
> Kaniko, which pushes the model images, only trusts the certificate authorities included in its own image. A registry certificate that is valid in browsers and other clients can still be rejected. The deployment then fails with `Registry push denied`, even if the credentials are correct, and the log of the `bentloy-build-*` pod shows `x509: certificate signed by unknown authority`. This happens, for example, with the GEANT/HARICA certificates rooted in HARICA TLS RSA Root CA 2021 and the default Kaniko image.
>
> To solve it, use one of these options:
> - Configure the registry to serve a certificate chain that leads to a CA trusted by the Kaniko image.
> - Set `kaniko.image` and `kaniko.tag` to a Kaniko image whose CA bundle includes the CA of the registry.
> - Set `kaniko.skipTlsVerify: true`. Use it only on trusted networks: Kaniko sends the registry credentials without verifying the registry, so they could be intercepted.

## Installation

Add the ERTIS Research Helm repository and update the local index:

```bash
helm repo add ertis https://ertis-research.github.io/helm-charts/
helm repo update
```

Install the chart with the bundled MLflow and a registry Secret generated from the credentials:

```bash
helm upgrade --install bentloy ertis/bentloy -n bentloy --create-namespace \
  --set registry.server=<registry-host> \
  --set registry.username=<registry-user> \
  --set registry.password=<registry-password>
```

Use an existing `kubernetes.io/dockerconfigjson` Secret instead of passing the credentials as values:

```bash
kubectl create namespace bentloy
kubectl create secret docker-registry <registry-secret> -n bentloy \
  --docker-server=<registry-host> \
  --docker-username=<registry-user> \
  --docker-password=<registry-password>

helm upgrade --install bentloy ertis/bentloy -n bentloy \
  --set registry.server=<registry-host> \
  --set registry.existingSecret=<registry-secret>
```

Use an external MLflow server, for example the one of a kMLOps release:

```bash
helm upgrade --install bentloy ertis/bentloy -n bentloy --create-namespace \
  --set registry.server=<registry-host> \
  --set registry.existingSecret=<registry-secret> \
  --set mlflow.enabled=false \
  --set externalMlflow.trackingUri=http://<mlflow-service>.<namespace>:5000
```

A values file for a GPU cluster (no extra pip index, so CUDA wheels are used) and a registry with a self-signed certificate:

```yaml
registry:
  server: "<registry-host>"
  namespace: "<project>"
  existingSecret: "<registry-secret>"
models:
  pipExtraIndexUrl: ""
kaniko:
  skipTlsVerify: true
```

```bash
helm upgrade --install bentloy ertis/bentloy -n bentloy --create-namespace -f my-values.yaml
```

After the installation, follow the instructions printed by Helm to reach the gateway, and run the chart tests:

```bash
helm test bentloy -n bentloy
```

## Configuration notes

- `workloadNamespace`: namespace where the gateway creates the model Deployments and Services and the build and deletion Jobs (rendered with `tpl`; empty uses the release namespace). See [Running the models in another namespace](#running-the-models-in-another-namespace).
- `models.urlTemplate`: `null` or empty keeps the application default (`http://{service_name}:3000`), or `http://{service_name}.<workload namespace>.svc:3000` when `workloadNamespace` is another namespace.
- `models.pipExtraIndexUrl`: `null` keeps the application default (the PyTorch CPU wheel index), `""` disables the extra index (needed on GPU clusters), and a URL uses that index instead.
- Only one replica is supported: the gateway keeps the state of the build and deploy operations in memory.
- `podSecurityContext` and `securityContext` are empty by default because the upstream image runs as root.
- Rendering fails with an error when:
  - `registry.server` is empty.
  - `registry.existingSecret` is empty and `registry.username` or `registry.password` is missing.
  - `mlflow.enabled` is `false` and `externalMlflow.trackingUri` is empty.
  - `replicaCount` is not `1`.

### Running the models in another namespace

By default the model Deployments and Services and the build and deletion Jobs run in the release namespace. Set `workloadNamespace` to run them in another one, while the gateway and the bundled MLflow stay in the release namespace:

```bash
helm upgrade --install bentloy ertis/bentloy -n bentloy --set workloadNamespace=<models-namespace> ...
```

Requirements:

- The namespace must already exist; the chart does not create it.
- The user installing the chart must be allowed to create the Role, RoleBinding and Secret in it. The Role and RoleBinding (`rbac.create`) are created there and bound to the ServiceAccount of the release namespace.
- The registry Secret is used in the workload namespace (image pull Secret of the models and Kaniko push credentials). If the chart generates it, it is created in both namespaces. With `registry.existingSecret`, the Secret must exist in both namespaces with the same name.
- The MLflow tracking URI must be reachable from the workload namespace. The bundled MLflow is addressed as `<service>.<release namespace>.svc`; an external one must use an address that resolves from any namespace.
- When `models.urlTemplate` is empty, the chart sets `MODEL_URL_TEMPLATE` to `http://{service_name}.<workload namespace>.svc:3000` so the gateway can reach the model Services.
- Models created before changing `workloadNamespace` stay in the previous namespace and must be removed manually.

## Uninstallation

```bash
helm uninstall bentloy -n bentloy
```

This deletes the resources created by the chart, including the `PersistentVolumeClaim` of the bundled MLflow (it has no keep policy), so the MLflow metadata and the artifacts stored on that volume are lost. A claim given in `mlflow.persistence.existingClaim` is not deleted.

The resources created by the gateway at runtime are not removed. Delete the model Deployments and Services and the build and deletion Jobs manually:

```bash
kubectl delete deployment,service -n bentloy -l app=model-service
kubectl delete job -n bentloy -l app=model-image-build
kubectl delete job -n bentloy -l app=delete-image
```

The model images already pushed to the registry are not deleted either.

## Values

The documentation of every value of the bundled MLflow can be found in the [ertis/mlflow README](https://github.com/ertis-research/helm-charts/tree/main/mlflow). The table lists the values set by this chart.

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| `replicaCount` | int | `1` | Number of gateway replicas. Must be `1`: the gateway keeps the state of the build and deploy operations in memory; rendering fails otherwise. |
| `image.repository` | string | `"docker.ertis.uma.es/bentloy/model-gateway"` | Container image repository of the Bentloy gateway. |
| `image.pullPolicy` | string | `"IfNotPresent"` | Image pull policy. `IfNotPresent` pulls the image only if it is not cached on the node, `Always` pulls it on every pod start, and `Never` only uses an image already present on the node. |
| `image.tag` | string | `""` | Image tag. Leave empty to use the chart `appVersion`. |
| `modelBaseImage.repository` | string | `"docker.ertis.uma.es/bentloy/model-service-base"` | Repository of the base image from which Kaniko builds each model image. The build Jobs must be able to pull it using the registry Secret. |
| `modelBaseImage.tag` | string | `""` | Tag of the model base image. Leave empty to use the chart `appVersion`. |
| `imagePullSecrets` | list | `[]` | Additional Secrets of type `kubernetes.io/dockerconfigjson` used to pull the gateway image. Example: `[{name: my-registry-credentials}]`. They must already exist in the release namespace. The registry Secret configured in `registry` is always added to the pod. |
| `nameOverride` | string | `""` | Overrides the chart name used in resource names and the `app.kubernetes.io/name` label. |
| `fullnameOverride` | string | `""` | Fully overrides the base name of the resources created by this chart. The gateway resources are named `<name>-gateway`. |
| `registry.server` | string | `""` | Host (and optional port, without scheme) of the container registry where the model images are pushed. Required. Also the registry of the generated pull Secret. |
| `registry.namespace` | string | `""` | Optional path prefix inside the registry under which the model images are pushed (e.g. a project or organization name). Leave empty to push to the root of the registry. |
| `registry.username` | string | `""` | Registry username with permission to push images (and to delete them if you remove models). Used to generate the registry Secret; ignored when `registry.existingSecret` is set. |
| `registry.password` | string | `""` | Registry password or access token. Stored in the Secret generated by this chart; ignored when `registry.existingSecret` is set. |
| `registry.existingSecret` | string | `""` | Name of an existing `kubernetes.io/dockerconfigjson` Secret with push permissions, rendered with `tpl`. When set, `registry.username` and `registry.password` are ignored and no Secret is created. When `workloadNamespace` is another namespace, a Secret with this name must also exist there. |
| `workloadNamespace` | string | `""` | Namespace where the gateway creates the model Deployments and Services and the Kaniko build and deletion Jobs (`K8S_NAMESPACE`), rendered with `tpl`. Empty uses the release namespace. The namespace must already exist, the installing user must be able to create the Role, RoleBinding and Secret in it, and `registry.existingSecret` (if used) must exist there too. The generated registry Secret is created in both namespaces. Models created before a change stay in the old namespace and must be removed manually. |
| `kaniko.image` | string | `"gcr.io/kaniko-project/executor"` | Kaniko executor image repository used by the build Jobs created by the gateway. |
| `kaniko.tag` | string | `"v1.23.2-debug"` | Kaniko executor image tag. The default is the `-debug` variant used upstream, which includes a shell. |
| `kaniko.skipTlsVerify` | bool | `false` | Skip TLS verification when Kaniko pulls from and pushes to the registry. `false` verifies certificates using only the CA bundle of the Kaniko image, so a valid public certificate can be rejected if its root CA is not in that bundle (`x509: certificate signed by unknown authority`). `true` is needed for self-signed certificates, plain HTTP or an unrecognized CA, but Kaniko then sends the registry credentials without checking the identity of the registry. |
| `kaniko.cache` | bool | `true` | Enable the Kaniko layer cache in `<registry.server>[/<registry.namespace>]/kaniko-cache`. `true` makes builds faster but the registry stores the extra cache images; `false` builds every image from scratch. |
| `models.servicePrefix` | string | `"bentloy-model"` | Prefix of the Deployments and Services the gateway creates for each model (`<servicePrefix>-<model>`). They are created at runtime and not removed on uninstall. |
| `models.urlTemplate` | string | `null` | Template of the URL the gateway uses to reach a model Service, with the `{service_name}` placeholder. `null` or empty keeps the application default `http://{service_name}:3000`, or `http://{service_name}.<workload namespace>.svc:3000` when `workloadNamespace` is another namespace. |
| `models.pipExtraIndexUrl` | string | `null` | Extra Python package index used when installing the model dependencies. `null` keeps the application default (PyTorch CPU wheel index), `""` disables the extra index (needed on GPU clusters), and a URL uses that index. |
| `deploy.autoDeployEnabled` | bool | `true` | Enable the automatic build and deployment of models (`POST /deploy_model`). `false` disables the endpoint. |
| `deploy.buildTimeoutSec` | int | `1800` | Maximum time in seconds to wait for a model image build Job to finish. |
| `deploy.rolloutTimeoutSec` | int | `300` | Maximum time in seconds to wait for a model Deployment to become ready. |
| `externalMlflow.trackingUri` | string | `""` | Tracking URI of an external MLflow server (e.g. the MLflow of a kMLOps release), as `http://<service>:<port>`. Required when `mlflow.enabled` is `false`; ignored otherwise. Rendered with `tpl`, so a parent chart can build it from the release context, e.g. `http://{{ .Release.Name }}-mlflow:5000`. |
| `mlflow.enabled` | bool | `true` | Deploy the bundled MLflow server (`<release>-mlflow`). The gateway uses its in-cluster Service as tracking URI. If `false`, set `externalMlflow.trackingUri`. |
| `mlflow.*` | object | | Any other value of the [ertis/mlflow](https://github.com/ertis-research/helm-charts/tree/main/mlflow) chart can be set under the `mlflow` key; see its README. |
| `serviceAccount.create` | bool | `true` | Create a dedicated ServiceAccount for the gateway. It must be bound to the Role created when `rbac.create` is `true`. |
| `serviceAccount.automount` | bool | `true` | Mount the ServiceAccount API token in the pod. Must stay `true`: the gateway calls the Kubernetes API with it. |
| `serviceAccount.annotations` | object | `{}` | Annotations added to the ServiceAccount. |
| `serviceAccount.name` | string | `""` | Name of the ServiceAccount. If empty and `serviceAccount.create` is `true`, a name is generated from the release name. If `serviceAccount.create` is `false`, this existing ServiceAccount is used (or `default` if empty). |
| `rbac.create` | bool | `true` | Create a Role and RoleBinding (in the namespace of the model workloads, `workloadNamespace`, the release namespace if empty) with the minimal permissions the gateway needs: manage Services, Deployments and Jobs, and read pods and their logs. If `false`, the ServiceAccount must already have equivalent permissions. |
| `podAnnotations` | object | `{}` | Annotations added to the gateway pod. |
| `podLabels` | object | `{}` | Labels added to the gateway pod. |
| `podSecurityContext` | object | `{}` | Pod-level security context (e.g. `fsGroup`, `runAsUser`). Empty by default because the upstream image runs as root. |
| `securityContext` | object | `{}` | Container-level security context (e.g. `capabilities`, `runAsNonRoot`). Empty by default because the upstream image runs as root; `readOnlyRootFilesystem` has not been tested. |
| `service.type` | string | `"ClusterIP"` | Kubernetes Service type. `ClusterIP` exposes the gateway only inside the cluster, `NodePort` also exposes it on every node using `service.nodePort`, and `LoadBalancer` requests an external load balancer from the cloud provider. |
| `service.port` | int | `8000` | Service port. The gateway container always listens on port 3000 (target port). The bentloy CLI expects `8000`. |
| `service.nodePort` | string | `""` | Node port used when `service.type` is `NodePort` or `LoadBalancer`. Leave empty to let Kubernetes assign one. |
| `ingress.enabled` | bool | `false` | Create an Ingress for the gateway. Requires an ingress controller and at least one entry in `ingress.hosts`. |
| `ingress.className` | string | `""` | Ingress class name (e.g. `nginx`, `traefik`). Leave empty to use the cluster default class. |
| `ingress.annotations` | object | `{}` | Annotations added to the Ingress (e.g. for the ingress controller or cert-manager). |
| `ingress.hosts` | list | `[]` | Hosts and paths routed to the gateway. Each entry has `host` and a list of `paths` with `path` and `pathType` (`Prefix`, `Exact` or `ImplementationSpecific`). Example: `[{host: bentloy.example.org, paths: [{path: /, pathType: Prefix}]}]`. |
| `ingress.tls` | list | `[]` | TLS configuration. Each entry has `secretName` (an existing TLS Secret) and the list of `hosts` it covers. |
| `httpRoute.enabled` | bool | `false` | Create a Gateway API HTTPRoute for the gateway. Requires the Gateway API CRDs and an existing Gateway referenced in `httpRoute.parentRefs`. |
| `httpRoute.annotations` | object | `{}` | Annotations added to the HTTPRoute. |
| `httpRoute.parentRefs` | list | `[]` | Gateways this route is attached to. Each entry has `name` and optionally `namespace` and `sectionName`. |
| `httpRoute.hostnames` | list | `[]` | Hostnames matched by the route. Leave empty to match any hostname accepted by the Gateway. |
| `httpRoute.rules` | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | Routing rules. Each rule has a list of `matches` and optional `filters`; all rules are sent to the gateway Service. |
| `resources` | object | `{}` | CPU and memory requests and limits of the gateway container. Model builds run in separate Jobs and are not affected. Example: `{requests: {cpu: 100m, memory: 256Mi}, limits: {memory: 1Gi}}`. |
| `livenessProbe` | object | `{"httpGet":{"path":"/livez","port":"http"},"initialDelaySeconds":20,"periodSeconds":15}` | Liveness probe of the gateway container. `/livez` returns HTTP 200 while the gateway process is alive. |
| `readinessProbe` | object | `{"httpGet":{"path":"/readyz","port":"http"},"initialDelaySeconds":10,"periodSeconds":10}` | Readiness probe of the gateway container. `/readyz` returns HTTP 200 when the gateway can serve requests. |
| `extraEnv` | list | `[]` | Additional environment variables for the gateway container, as Kubernetes `EnvVar` objects (`name`/`value` or `valueFrom`). |
| `volumes` | list | `[]` | Additional volumes for the gateway pod. |
| `volumeMounts` | list | `[]` | Additional volume mounts for the gateway container. |
| `nodeSelector` | object | `{}` | Node labels used to schedule the gateway pod. |
| `tolerations` | list | `[]` | Tolerations of the gateway pod. |
| `affinity` | object | `{}` | Affinity rules of the gateway pod. |
