---
type: docs
title: "How to set up developer workstations"
linkTitle: "Developer workstations"
description: "Learn how to set up a developer workstation for creating and deploying applications"
weight: 500
aliases:
  - /guides/installation/dev-workstation/
  - /guides/installation/vscode/
  - /guides/installation/vscode/overview/
  - /guides/installation/bicepconfig/
  - /guides/installation/dev-workstation#configure-bicepconfigjson/
---

Setting up a developer workstation is very similar to [installing Radius]({{< ref "/installation" >}}) for the first time. The main difference is that Radius is already running in the Kubernetes cluster, so instead of installing the control plane, you point your workstation at the existing installation. This guide walks through setting up a workstation for authoring and deploying Radius applications, and how a platform team can prepare their developers' workstations at scale.

## Install the Radius CLI

The [Radius CLI]({{< ref "/installation/cli" >}}) (`rad`) is the primary tool for deploying and managing Radius applications.

For Radius 0.63, install the CLI and [check its Bicep compiler version]({{< ref "/installation/cli#bicep-compatibility-for-ghcr" >}}) before restoring extensions from GitHub Container Registry (GHCR).

{{< read file="/shared-content/installation/rad-cli/install-rad-cli.md" >}}

For more detail, including how to change the installation directory, see [Install the Radius CLI]({{< ref "/installation/cli#install-the-radius-cli" >}}).

## Connect to your Radius installation

The `rad` CLI talks to Radius through your current `kubectl` context, so make sure [`kubectl`](https://kubernetes.io/docs/tasks/tools/) is installed and its current context points at the Kubernetes cluster where Radius is installed:

```bash
kubectl config current-context
```

From your application's directory, install Radius:

```bash
rad initialize
```

Because Radius is already installed in the cluster, `rad initialize` does not install the control plane again. Instead, it:

- Creates a Radius Workspace that points the `rad` CLI at your existing Radius installation.
- Writes a `bicepconfig.json` into the current directory if one does not already exist.

Select `Yes` when prompted to set up the application in the current directory.

## Distribute Bicep extensions to developers

When you install Radius, via `rad install` or `rad initialize`, a set of out-of-the-box Resource Types are created along with a Bicep extension for each Resource Type. If additional Resource Types have been created in the Radius control plane, a new Bicep extension for those Resource Types must be created and distributed to each developer workstation so that everyone is using the same set of Resource Types.

[`rad bicep publish-extension`]({{< ref rad_bicep_publish-extension >}}) compiles your team's Resource Types into a custom Bicep extension. The examples below publish it to a private Azure Container Registry (ACR) or write it to a local file. You do not need to publish the public Radius or AWS extensions.

{{< tabs "Azure Container Registry" "Local file" >}}

{{% codetab %}}
Publish the extension to an ACR. You must be logged in to the registry (for example, with `docker login`) and have permission to push:

```bash
rad bicep publish-extension \
  --from-file ./mycompany-radius-resources.yaml \
  --target br:mycompany.azurecr.io/radius-resources:v1
```

{{% /codetab %}}

{{% codetab %}}
Publish the extension to a local file for testing or for distributing alongside your application:

```bash
rad bicep publish-extension \
  --from-file ./mycompany-radius-resources.yaml \
  --target ./mycompany-radius-resources.tgz
```

{{% /codetab %}}

{{< /tabs >}}

Once the extension is published, each developer references it from their `bicepconfig.json` as described in [Add custom resource types to bicepconfig.json](#configure-bicepconfigjson).

## Add custom resource types to bicepconfig.json {#configure-bicepconfigjson}

`rad initialize` generates a `bicepconfig.json` that includes the **`radius`** extension, which configures the Bicep extension for all out-of-the-box Resource Types. Existing files are not overwritten. Bicep resolves this file from the same directory as your Bicep files, or the nearest parent directory.

### Released Radius 0.63

When upgrading an application to Radius 0.63, update its `bicepconfig.json` to use the public GHCR references and enable OCI. Include `aws` if your application uses AWS resource types. Keep your other extensions and settings.

```json
{
  "experimentalFeaturesEnabled": {
    "ociEnabled": true
  },
  "extensions": {
    "radius": "br:ghcr.io/radius-project/bicep-types-radius:0.63",
    "aws": "br:ghcr.io/radius-project/bicep-types-aws:0.63"
  }
}
```

Enable `experimentalFeaturesEnabled.ociEnabled` in each application or sample configuration that references GHCR. A nearer `bicepconfig.json` takes precedence over a parent configuration.

### Extension tags and digests {#development-and-future-ghcr-releases}

The `0.63` channel tag advances to the newest approved stable release in that minor line. Use a full `major.minor.patch` tag to select a specific release. CI publishes full stable versions only once; the registry does not prevent overwrites.

For a release candidate, use the full prerelease version exactly as published, preserving `rc.N` or `rcN` spelling. Do not substitute a stable channel, `latest`, or `edge` when the selected release artifact is unavailable.

For development builds, use `edge`. GHCR `latest` selects the newest approved stable release, unlike the legacy ACR `latest` development tag. These tag meanings apply to both the Radius and AWS extension packages.

To pin exact content instead of a tag, use `br:ghcr.io/radius-project/bicep-types-radius@sha256:<manifest-digest>` (or the same syntax with `bicep-types-aws`). Use the manifest's 64-character lowercase hexadecimal digest, not a Git commit SHA. Digest pinning does not prevent deletion of the package content.

### Released Radius 0.62

If your application remains on Radius 0.62, keep its ACR references. Include `aws` only if you use AWS resource types.

```json
{
  "extensions": {
    "radius": "br:biceptypes.azurecr.io/radius:0.62",
    "aws": "br:biceptypes.azurecr.io/aws:0.62"
  }
}
```

### Add a team extension

To use Resource Types that your team has [published as a Bicep extension](#distribute-bicep-extensions-to-developers), add the registry reference or local file to the `extensions` map. These examples use Radius 0.63:

{{< tabs "Azure Container Registry" "Local file" >}}

{{% codetab %}}

```json
{
  "experimentalFeaturesEnabled": {
    "ociEnabled": true
  },
  "extensions": {
    "radius": "br:ghcr.io/radius-project/bicep-types-radius:0.63",
    "mycompany": "br:mycompany.azurecr.io/radius-resources:v1"
  }
}
```

{{% /codetab %}}

{{% codetab %}}

```json
{
  "experimentalFeaturesEnabled": {
    "ociEnabled": true
  },
  "extensions": {
    "radius": "br:ghcr.io/radius-project/bicep-types-radius:0.63",
    "mycompany": "./mycompany-radius-resources.tgz"
  }
}
```

{{% /codetab %}}

{{< /tabs >}}

With the extension referenced, developers can use the distributed types in their Bicep files:

```bicep
extension radius
extension mycompany
```

Sharing a common `bicepconfig.json` keeps every developer on the same extension versions.

## Set up a workstation without internet access

If your workstation can't reach the internet, get the Bicep CLI and the Radius Bicep extension from a machine that can, or from your own registry. These steps assume an admin already copied the extension to your registry, as in [Install Radius in an air-gapped cluster]({{< ref "/installation/air-gapped#step-2-copy-the-images" >}}).

### Copy the Bicep CLI

`rad` downloads the Bicep CLI from GitHub the first time it needs it. If your workstation can't reach GitHub, download it on a machine that can:

```bash
rad bicep download
```

Then copy `~/.rad/bin/bicep` to the same path on your workstation. Both machines must have the same OS and CPU type.

### Save the Radius extension as a local file

Bicep needs the Radius extension to read your Bicep files. Save it as a local file so Bicep doesn't need to reach any registry. Set `MIRROR` to your registry host and `RADIUS_CHANNEL` to your Radius version, for example `0.63`. If your registry needs a password, run `oras login "$MIRROR"` first.

```bash
mkdir -p radius && cd radius
oras pull "$MIRROR/radius-project/bicep-types-radius:$RADIUS_CHANNEL"    # writes types.tgz
COPYFILE_DISABLE=1 tar -czf radius.tgz types.tgz && rm types.tgz
cat > bicepconfig.json <<EOF
{
  "extensions": {
    "radius": "./radius.tgz"
  }
}
EOF
```

Keep your Bicep files in this folder, or in folders under it, so Bicep finds `bicepconfig.json`.

### Use the extension from your registry instead

You can also point `bicepconfig.json` at your registry, for example `"radius": "br:registry.example.com/radius-project/bicep-types-radius:0.63"`. Bicep only reads extensions from registries it trusts, and shows error `BCP446` for others. Trust your registry first:

```bash
export BICEP_TRUSTED_REGISTRIES=$MIRROR
```

## Install the Bicep extension for VS Code

Radius applications are authored in [Bicep](https://learn.microsoft.com/azure/azure-resource-manager/bicep/overview). Visual Studio Code offers the best authoring experience, providing formatting, IntelliSense, and validation for Bicep templates and Radius resource types.

To install the Bicep extension, refer to their [installation documentation](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/install#visual-studio-code-and-bicep-extension).

Editor validation also requires Bicep tooling with generic OCI support (v0.45.6 or later).

## Create Kubernetes users and roles

Radius runs on Kubernetes, so access to a Radius installation is governed by Kubernetes [role-based access control (RBAC)](https://kubernetes.io/docs/reference/access-authn-authz/rbac/). Platform engineers need the `cluster-admin` role to [install and upgrade Radius]({{< ref "/installation/control-plane" >}}), because those operations create cluster-scoped resources. Developers only need access to the Radius API.

The following example `ClusterRole` grants minimal access to the Radius API (`api.ucp.dev`):

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: aggregator-cluster-role
rules:
- apiGroups: ["api.ucp.dev"]
  resources: ["*"]
  verbs: ["*"]
```

Bind this `ClusterRole` to each developer's user account with a `ClusterRoleBinding` so they can access the Radius API.
