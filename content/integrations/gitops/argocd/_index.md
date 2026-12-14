---
type: docs
title: "How to install the Radius plugin for Argo CD"
linkTitle: "Argo CD"
description: "Learn how to install the Radius config management plugin with a new or existing Helm installation of Argo CD"
weight: 100
aliases:
  - /integrations/argocd/
---

Radius integrates with [Argo CD](https://argo-cd.readthedocs.io/) through a [config management plugin](https://argo-cd.readthedocs.io/en/stable/operator-manual/config-management-plugins/) that compiles Bicep Application definitions stored in Git into Radius `DeploymentTemplate` resources. Argo CD syncs those resources to the cluster, and Radius deploys the Application and its infrastructure.

This guide explains how to install the Radius plugin with the `argo/argo-cd` Helm chart, either when you install Argo CD or by upgrading an existing Helm installation. For how Radius works with GitOps tools in general, see [Deploy Applications with GitOps]({{< ref "/integrations/gitops" >}}).

## What the installation adds

Each Radius release publishes an `argocd-values.yaml` Helm values file that configures Argo CD. It adds:

1. **A plugin sidecar:** A `radius-bicep` container is added to the `argocd-repo-server` Deployment. The container runs the `ghcr.io/radius-project/argocd-plugin` image, which includes the Radius CLI and Bicep, and registers the `radius-bicep` config management plugin.
1. **Health checks:** Custom health checks in the `argocd-cm` ConfigMap let Argo CD report the provisioning status of Radius `DeploymentTemplate` and `DeploymentResource` resources instead of treating them as healthy as soon as they are applied.
1. **Resource labels:** The `resource.customLabels` setting in `argocd-cm` shows the `radapp.io/resource-type` and `radapp.io/phrase` labels in the Argo CD UI.

{{% alert title="Match your Radius version" color="warning" %}}
Download `argocd-values.yaml` from the Radius release that matches the Radius control plane installed in your cluster, for example `https://github.com/radius-project/radius/releases/download/v<version>/argocd-values.yaml`. Do not use `releases/latest`; the plugin image and configuration must stay in sync with your installed Radius version. Repeat the upgrade steps with the matching values file when you upgrade Radius.
{{% /alert %}}

Run [`rad version`]({{< ref rad_version >}}) to see the installed control plane version. In the commands on this page, replace `<version>` with that version without the leading `v`, for example `0.62.0`.

## Before you begin

Before installing the plugin, verify that:

- You have access to a Kubernetes cluster, and `kubectl` is configured to use it.
- The [Radius control plane]({{< ref "/installation/control-plane" >}}) is installed in the cluster.
- [Helm](https://helm.sh/docs/intro/install/) is installed.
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

Use this option to add the plugin to Argo CD, or to update it after upgrading Radius. If Argo CD was installed with the `argo/argo-cd` Helm chart, upgrade the release with your existing values file first and the Radius values file last:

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

To pass parameters to a Bicep file, add a parameter file with the same name in the same directory, for example `app.bicepparam` next to `app.bicep`. If both `app.parameters.json` and `app.bicepparam` exist, the plugin uses `app.parameters.json`. Don't put sensitive values in parameter files. Use [Secret-backed parameters]({{< ref "/integrations/gitops/secret-parameters" >}}) instead.

After creating the Argo CD Application, sync it to deploy the Radius Application. When you push changes to `app.bicep`, Argo CD detects the new revision. Sync again to apply the changes, or enable automatic sync to deploy them automatically.
