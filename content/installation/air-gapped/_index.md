---
type: docs
title: "How to install Radius in an air-gapped or locked-down cluster"
linkTitle: "Air-gapped install"
description: "Install Radius on a Kubernetes cluster that can only pull from your own container registry"
weight: 250
---

This guide installs Radius on a cluster that can't reach the internet. The cluster pulls everything from your own container registry, and that registry can require a username and password for every pull.

You copy everything Radius needs into your registry once, from a machine that has internet access. Then you install Radius so the cluster only pulls from your registry.

## How it works

Radius normally downloads these from the internet:

| What                   | Where it comes from                     | What you do instead                           |
|------------------------|-----------------------------------------|-----------------------------------------------|
| Radius images          | `ghcr.io/radius-project`                | Copy them to your registry                    |
| Helm charts            | `ghcr.io` (Radius) and GitHub (Contour) | Download them once and install from a file    |
| Contour and Envoy      | `ghcr.io` and Docker Hub                | Copy them to your registry                    |
| Core Recipes           | `ghcr.io/radius-project/kube-recipes`   | Copy them to your registry                    |
| Bicep CLI              | GitHub                                  | Copy the file to each machine that runs `rad` |
| Radius Bicep extension | `ghcr.io` or `biceptypes.azurecr.io`    | Save it as a local file                       |
| Terraform              | `releases.hashicorp.com`                | Host it on an internal web server             |

Your apps, your Recipes, and the images they use also need to come from your registry. This guide covers installing Radius. To set up workstations, Recipes, Environments, and apps after that, see [Next steps](#next-steps).

## Before you begin

You need:

- A Kubernetes cluster that can pull from your registry.
- A registry that can hold container images and OCI artifacts. Most registries can, for example Azure Container Registry, Harbor, Artifactory, and Amazon ECR.
- A machine with internet access and access to your registry. This guide calls it the **connected machine**.
- A machine with access to your cluster and your registry. This can be the same machine.
- These tools on both machines: [`rad`]({{< ref "/installation/cli" >}}), [`oras`](https://oras.land/docs/installation), [`helm`](https://helm.sh/docs/intro/install/), `kubectl`, and `curl`.

## Step 1: Set your registry

On the connected machine, set your registry and the version of Radius you're installing:

```bash
export MIRROR=registry.example.com            # your registry host, no https://
export RADIUS_VERSION={{< param chart_version >}}
export RADIUS_CHANNEL=${RADIUS_VERSION%.*}    # for example 0.63
```

Log in with an account that can push:

```bash
oras login "$MIRROR"
```

Then set the username and password the cluster uses to pull. Read-only access is enough:

```bash
export MIRROR_USER=<username>
read -rs MIRROR_PASSWORD    # type the password, then press Enter
```

Use a credential that doesn't expire. Radius pulls some images every time a pod starts, so a short-lived token breaks Radius when it expires. On Azure Container Registry, a [repository-scoped token](https://learn.microsoft.com/azure/container-registry/container-registry-repository-scoped-permissions) with the `_repositories_pull` scope map works well:

```bash
export MIRROR_USER=radius-pull
export MIRROR_PASSWORD=$(az acr token create -n radius-pull -r <registry-name> \
  --scope-map _repositories_pull --query 'credentials.passwords[0].value' -o tsv)
```

### If your registry uses a private CA

If `oras login` fails with `x509: certificate signed by unknown authority`, trust your CA on this machine, then log in again.

On Linux:

```bash
sudo cp <ca.pem> /usr/local/share/ca-certificates/registry-ca.crt
sudo update-ca-certificates
```

On macOS:

```bash
sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain <ca.pem>
```

Your cluster nodes must also trust this CA, or they can't pull images.

## Step 2: Copy the images

Each image keeps its path, without the upstream host. For example, `ghcr.io/radius-project/ucpd:{{< param chart_version >}}` becomes `$MIRROR/radius-project/ucpd:{{< param chart_version >}}`.

Run this on the connected machine:

```bash
for src in \
  ghcr.io/radius-project/ucpd:$RADIUS_VERSION \
  ghcr.io/radius-project/applications-rp:$RADIUS_VERSION \
  ghcr.io/radius-project/dynamic-rp:$RADIUS_VERSION \
  ghcr.io/radius-project/controller:$RADIUS_VERSION \
  ghcr.io/radius-project/deployment-engine:$RADIUS_VERSION \
  ghcr.io/radius-project/bicep:$RADIUS_VERSION \
  ghcr.io/radius-project/dashboard:$RADIUS_VERSION \
  ghcr.io/radius-project/pre-upgrade:$RADIUS_VERSION \
  ghcr.io/projectcontour/contour:v1.32.0 \
  docker.io/envoyproxy/envoy:v1.34.1 \
  ghcr.io/radius-project/kube-recipes/containers:latest \
  ghcr.io/radius-project/kube-recipes/persistentvolumes:latest \
  ghcr.io/radius-project/kube-recipes/routes:latest \
  ghcr.io/radius-project/kube-recipes/secrets:latest
do
  oras cp "$src" "$MIRROR/${src#*/}"
done
```

The Radius images support amd64 and arm64. `oras cp` copies all platforms.

Also copy the Radius Bicep extension. Its location depends on your Radius version:

```bash
# Radius 0.63 and later
oras cp ghcr.io/radius-project/bicep-types-radius:$RADIUS_CHANNEL \
  "$MIRROR/radius-project/bicep-types-radius:$RADIUS_CHANNEL"

# Radius 0.62 and earlier
oras cp biceptypes.azurecr.io/radius:$RADIUS_CHANNEL \
  "$MIRROR/radius-project/bicep-types-radius:$RADIUS_CHANNEL"
```

### What each image is for

| Image                                                                               | Used for                                                                                      |
|-------------------------------------------------------------------------------------|-----------------------------------------------------------------------------------------------|
| `ucpd`, `applications-rp`, `dynamic-rp`, `controller`, `deployment-engine`, `bicep` | The Radius control plane                                                                      |
| `dashboard`                                                                         | The Radius Dashboard. Skip it if you install with `--set dashboard.enabled=false`             |
| `pre-upgrade`                                                                       | Install and upgrade checks. Always needed                                                     |
| `contour`, `envoy`                                                                  | Contour, which `Radius.Compute/routes` needs. Skip them if you skip Contour                   |
| `kube-recipes/*`                                                                    | The core Recipes for containers, volumes, routes, and secrets                                 |
| `bicep-types-radius`                                                                | The Radius Bicep extension                                                                    |
| `alpine`                                                                            | Only for Terraform Recipes. See [If you use Terraform Recipes](#if-you-use-terraform-recipes) |

### If you can't push to your registry

Some teams copy images through a pipeline or a request process. Give that team the list above. They can put the images under any path, as long as you know where each one ends up. Then set these to match, and use them in the steps below:

```bash
export RADIUS_IMAGES=$MIRROR/radius-project             # where the Radius images are
export CONTOUR_REGISTRY=$MIRROR                         # Contour and Envoy, see step 3
```

All the Radius images must be under the same path.

## Step 3: Download the charts

`rad install` normally downloads the Radius and Contour Helm charts from the internet. Download them on the connected machine:

```bash
helm pull oci://ghcr.io/radius-project/helm-chart/radius --version $RADIUS_VERSION
curl -LO https://github.com/projectcontour/helm-charts/releases/download/contour-0.1.0/contour-0.1.0.tgz
```

Copy both files to the machine you install from, if that's a different machine.

The Contour chart adds `projectcontour/contour` and `envoyproxy/envoy` to the registry you give it. If your pipeline put them under different paths, set `contour.image.repository` and `envoy.image.repository` too, in the same way as the values in step 4.

## Step 4: Install Radius

Create the `radius-system` namespace and a pull secret:

```bash
kubectl create namespace radius-system
kubectl -n radius-system create secret docker-registry registry-pull \
  --docker-server="$MIRROR" --docker-username="$MIRROR_USER" --docker-password="$MIRROR_PASSWORD"
```

### If you use Terraform Recipes

By default, Radius downloads Terraform from `releases.hashicorp.com` each time its pods start. Without internet access, this fails. If you don't use Terraform Recipes, skip to [Run the install](#run-the-install), and Radius installs without Terraform.

To use Terraform Recipes, give Radius a copy of Terraform from inside your network. On the connected machine, copy the image Radius uses to install Terraform:

```bash
oras cp docker.io/library/alpine:3.23.4 "$MIRROR/library/alpine:3.23.4"
```

Then download the Terraform version the Radius chart expects:

```bash
helm show values radius-$RADIUS_VERSION.tgz | grep -A12 '^  terraform:' | grep 'version:'
curl -LO https://releases.hashicorp.com/terraform/<version>/terraform_<version>_linux_amd64.zip
```

Use `linux_arm64` if your nodes are arm64. Put the file on an internal web server the cluster can reach. The cluster downloads it without your private CA, so serve it over plain HTTP, or over HTTPS with a certificate the cluster already trusts.

Terraform Recipes also need your modules and providers. Set those up after the install, as in [Use Terraform modules without internet access]({{< ref "/management/existing-recipes#use-terraform-modules-without-internet-access" >}}).

### Run the install

Install Radius from the charts you downloaded:

{{< tabs "Without Terraform" "With Terraform" >}}

{{% codetab %}}

```bash
rad install kubernetes \
  --chart radius-$RADIUS_VERSION.tgz \
  --set global.imageRegistry=${RADIUS_IMAGES:-$MIRROR/radius-project} \
  --set 'global.imagePullSecrets[0].name=registry-pull' \
  --set global.terraform.enabled=false \
  --set encryption.rotation.enabled=false \
  --contour-chart contour-0.1.0.tgz \
  --contour-set global.imageRegistry=${CONTOUR_REGISTRY:-$MIRROR} \
  --contour-set 'global.imagePullSecrets[0]=registry-pull'
```

{{% /codetab %}}

{{% codetab %}}

```bash
rad install kubernetes \
  --chart radius-$RADIUS_VERSION.tgz \
  --set global.imageRegistry=${RADIUS_IMAGES:-$MIRROR/radius-project} \
  --set 'global.imagePullSecrets[0].name=registry-pull' \
  --set global.terraform.enabled=true \
  --set global.terraform.initImage=$MIRROR/library/alpine:3.23.4 \
  --set global.terraform.downloadUrl=<URL of the Terraform zip> \
  --set encryption.rotation.enabled=false \
  --contour-chart contour-0.1.0.tgz \
  --contour-set global.imageRegistry=${CONTOUR_REGISTRY:-$MIRROR} \
  --contour-set 'global.imagePullSecrets[0]=registry-pull'
```

{{% /codetab %}}

{{< /tabs >}}

These settings matter for a locked-down cluster:

| Setting                                                      | Why                                                                                                                                                            |
|--------------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `global.imageRegistry`                                       | Pulls every Radius image from your registry                                                                                                                    |
| `global.imagePullSecrets`                                    | Uses your pull secret. Radius doesn't create it, so create it first                                                                                            |
| `global.terraform.enabled=false`                             | Without Terraform: stops Radius from downloading Terraform from the internet                                                                                   |
| `global.terraform.initImage`, `global.terraform.downloadUrl` | With Terraform: installs Terraform from your registry and your web server. Keep `global.terraform.enabled=true`, because `--reinstall` keeps the earlier value |
| `encryption.rotation.enabled=false`                          | Turns off a key rotation job that uses an image from Docker Hub that you can't change                                                                          |
| `--contour-chart`, `--contour-set`                           | Installs Contour from your file and your registry                                                                                                              |

If your registry uses a private CA, add `--set-file global.rootCA.cert=<ca.pem>` so Radius trusts it when it reads Recipes from your registry. Use `global.rootCA.cert`, not `global.appendRootCA.cert`. The second one adds containers that pull from Docker Hub.

### Radius 0.62 and earlier

`rad` 0.62 and earlier ignore `--contour-set`. Set the registry and pull secret in the Contour chart itself instead, then use the new chart:

```bash
mkdir -p contour-mirror && tar -xzf contour-0.1.0.tgz -C contour-mirror
awk -v reg="${CONTOUR_REGISTRY:-$MIRROR}" '/^global:/{g=1} g && /^  imageRegistry: ""$/{print "  imageRegistry: \"" reg "\""; next} g && /^  imagePullSecrets: \[\]$/{print "  imagePullSecrets: [\"registry-pull\"]"; g=0; next} {print}' \
  contour-mirror/contour/values.yaml > values.new && mv values.new contour-mirror/contour/values.yaml
helm package contour-mirror/contour -d contour-mirror
```

Then run the install command above with `--contour-chart contour-mirror/contour-0.1.0.tgz`, and without the two `--contour-set` lines.

### If you don't need Contour

Contour is only needed for `Radius.Compute/routes`. To skip it, replace the three Contour lines with `--skip-contour-install`, and don't copy the `contour` and `envoy` images.

### Check that Radius is running

```bash
kubectl wait --for=condition=Ready pods --all -n radius-system --timeout=5m
```

Then check that every image came from your registry:

```bash
kubectl get pods -n radius-system -o jsonpath='{range .items[*]}{range .spec.containers[*]}{.image}{"\n"}{end}{end}' | sort -u
```

If the wait times out, see [Troubleshooting](#troubleshooting).

Then create a workspace so `rad` uses this install:

```bash
rad workspace create kubernetes default
```

## Behind a corporate proxy

The cluster doesn't need a proxy, because it only talks to your registry. The machines you run `rad`, `oras`, and `helm` on may need one:

- Set `HTTPS_PROXY` so these tools can reach the internet.
- Add your cluster's API server and your registry to `NO_PROXY`. Otherwise, commands like `kubectl logs` and `rad deploy` can fail.
- If your proxy inspects TLS, trust its CA on the machine, as in [step 1](#if-your-registry-uses-a-private-ca).

Local clusters can pull more images that this guide doesn't list. For example, k3s pulls its service load balancer image from Docker Hub. Copy those too, or turn the feature off.

## Upgrade Radius

To upgrade, repeat steps 2 and 3 with the new version. Then run the step 4 install command with `--reinstall`. Don't create the namespace and pull secret again.

## Troubleshooting

| Problem                                                             | Likely cause                                                      | Fix                                                                             |
|---------------------------------------------------------------------|-------------------------------------------------------------------|---------------------------------------------------------------------------------|
| A pod is in `ImagePullBackOff` with `not found`                     | The image isn't in your registry, or is at a different path       | Copy it as in step 2, or fix `global.imageRegistry`                             |
| A pod is in `ImagePullBackOff` with `401 Unauthorized`              | The pull secret is wrong, or the token expired                    | Create the secret again with a credential that doesn't expire                   |
| Pods worked, then fail to pull after a few hours                    | The pull credential expired                                       | Use a credential that doesn't expire                                            |
| A pod pulls from `docker.io` or `ghcr.io`                           | A setting in step 4 is missing                                    | Run the image check in step 4 to find which one                                 |
| The Helm release shows `failed`, but Radius pods run                | The `pre-upgrade` image is missing                                | Copy it, then reinstall                                                         |
| Contour or Envoy pulls from the internet                            | `rad` 0.62 or earlier ignored `--contour-set`                     | Edit the Contour chart as in [Radius 0.62 and earlier](#radius-062-and-earlier) |
| `deployment-engine` restarts with `OOMKilled`                       | Not enough memory, often when running amd64 images on arm64 nodes | Add `--set de.resources.limits.memory=1Gi`                                      |
| A deploy fails with `x509: certificate signed by unknown authority` | Radius doesn't trust your registry's CA                           | Reinstall with `--set-file global.rootCA.cert=<ca.pem>`                         |
| Terraform Recipes fail to start                                     | Terraform is still turned off, or the download URL is wrong       | See [If you use Terraform Recipes](#if-you-use-terraform-recipes)               |

To see why a pod can't start:

```bash
kubectl get pods -n radius-system
kubectl -n radius-system get events --field-selector reason=Failed
```

## Next steps

Radius is now installed. To use it without internet access:

1. [Set up developer workstations]({{< ref "/installation/dev-workstation#set-up-a-workstation-without-internet-access" >}}) with the Bicep CLI and a local Radius extension.
1. [Point Recipe Packs at your registry]({{< ref "/management/recipe-packs#use-recipes-from-your-own-registry" >}}), including the core Recipes.
1. [Create an Environment for a private registry]({{< ref "/management/environments#create-an-environment-for-a-private-registry" >}}).
1. [Use images from a private registry]({{< ref "/applications/deploy#use-images-from-a-private-registry" >}}) when you deploy apps.
1. If you use Terraform Recipes, [use Terraform modules without internet access]({{< ref "/management/existing-recipes#use-terraform-modules-without-internet-access" >}}).
