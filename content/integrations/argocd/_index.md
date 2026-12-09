---
type: docs
title: "How to install the Radius plugin for Argo CD"
linkTitle: "Deploy Applications with Argo CD"
description: "Learn how to install the Radius config management plugin in a new or existing Argo CD installation"
weight: 150
---

Radius integrates with [Argo CD](https://argo-cd.readthedocs.io/) through a [config management plugin](https://argo-cd.readthedocs.io/en/stable/operator-manual/config-management-plugins/) that compiles Bicep Application definitions stored in Git into Radius `DeploymentTemplate` resources. Argo CD syncs those resources to the cluster, and Radius deploys the Application and its infrastructure.

This guide explains how to install the Radius plugin in a new Argo CD installation or add it to an existing one.

## What the installation adds

Each Radius release publishes the files needed to configure Argo CD. They add:

1. **A plugin sidecar:** A `radius-bicep` container is added to the `argocd-repo-server` Deployment. The container runs the `ghcr.io/radius-project/argocd-plugin` image, which includes the Radius CLI and Bicep, and registers the `radius-bicep` config management plugin.
1. **Health checks:** Custom health checks in the `argocd-cm` ConfigMap let Argo CD report the provisioning status of Radius `DeploymentTemplate` and `DeploymentResource` resources instead of treating them as healthy as soon as they are applied.
1. **Resource labels:** The `resource.customLabels` setting in `argocd-cm` shows the `radapp.io/resource-type` and `radapp.io/phrase` labels in the Argo CD UI.

The release assets are:

| Asset | Use when |
| --- | --- |
| `argocd-values.yaml` | Argo CD is installed, or will be installed, with the `argo/argo-cd` Helm chart. |
| `argocd-repo-server-patch.yaml` | Argo CD is installed with manifests or Kustomize. Strategic merge patch for the `argocd-repo-server` Deployment. |
| `argocd-cm-patch.yaml` | Argo CD is installed with manifests or Kustomize. Strategic merge patch for the `argocd-cm` ConfigMap. |

{{% alert title="Match your Radius version" color="warning" %}}
Download the assets from the Radius release that matches the Radius control plane installed in your cluster, for example `https://github.com/radius-project/radius/releases/download/v<version>/argocd-values.yaml`. Do not use `releases/latest`; the plugin image and configuration must stay in sync with your installed Radius version. Repeat these steps with the matching release assets when you upgrade Radius.
{{% /alert %}}

Run [`rad version`]({{< ref rad_version >}}) to see the installed control plane version. In the commands on this page, replace `<version>` with that version without the leading `v`, for example `0.62.0`.

## Before you begin

Before installing the plugin, verify that:

- You have access to a Kubernetes cluster, and `kubectl` is configured to use it.
- The [Radius control plane]({{< ref "/installation/control-plane" >}}) is installed in the cluster.
- [Helm](https://helm.sh/docs/intro/install/) is installed if you install or manage Argo CD with Helm.
- You have permission to modify Argo CD in the `argocd` namespace. If Argo CD runs in another namespace, replace `argocd` in the commands on this page.

## Option 1: Install Argo CD with the Radius plugin

Use this option when Argo CD is not yet installed in the cluster. Add the Argo CD Helm repository, then install Argo CD with the Radius values file:

```bash
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update

helm upgrade --install argocd argo/argo-cd \
  --namespace argocd \
  --create-namespace \
  -f https://github.com/radius-project/radius/releases/download/v<version>/argocd-values.yaml
```

Continue to [Verify the installation](#verify-the-installation).

## Option 2: Add the Radius plugin to an existing Argo CD installation

Choose the steps that match how Argo CD was installed.

### Argo CD installed with the Helm chart

If Argo CD was installed with the `argo/argo-cd` Helm chart, upgrade the release with your existing values file first and the Radius values file last:

```bash
helm upgrade argocd argo/argo-cd \
  --namespace argocd \
  -f <your-values.yaml> \
  -f https://github.com/radius-project/radius/releases/download/v<version>/argocd-values.yaml
```

When the same key appears in more than one values file, Helm uses the value from the last file. Before upgrading, download `argocd-values.yaml` and compare it with your values:

- **Lists are replaced, not merged.** If your values already define `repoServer.extraContainers` or `repoServer.volumes`, the Radius file replaces those lists. Copy the Radius entries into the corresponding lists in your own values file so that both your entries and the Radius entries are present.
- **`configs.cm."resource.customLabels"` is a single comma-separated string.** If your values already set it, append the Radius labels (`radapp.io/resource-type,radapp.io/phrase`) to your existing value instead of letting one replace the other.

After merging, you can pass only your updated values file to `helm upgrade`.

### Argo CD installed with manifests or Kustomize

If Argo CD was installed from the upstream manifests or with Kustomize, download the patch files from the Radius release:

```bash
curl -LO https://github.com/radius-project/radius/releases/download/v<version>/argocd-repo-server-patch.yaml
curl -LO https://github.com/radius-project/radius/releases/download/v<version>/argocd-cm-patch.yaml
```

Apply the patches to the running installation:

```bash
kubectl -n argocd patch deployment argocd-repo-server --patch-file argocd-repo-server-patch.yaml
kubectl -n argocd patch configmap argocd-cm --patch-file argocd-cm-patch.yaml
```

Both files are strategic merge patches, so they add the plugin sidecar, volumes, and settings without replacing other containers or keys. If `argocd-cm` already sets `resource.customLabels`, the patch replaces that value; append the Radius labels to your existing value instead.

If you manage Argo CD with Kustomize, add the files to your `kustomization.yaml` under `patches` so that later builds keep the plugin:

```yaml
patches:
  - path: argocd-repo-server-patch.yaml
  - path: argocd-cm-patch.yaml
```

## Verify the installation

Confirm that the `argocd-repo-server` rollout completed and that its pod includes the `radius-bicep` container:

```bash
kubectl -n argocd rollout status deployment argocd-repo-server
kubectl -n argocd get pods -l app.kubernetes.io/name=argocd-repo-server \
  -o jsonpath='{.items[*].spec.containers[*].name}'
```

The output lists `radius-bicep` alongside the `repo-server` container. If the container is missing or not ready, inspect its logs:

```bash
kubectl -n argocd logs deployment/argocd-repo-server -c radius-bicep
```

## Use a patched plugin image

Radius may publish patched plugin images that fix vulnerabilities in a release, tagged `ghcr.io/radius-project/argocd-plugin:<version>-patched.<N>`. The install files attached to a release stay pinned to the original release image, so you must update the `radius-bicep` sidecar image yourself. Look up the exact patched image reference in the release patching notes or on the `argocd-plugin` package page.

### Helm installations

Set the `radius-bicep` sidecar image in your own Argo CD values file, under the `repoServer.extraContainers` entry for `radius-bicep`, then run `helm upgrade` with that file. Don't use `--set repoServer.extraContainers[0].image=<image>`. Helm replaces the whole list item, so that command removes the other sidecar settings.

### Manifest or Kustomize installations

Update the sidecar image on the running Deployment:

```bash
kubectl -n argocd set image deployment/argocd-repo-server radius-bicep=<image>
```

If you manage Argo CD with Kustomize, also update the image in your copy of `argocd-repo-server-patch.yaml` so that a later build keeps the patched image.

## Next steps

To deploy a Radius Application, create an Argo CD `Application` whose source points to the directory containing your Bicep file and uses the `radius-bicep` plugin:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: <application-name>
  namespace: argocd
spec:
  project: default
  source:
    repoURL: <your-repo-url>
    targetRevision: main
    path: <path-to-bicep-directory>
    plugin:
      name: radius-bicep
      parameters:
        - name: resourceGroup
          string: default
  destination:
    server: https://kubernetes.default.svc
    namespace: <namespace>
```

Set `destination.namespace` to the Kubernetes namespace of the [Radius Environment]({{< ref "/management/environments" >}}) the application deploys to, that is, the namespace in the Environment's Kubernetes provider (for example, `--kubernetes-namespace dev`).

The plugin supports two parameters:

| Parameter | Required | Description |
| --- | --- | --- |
| `resourceGroup` | No | [Radius Resource Group]({{< ref "/management/groups" >}}) where the Application is deployed. Defaults to `default`. |
| `bicepFiles` | No | Ordered list of Bicep files to compile, separated by commas, spaces, or newlines. Required when the path contains more than one `.bicep` file or when the Bicep files are in nested directories. Files deploy in the listed order using Argo CD sync waves. |
