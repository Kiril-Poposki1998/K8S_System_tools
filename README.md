# system_tools_helm

A Helm chart that manages the deployment of system tools (cert-manager, Traefik, Istio) on Kubernetes through [Flux CD](https://fluxcd.io/).

Given a list of Helm repositories (`sources`) and tools (`tools`) in `values.yaml`, the chart renders:

- `HelmRepository` resources that register the chart repositories with Flux.
- `HelmRelease` resources that deploy/upgrade each tool in its own namespace.
- `ConfigMap` resources holding per-tool Helm values (loaded from `values/<tool>.yaml`) and referenced by each `HelmRelease` via `valuesFrom`.

## Repository layout

```text
.
├── Chart.yaml               # Helm chart metadata (system_tools_helm)
├── values.yaml              # Repositories and tools to deploy
├── values.schema.json       # JSON schema validating values.yaml
├── flux_instance.yaml       # FluxInstance definition (Flux operator)
├── templates/
│   ├── helm_repository.yaml # Renders HelmRepository from .Values.sources
│   ├── helm_release.yaml    # Renders HelmRelease from .Values.tools
│   └── values_configmaps.yaml # Renders a values ConfigMap per tool
├── values/
│   ├── cert-manager.yaml    # Helm values for cert-manager
│   └── traefik.yaml         # Helm values for Traefik
└── scripts/
    └── calc_ram.sh          # Sums memory usage (Mi) of all pods in the cluster
```

## Prerequisites

- A Kubernetes cluster.
- [Flux Operator](https://fluxcd.io/flux/installation/configuration/operator/) installed to reconcile `flux_instance.yaml`.
- Flux installed with the `source-controller`, `source-watcher`, `helm-controller`, `image-reflector-controller`, and `image-automation-controller` components (as configured in `flux_instance.yaml`).
- Helm 3 to render/install the chart.

## Flux instance

`flux_instance.yaml` defines a `FluxInstance` named `flux` in the `flux-system` namespace. It installs the Flux 2.x distribution from `ghcr.io/fluxcd`, enables the components listed above, configures network policies, and patches all Flux deployments to target Linux nodes and tolerate the `CriticalAddonsOnly` taint.

Apply it with:

```bash
kubectl apply -f flux_instance.yaml
```

## Deploying the chart

Render the manifests:

```bash
helm template system-tools . -f values.yaml
```

Install or upgrade the chart:

```bash
helm upgrade --install system-tools . -f values.yaml
```

The chart itself creates resources in `flux-system`; each tool is deployed to the namespace specified in its entry (`targetNamespace` / `storageNamespace`), and `install.createNamespace: true` ensures that namespace is created by Flux.

## Configuration

`values.yaml` must conform to `values.schema.json`.

### Sources

Each entry in `sources` creates a `HelmRepository` in `flux-system`:

```yaml
sources:
  - name: kyverno-repo
    source: https://kyverno.github.io/kyverno/
```

### Tools

Each entry in `tools` creates a `HelmRelease` in `flux-system` that installs chart `<name>` from repository `<reg>`:

```yaml
tools:
  - name: traefik
    reg: traefik-repo
    namespace: traefik
    version: "43.3.1"
    source_interval: 15m
    helm:
      interval: 1m
      timeout: 3m
```

| Field | Required | Default | Description |
| --- | --- | --- | --- |
| `name` | yes | | Chart/release name; also the name of the values entry and ConfigMap key. |
| `reg` | yes | | Name of the `HelmRepository` (from `sources`) to pull the chart from. |
| `namespace` | yes | | Target namespace for the release and its storage. |
| `version` | yes | | Chart version to deploy. |
| `source_interval` | no | `5m` | Reconciliation interval for the chart source. |
| `helm.interval` | no | `15m` | Reconciliation interval for the `HelmRelease`. |
| `helm.timeout` | no | `5m` | Timeout for install/upgrade operations. |

Currently configured tools:

- **cert-manager** (`v1.22.0`) from `cert-manager-repo` into `cert-manager`, with `cainjector` disabled.
- **traefik** (`43.3.1`) from `traefik-repo` into `traefik`, with 2 replicas, a PodDisruptionBudget (`minAvailable: 1`), and autoscaling between 2 and 10 replicas.
- **istio** `base` and `istiod` (`1.32.2`) from `istio-repo` into `istio-system`.

### Per-tool Helm values

Values for each tool are read from `values/<tool>.yaml` when the chart is rendered and embedded into a ConfigMap named `<tool>-values-cm` in `flux-system`. If no file exists for a tool, the ConfigMap contains `{}`.

To add a new tool:

1. Add its repository to `sources` in `values.yaml` (if new).
2. Add an entry for the tool to `tools` in `values.yaml`.
3. Optionally add `values/<tool>.yaml` with the chart's Helm values.
4. Install/upgrade the chart as shown above.

## Utility scripts

`scripts/calc_ram.sh` sums the memory usage (in MiB) of all running pods that report a non-zero value:

```bash
bash scripts/calc_ram.sh
```

It relies on `kubectl top pod -A` and requires metrics-server to be available in the cluster.
