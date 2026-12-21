---
type: docs
title: "How to install the Radius control plane"
linkTitle: "Radius control plane"
description: "Learn how to install, customize, upgrade, and uninstall the Radius control plane on Kubernetes"
weight: 200
aliases:
  - /guides/installation/control-plane/
  - /guides/installation/install/
---

There are three ways to install the Radius control plane. They install the same Radius control plane; they differ in how much of the surrounding setup they automate and how much control they give you over the installation.

- **`rad install`** performs the base installation and is oriented toward platform engineers who are setting up a centralized Radius control plane for developers to connect to. `rad install` accepts `--set` flags to override individual Helm chart values (listed below). It also installs the Contour ingress controller by default; pass `--skip-contour-install` to opt out.
- **`rad initialize`** does everything `rad install` does, creates a `default` Resource Group and Environment, and configures the local workstation with a Workspace and Bicep configuration file. It is oriented toward local development, where you install Radius and build an application on the same machine.
- **`helm upgrade radius`** installs only the control plane, which registers the default Resource Types when it starts. Unlike `rad install` and `rad initialize`, it does not install Contour, and it does not create a Resource Group or Environment.

The following table summarizes the differences:

| | `rad initialize` | `rad install` | `helm upgrade radius` |
| --- | --- | --- | --- |
| Installs the control plane | Yes | Yes | Yes |
| Creates common Resource Types | Yes | Yes | Yes |
| Creates a `default` Resource Group | Yes | No | No |
| Creates a `default` Environment | Yes | No | No |
| Configures a `default` Workspace | Yes | No | No |
| Creates a `bicepconfig.json` | Yes | No | No |
| Customization | Defaults only | `--set` chart values | Full chart values, version, release name |
| Requires the Radius CLI | Yes | Yes | No |

Each method is described in detail below.

For a local k3d cluster, [disable Traefik before installing Radius with Contour]({{< ref "/installation#prepare-a-k3d-cluster" >}}).

## Using `rad initialize`

[`rad initialize`]({{< ref rad_initialize >}}) is the fastest way to get started. It installs the control plane on the current Kubernetes cluster and configures the local machine in one step:

```bash
rad initialize
```

### Customizing with `rad initialize --full`

By default, `rad initialize` uses opinionated defaults: it installs into the current Kubernetes context, creates an Environment named `default` that deploys applications into the `default` namespace, and does not configure any cloud providers.

To choose these settings yourself, run `rad initialize` with the `--full` flag:

```bash
rad initialize --full
```

In full mode, `rad initialize` interactively prompts you for all available configuration options, including:

- The Kubernetes cluster to install onto
- The Environment name
- The namespace that applications are deployed into
- Azure and AWS [cloud providers]({{< ref "/aws-and-azure/cloud-providers" >}}) and their credentials

Use `--full` when the defaults do not match your setup, for example when you want a non-default Environment or namespace, or when you need to configure cloud providers during initialization.

When [internal component authorization]({{< ref "/management/internal-authorization" >}}) runs in `Enforce` mode on an in-cluster installation, `rad initialize` and `rad initialize --full` automatically create `RoleBinding/radius-template-<hash>` in the chosen existing namespace using your Kubernetes credentials, or fail with an error naming the `ClusterRole`, `ServiceAccount`, and namespace an administrator must bind if you lack permission to create `RoleBinding`s there.

## Using `rad install`

Use [`rad install kubernetes`]({{< ref rad_install_kubernetes >}}) to install the control plane. It installs the control plane and registers the default Resource Types, but it does not create a Resource Group, an Environment, or any local files. Use [`rad initialize`](#using-rad-initialize) to also set up a default Resource Group, Environment, Recipe Pack, and Workspace. Optionally use the `--set` flag to customize the installation with [Helm chart options](#customizing-the-installation-with-helm-chart-options):

```bash
# Install Radius
rad install kubernetes

# Install Radius with tracing and a public endpoint override
rad install kubernetes --set global.zipkin.url=http://jaeger-collector.radius-monitoring.svc.cluster.local:9411/api/v2/spans,rp.publicEndpointOverride=localhost:8081
```

### Use your own root certificate authority certificate

Many enterprises leverage intermediate root certificate authorities (CAs) to enhance security and control over outgoing traffic, particularly when using a firewall or proxy. In this setup, when Radius attempts to connect to an external endpoint such as Azure or AWS, traffic may be blocked by the firewall. Optionally use `--set-file` when installing Radius to inject your root CA certificate into Radius:

```bash
rad install kubernetes --set-file global.rootCA.cert=/etc/ssl/your-root-ca.crt
```

### Enable internal component authorization

Pass `global.rbac.dryRun=true` or `global.rbac.enabled=true` (never both) to authenticate internal calls across Radius and the Deployment Engine (`bicep-de`). Both modes automatically configure `cert-manager` v1.20.0+ and enable internal authentication on `ucp`, `applications-rp`, `dynamic-rp`, `controller`, and `bicep-de`:

```bash
# Audit internal component authorization without blocking requests (DryRun)
rad install kubernetes --set global.rbac.dryRun=true

# Enforce internal component authorization and per-Environment identities (Enforce)
rad install kubernetes --set global.rbac.enabled=true
```

See [How to configure internal component authorization]({{< ref "/management/internal-authorization" >}}) for certificate options, switching between modes, preparing Environment namespaces and `RoleBinding`s, and the [External TLS operator contract]({{< ref "/management/internal-authorization/external-tls" >}}).

## Using Helm

For full control over the installation, install Radius directly with Helm. The Radius chart is published as an [OCI artifact](https://helm.sh/docs/topics/registries/) to GitHub Container Registry (GHCR), so there is no Helm repository to add.

Install the chart directly from its OCI registry:

```bash
helm upgrade radius oci://ghcr.io/radius-project/helm-chart/radius --install --create-namespace --namespace radius-system --version {{< param chart_version >}} --wait --timeout 15m0s
```

To install a different version, change the `--version` flag. Inspect the chart before installing with:

```bash
helm show chart oci://ghcr.io/radius-project/helm-chart/radius --version {{< param chart_version >}}
```

## Customizing the installation with Helm chart options

Whether you install with `rad install kubernetes --set` or with Helm directly, the following chart options are available:

| Name | Default | Description |
| --- | --- | --- |
| `global.zipkin.url` | | Zipkin collector URL. If not specified, tracing is disabled. |
| `global.prometheus.enabled` | `true` | Enables Prometheus metrics. Defaults to `true`. |
| `global.prometheus.path` | `"/metrics"` | Metrics endpoint. |
| `global.prometheus.port` | `9090` | Metrics port. |
| `global.rootCA.cert` | | Root CA certificate injected into Radius containers. Use `--set-file global.rootCA.cert=[cert file]`. |
| `global.rbac.dryRun` | `false` | Enables internal component authorization in `DryRun` mode across Radius and `bicep-de`. Cannot be combined with `global.rbac.enabled=true`. |
| `global.rbac.enabled` | `false` | Enables internal component authorization in `Enforce` mode across Radius and `bicep-de`. Cannot be combined with `global.rbac.dryRun=true`. |
| `global.imageRegistry` | `""` (uses `ghcr.io/radius-project`) | Container image registry override for all Radius control-plane components (required instead of per-component overrides on `ucp`, `rp`, `dynamicrp`, and `controller` when `DryRun` or `Enforce` is enabled). |
| `global.imageTag` | `""` (uses the chart's `appVersion`) | Container image tag override for all Radius control-plane components. |
| `rp.image` | `applications-rp` | Location of the Radius resource provider (RP) image (`Off` mode only). |
| `rp.tag` | `global.imageTag`, then the chart's `appVersion` | Tag of the Radius resource provider (RP) image (`Off` mode only). |
| `rp.publicEndpointOverride` | `""` | Public endpoint of the Kubernetes cluster. Overrides automatic public endpoint detection. |
| `de.image` | `deployment-engine` | Location of the Bicep deployment engine (DE) image. In `DryRun` and `Enforce`, custom DE images emit an unverified-pairing warning and must support internal auth protocol v1. |
| `de.tag` | `global.imageTag`, then the chart's `appVersion` | Tag of the Bicep deployment engine (DE) image. |
| `ucp.image` | `ucpd` | Location of the universal control plane (UCP) image (`Off` mode only). |
| `ucp.tag` | `global.imageTag`, then the chart's `appVersion` | Tag of the universal control plane (UCP) image (`Off` mode only). |

## Next steps

Once the Radius control plane has been installed, Radius can deploy applications to the Kubernetes cluster. To deploy AWS or Azure resources, configure cloud credentials, an Environment, and Recipe Packs.

{{< button text="Next step: Configure AWS and Azure deployments" page="aws-and-azure" >}}
