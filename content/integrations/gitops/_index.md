---
type: docs
title: "How to deploy Applications using Flux"
linkTitle: "Deploy Applications with Flux"
description: "Learn how to deploy Applications with Flux and Radius integration"
weight: 100
aliases:
  - /guides/gitops/
  - /guides/gitops/overview/
  - /guides/gitops/howto-flux/
---

Radius integrates with [Flux](https://fluxcd.io/) to continuously deploy and manage cloud-native Applications and infrastructure from a Git repository. The repository provides a version-controlled source of truth, while Flux detects changes and triggers Radius to reconcile the deployed resources with the desired state.

This guide explains how the Radius integration works, how to configure a repository, and how to deploy and manage an existing Radius Application with Flux.

## GitOps capabilities in Radius

1. **Declarative configuration:** Store Bicep Application definitions, parameters, and Radius deployment configuration in Git so the desired state is version controlled and reviewable.
1. **Continuous deployment:** Flux detects new repository revisions, and Radius compiles and deploys the Bicep files selected in the repository configuration.
1. **Reconciliation:** Radius creates or updates a `DeploymentTemplate` for each configured Bicep file. Removing an entry from the configuration deletes its `DeploymentTemplate` and the resources managed by that deployment.
1. **Security and compliance:** Git history provides an auditable record of changes. Repository access, branch protection, and review policies remain managed through the Git provider and Flux.
1. **Scalability and flexibility:** A repository can define multiple deployments with separate Kubernetes namespaces and Radius Resource Groups. Multiple Flux `GitRepository` resources can target repositories for different clusters or deployment stages.

## How Radius integrates with Flux

The Radius controller watches Flux `GitRepository` resources in the Kubernetes cluster. When Flux publishes a new repository revision, Radius:

1. Downloads the artifact from the Flux source controller.
1. Looks for `radius-gitops-config.yaml` at the root of the artifact. Repositories without this file are ignored by Radius.
1. Compiles each Bicep file listed in the configuration and applies its optional Bicep parameters.
1. Creates or updates a `DeploymentTemplate` in the configured Kubernetes namespace.
1. Deploys the template into the configured Radius Resource Group.
1. Deletes `DeploymentTemplate` resources previously created from the repository when their Bicep files are removed from the configuration.

Flux manages access to and synchronization of the Git repository. Radius manages Bicep compilation and deployment after Flux produces a new artifact.

## Before you begin

Before deploying an Application with Flux, verify that:

- The [Radius control plane]({{< ref "/installation/control-plane" >}}) is installed in the Kubernetes cluster.
- The [Flux control plane components](https://fluxcd.io/flux/installation/#install-the-flux-controllers) are installed in your Kubernetes cluster.
- The [Flux CLI](https://fluxcd.io/docs/installation/) is installed.
- The target [Radius Resource Group]({{< ref "/management/groups" >}}) exists.
- An existing Bicep file defines the Radius Application and resources to deploy.
- A remote Git repository, such as GitHub or GitLab, is available to store the deployment files.

### Allow Radius to download Flux artifacts

When you install Flux with `flux bootstrap` or `flux install`, its NetworkPolicies can block Radius from downloading repository artifacts. Add a rule that lets the Radius controller reach the source controller, and keep the existing policies enabled.

Save this as `radius-flux-artifacts.yaml` and apply it with `kubectl apply -f radius-flux-artifacts.yaml`:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-radius-artifacts
  namespace: flux-system
spec:
  podSelector:
    matchLabels:
      app: source-controller
  policyTypes:
    - Ingress
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: radius-system
          podSelector:
            matchLabels:
              app.kubernetes.io/name: controller
      ports:
        - protocol: TCP
          port: 9090
```

This rule allows only Radius controller pods in `radius-system` to connect to the source controller. Both the namespace and pod selectors must match. Change `metadata.namespace` if Flux is installed outside `flux-system`, and change the namespace selector if Radius is installed elsewhere. For custom installations, check the pod labels:

```bash
kubectl get pods -n flux-system -l app=source-controller --show-labels
kubectl get pods -n radius-system -l app.kubernetes.io/name=controller --show-labels
```

If your cluster restricts outbound traffic from Radius, also allow this connection and DNS resolution. Your cluster's network plugin must support NetworkPolicy for these rules to take effect. See the [Flux network policy documentation](https://fluxcd.io/flux/installation/configuration/optional-components/#network-policies).

## Step 1: Configure the repository

Add the existing Bicep Application definition to the Git repository. Add a `.bicepparam` file when the deployment requires parameters, then create `radius-gitops-config.yaml` at the repository root:

```text
.
├── app.bicep
├── app.bicepparam
└── radius-gitops-config.yaml
```

The following configuration deploys `app.bicep` with `app.bicepparam`, creates its `DeploymentTemplate` in the `app` Kubernetes namespace, and targets the `default` Radius Resource Group:

```yaml
config:
  - name: app.bicep
    params: app.bicepparam
    namespace: app
    resourceGroup: default
```

Each entry under `config` supports these fields:

| Field | Required | Description |
| --- | --- | --- |
| `name` | Yes | Path to a `.bicep` file in the repository. The file must exist. |
| `params` | No | Path to an existing `.bicepparam` file used to compile the Bicep file. |
| `namespace` | No | Kubernetes namespace for the generated `DeploymentTemplate`. Radius creates the namespace if needed. Defaults to the Bicep filename without `.bicep`. |
| `resourceGroup` | No | Radius Resource Group where the template deploys resources. Defaults to the Bicep filename without `.bicep`. The Resource Group must already exist. |

Add another entry under `config` for each additional Bicep deployment. Specify `namespace` and `resourceGroup` explicitly when the filename-derived defaults do not match the intended deployment scope.

Don't put sensitive values directly in the parameter file. Instead, use [Secret-backed parameters](#use-secret-backed-parameters) to reference a Kubernetes Secret. The `@secure()` decorator alone doesn't prevent a literal value from appearing in the generated deployment object.

Commit and push the deployment files:

```bash
git add app.bicep app.bicepparam radius-gitops-config.yaml
git commit -m "Configure Radius deployment"
git push origin main
```

Omit `app.bicepparam` from the repository, configuration, and `git add` command when the Bicep file does not require parameters.

## Step 2: Create a Flux GitRepository source

Create a Flux `GitRepository` source for your repository:

```bash
flux create source git radius-flux-app \
  --url=<your-repo-url> \
  --branch=main
```

Flux creates a `GitRepository` resource and begins polling the selected branch. For private repository authentication and other source options, see the [Flux GitRepository documentation](https://fluxcd.io/flux/components/source/gitrepositories/).

## Step 3: Verify the deployment

Check whether Flux has fetched the repository:

```bash
flux get sources git radius-flux-app
```

Then inspect the `DeploymentTemplate` created by Radius:

```bash
kubectl get deploymenttemplates -A
kubectl describe deploymenttemplate app.bicep -n app
```

A ready `DeploymentTemplate` indicates that Radius compiled the Bicep file and completed the deployment. Use [`rad app graph`]({{< ref rad_application_graph >}}) with the Application name declared in the Bicep file to inspect the resulting Application graph:

```bash
rad application graph --application <application-name>
```

## Step 4: Update a deployment

Update the Bicep definition, its parameter file, or its entry in `radius-gitops-config.yaml`, then commit and push the change. Flux publishes the new revision, and Radius updates the corresponding `DeploymentTemplate` and deployed resources.

## Use Secret-backed parameters

Use Secret-backed parameters to pass sensitive values, such as passwords, to an Application without putting the values in your parameter file. The file references a Kubernetes Secret, which Radius reads when preparing the deployment. This keeps the referenced value out of Git and the generated deployment manifest. You still need to protect the Secret and any downstream systems that receive it.

The workflow has three steps:

1. Have a platform operator [prepare access and the Secret](#step-1-prepare-access-and-the-secret).
1. [Add the parameter reference](#step-2-add-the-parameter-reference) to your linked Bicep parameter file.
1. [Deploy and verify](#step-3-deploy-and-verify) the Application.

### Step 1: Prepare access and the Secret

Before deploying, ask your platform operator to complete the [Secret access setup]({{< ref "/integrations/gitops/secret-parameters" >}}). It creates the fixed `radius-deployer` reader account and grants GET access only to approved Secrets in the deployment namespace. For this example, the operator provisions `database-credentials` with a `password` key in `app`.

Only trusted authors should be able to change watched sources or templates. Reader RBAC does not authorize sources or isolate hostile tenants; deployment authors targeting a namespace share its approved Secret access. Templates can expose credentials through the resources they create. See the [operator trust and access requirements]({{< ref "/integrations/gitops/secret-parameters#before-you-begin" >}}).

Use matching versions of the Radius controller and CRDs. Both the local CLI and the controller need Bicep 0.37.4 or later to compile `externalInput()`. The Secret must exist in the deployment namespace, even when the Flux source is in `flux-system`. You do not need Argo CD.

### Step 2: Add the parameter reference

In your existing `app.bicep`, declare a secure string without a default. Use this parameter where the Application needs the credential:

```bicep
@secure()
param databasePassword string
```

Keep the link to that template in `app.bicepparam`:

```bicep
using './app.bicep'

param databasePassword = externalInput('radius.secretKeyRef', {
  name: 'database-credentials'
  key: 'password'
})
```

Keep ordinary, non-sensitive assignments in the same file. Continue selecting that file in `radius-gitops-config.yaml`:

```yaml
config:
  - name: app.bicep
    params: app.bicepparam
    namespace: app
    resourceGroup: default
```

Each reference must bind directly to a declared secure string. Radius rejects expressions that combine or transform `externalInput()`, a `namespace` field, secure objects, and parameters with both a reference and a literal or default. Unsupported or incomplete bindings also fail.

For local manifest generation with a matching Radius CLI, run:

```bash
rad bicep generate-kubernetes-manifest app.bicep \
  -g default -p @app.bicepparam -d app.yaml
```

You can generate the manifest before creating the Secret or reader account. The generated `DeploymentTemplate` stores this reference under `spec`, alongside the compiled template and any ordinary `parameters`:

```yaml
parameterReferences:
  databasePassword:
    secretKeyRef:
      name: database-credentials
      key: password
```

For Flux deployments, Radius compiles each Secret binding into `DeploymentTemplate.spec.parameterReferences`. Source compilation, manifest generation, and manifest comparison keep the reference without reading the Secret value. The shared Radius deployment controller reads it when preparing a deployment.

### Step 3: Deploy and verify

Commit and push the files containing the references, then [verify the Flux source and deployment](#step-3-verify-the-deployment). This command shows the reference and status without displaying Secret data or existing literal parameters:

```bash
kubectl get deploymenttemplate app.bicep -n app \
  -o jsonpath='{.spec.parameterReferences}{"\n"}{.status.phrase}{"\n"}{.status.coordinator.message}{"\n"}'
```

After the deployment is ready, rotate the credential through the tool that provisions it. Radius checks for changes and redeploys without changes to Git, the generated manifest, or the reference. Updates are not immediate; see [rotation timing and status]({{< ref "/integrations/gitops/secret-parameters#check-rotation-and-input-status" >}}) for polling and retry behavior.

If an input is missing, denied, or invalid, Radius reports a failure before starting a new deployment. Fix the Secret or permissions and wait for a retry. See [Secret input troubleshooting]({{< ref "/integrations/gitops/secret-parameters#troubleshoot-secret-inputs" >}}) for diagnostics, permission checks, and input limits.

Removing a reference or deleting the deployment leaves externally provisioned Secrets in place. Manage their retention through the provisioning tool.

### Migrate existing literal inputs

You can migrate one parameter at a time; adoption is optional. Upgrade the CRDs and controller together before creating objects that use references. Do not run mixed controller versions or downgrade while these objects exist. Before downgrading, migrate the deployments to inputs supported by the target controller and let the newer controller finish reconciling them. Moving credentials back inline exposes them again.

For each credential, remove the literal assignment and any template default, add the direct reference, and set up the Secret and reader permissions in the deployment namespace. Literal values remain visible in generated manifests and `DeploymentTemplate.spec.parameters`, even when declared `@secure()`.

Rotate any credentials you previously supplied inline. Editing current files and objects does not erase copies in Git history, generated artifacts, logs, backups, or other storage. Keeping references in deployment objects does not guarantee that the deployment engine erases stored credentials or that every provider redacts them.

## Remove a deployment

Remove a Bicep entry from `radius-gitops-config.yaml` and push the change when Flux should stop managing that deployment. To remove every deployment associated with the repository, use an empty configuration:

```yaml
config: []
```

When Radius processes the revision, it deletes the `DeploymentTemplate` for each removed entry. The `DeploymentTemplate` controller deletes resources managed by those deployments. Review the affected resources before pushing the change.

After the deployment is removed, delete unreferenced Bicep and parameter files from the repository if they are no longer needed.

## Troubleshoot reconciliation

Check each stage in order to isolate where reconciliation stopped:

### Check the Flux source

Confirm that Flux fetched the expected revision:

```bash
flux get sources git radius-flux-app
kubectl describe gitrepository radius-flux-app -n flux-system
```

If Flux cannot fetch a private repository, review the `GitRepository` authentication and secret configuration in the [Flux documentation](https://fluxcd.io/flux/components/source/gitrepositories/#secret-reference).

If the source is ready but Radius reports artifact download timeouts, check [artifact network access](#allow-radius-to-download-flux-artifacts). Flux may have fetched Git successfully while Radius still cannot reach the artifact endpoint. Check the namespace selectors, source-controller pod labels, and TCP port 9090 rule. Keep the existing policies enabled.

### Check the repository configuration

Confirm that `radius-gitops-config.yaml` is at the repository root and that every `name` and `params` path refers to an existing file. Radius ignores a repository without the configuration file and rejects entries with missing files or a `name` that does not end in `.bicep`.

### Check the DeploymentTemplate

Inspect the generated `DeploymentTemplate` status and Kubernetes events:

```bash
kubectl get deploymenttemplates -A
kubectl describe deploymenttemplate app.bicep -n app
```

### Check the Radius controller

Inspect the Radius controller logs for configuration parsing, Bicep compilation, or deployment errors:

```bash
kubectl logs -n radius-system deployment/controller
```
