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

Flux installations created by `flux bootstrap` or `flux install` include NetworkPolicies that can block artifact downloads from outside the Flux namespace. Allow the Radius controller to reach the source controller's artifact endpoint. Keep the existing policies enabled.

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

The namespace and pod selectors in this rule match together: only Radius controller pods in `radius-system` receive this allowance. Change `metadata.namespace` if Flux is installed outside `flux-system`, and change the namespace selector if Radius is installed elsewhere. Confirm the pod labels in custom installations:

```bash
kubectl get pods -n flux-system -l app=source-controller --show-labels
kubectl get pods -n radius-system -l app.kubernetes.io/name=controller --show-labels
```

If your cluster also restricts Radius egress, allow the matching outbound connection and DNS resolution. NetworkPolicy enforcement depends on the cluster's network plugin. See the [Flux network policy documentation](https://fluxcd.io/flux/installation/configuration/optional-components/#network-policies).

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

{{< edge >}}
For sensitive parameters, configure [Secret-backed inputs](#use-secret-backed-parameters-unreleased) before committing the parameter file. Marking a literal `@secure()` does not prevent its value from appearing in the generated deployment object.
{{< /edge >}}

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

{{< edge >}}

## Use Secret-backed parameters (unreleased)

Secret parameter references are available in Radius development source following [radius-project/radius#13752](https://github.com/radius-project/radius/pull/13752). These instructions require a matching development controller and CRDs; they do not establish availability in a stable Radius release. Bicep's `externalInput()` requires compiler version 0.37.4 or later, both for local manifest generation and for compilation in the controller.

Flux compiles a Secret binding into `DeploymentTemplate.spec.parameterReferences`. Source compilation, manifest generation, and manifest comparison retain the reference without reading its value. The shared Radius deployment controller reads the Secret only when preparing a deployment. This workflow does not require Argo CD.

### Set up destination access

Platform operators must trust repository authors and deployment templates. Registering or modifying a watched `GitRepository` containing `radius-gitops-config.yaml` grants deployment authority. A source in `flux-system` can still target a different namespace, such as `app`.

Secret-reader RBAC limits reads in the destination namespace. It does not authorize the source or isolate hostile tenants. Deployment authors targeting a namespace share the Secret access approved for that namespace's reader, and trusted templates can expose inputs through downstream resources. Control who can modify sources, templates, destination namespaces, service accounts, and RBAC.

Create the destination namespace before provisioning its Secrets and access:

```bash
kubectl create namespace app --dry-run=client -o yaml | kubectl apply -f -
```

Save the following as `radius-secret-inputs.yaml`. The fixed reader identity is the platform-managed `radius-deployer` service account in the `DeploymentTemplate` namespace. The controller checks that account exists and performs fresh Secret GETs while impersonating it; it does not fall back to its own Secret permissions.

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: radius-deployer
  namespace: app
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: radius-secret-inputs
  namespace: app
rules:
  - apiGroups: [""]
    resources: ["secrets"]
    resourceNames: ["database-credentials"]
    verbs: ["get"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: radius-secret-inputs
  namespace: app
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: radius-secret-inputs
subjects:
  - kind: ServiceAccount
    name: radius-deployer
    namespace: app
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: radius-reader-impersonation
  namespace: app
rules:
  - apiGroups: [""]
    resources: ["serviceaccounts"]
    resourceNames: ["radius-deployer"]
    verbs: ["get", "impersonate"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: radius-reader-impersonation
  namespace: app
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: radius-reader-impersonation
subjects:
  - kind: ServiceAccount
    name: controller
    namespace: radius-system
```

Apply it as a platform operator:

```bash
kubectl apply -f radius-secret-inputs.yaml
```

Change every `app` namespace above to your deployment namespace and the controller subject's `radius-system` namespace to your Radius installation namespace. For a custom installation, verify the controller's service account. Extend `resourceNames` only for approved Secrets. Secret GET permission applies to the whole Secret, not individual keys; no Secret list/watch permission is required.

### Provision the Secret outside plaintext Git

Use [SOPS with Flux](https://fluxcd.io/flux/guides/mozilla-sops/), [External Secrets Operator](https://external-secrets.io/), [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets), or your existing provisioning process to create `database-credentials` with a `password` key in `app`. Keep credentials out of the Bicep and parameter files. Base64 encoding a Kubernetes Secret is not encryption; cluster access and storage protection remain operator responsibilities.

Radius does not decrypt raw Flux source artifacts. For SOPS, configure Flux decryption on a `Kustomization` that applies the encrypted Secret. For an external or sealed Secret, wait for its operator to create the destination Kubernetes Secret. The Radius source can remain in `flux-system`; the Secret must be in the destination namespace. A reference cannot select another namespace.

### Bind a secure string in the linked parameter file

In your existing `app.bicep`, declare the input with no default and use it where the Application requires the credential:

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

Keep ordinary, non-sensitive assignments in the same file. The existing selection in `radius-gitops-config.yaml` is unchanged:

```yaml
config:
  - name: app.bicep
    params: app.bicepparam
    namespace: app
    resourceGroup: default
```

Only direct bindings to declared secure strings are supported. Do not combine or transform `externalInput()` in an expression, add a `namespace` field, use a secure object, or provide a literal or default for the same parameter. Radius rejects unsupported, conflicting, or incomplete bindings.

For local manifest generation with a matching development CLI, run:

```bash
rad bicep generate-kubernetes-manifest app.bicep \
  -g default -p @app.bicepparam -d app.yaml
```

Generation does not require the Secret or reader account to exist. The generated `DeploymentTemplate` contains this reference under `spec`, alongside the compiled template and any ordinary `parameters`:

```yaml
parameterReferences:
  databasePassword:
    secretKeyRef:
      name: database-credentials
      key: password
```

### Verify deployment and rotation

Commit and push the reference-bearing files, then follow Step 3 to check the Flux source and deployment. Inspect only the reference and current status, without displaying Secret data or existing literal parameters:

```bash
kubectl get deploymenttemplate app.bicep -n app \
  -o jsonpath='{.spec.parameterReferences}{"\n"}{.status.phrase}{"\n"}{.status.coordinator.message}{"\n"}'
```

Rotate the credential through its provisioning tool. No change to Git, the generated manifest, or the reference is required. Ready deployments poll on a 60-second baseline with up to 20% jitter. This is not a rotation deadline: active deployments, retry backoff, and controller load can delay application. There is no user-facing polling interval setting.

Radius detects changes using Secret UID/resourceVersion metadata. Metadata-only updates and Secret recreation can therefore trigger deployment. Inputs changed during an active deployment are handled after that operation finishes. `status.attemptedInputRevision` records an attempt; `status.appliedInputRevision` advances only after deployment and output tracking succeed:

```bash
kubectl get deploymenttemplate app.bicep -n app \
  -o jsonpath='{.status.attemptedInputRevision}{"\n"}{.status.appliedInputRevision}{"\n"}'
```

Missing Secrets or keys, denied access, and invalid values fail before a new deployment and retry with backoff. Previously deployed resources remain unchanged on input lookup failure. Restore provisioning or permissions and allow reconciliation to retry; there is no default or plaintext fallback. A present empty key supplies an empty string, subject to the template's constraints. A missing key fails. Whitespace is preserved; invalid UTF-8 and secure-string constraint violations fail. Current limits are 64 references, 64 KiB per value, and 256 KiB total resolved inputs.

Removing a reference or deleting the deployment does not delete or take ownership of externally provisioned Secrets. Manage their retention through the provisioning tool.

### Migrate existing literal inputs

Adoption is optional for each parameter. Upgrade the CRDs and controller together before creating reference-bound objects. Do not run mixed controller versions or downgrade while these objects are present. Before a downgrade, migrate those deployments to inputs supported by the target controller and let them converge under the newer controller; moving credentials back inline exposes them again.

For each credential you migrate, remove its literal assignment and any template default, add the direct reference, and provision the namespace-local Secret and reader access. Existing literals remain visible in generated manifests and `DeploymentTemplate.spec.parameters`, even when declared `@secure()`.

Rotate credentials previously supplied inline. Editing current files and objects does not erase Git history, generated artifacts, logs, backups, or other stored copies. Reference-only objects do not establish deployment-engine storage erasure or provider-wide redaction guarantees.

### Diagnose Secret input failures

Use deployment status and events to find the failing stage. Current diagnostics include:

| Diagnostic | What to check |
| --- | --- |
| `SecretInputUnavailable` | Destination `radius-deployer` account, controller account GET/impersonation access, reader Secret GET access, and provisioned Secret/key. Missing and denied reads intentionally share a safe diagnostic. |
| `SecretInputConflict` | A literal/reference conflict or a template default for the referenced parameter. |
| `SecretInputInvalid` | Secure-string declaration, direct reference syntax, value constraints, UTF-8, and input size limits. |
| `deployment operation failed; inspect restricted engine diagnostics and retry` | The input was submitted but the deployment operation failed. Restrict access to engine diagnostics, which may contain sensitive downstream data. |

As an operator authorized to impersonate these accounts, check the two permission boundaries without reading credentials:

```bash
kubectl auth can-i get secrets/database-credentials -n app \
  --as=system:serviceaccount:app:radius-deployer
kubectl auth can-i get serviceaccounts/radius-deployer -n app \
  --as=system:serviceaccount:radius-system:controller
kubectl auth can-i impersonate serviceaccounts/radius-deployer -n app \
  --as=system:serviceaccount:radius-system:controller
```

Permission checks do not confirm that the Secret or key exists. Check provisioning-tool status separately, without printing Secret values. Avoid `kubectl get secret -o yaml`, decoding credentials to the terminal, or copying restricted diagnostics into public issues.

{{< /edge >}}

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

If the source is ready but Radius reports artifact download timeouts, check [artifact network access](#allow-radius-to-download-flux-artifacts). A ready source only confirms Flux fetched Git; it does not confirm Radius can reach the artifact endpoint. Verify the namespace selectors, source-controller pod labels, and TCP port 9090 allowance instead of disabling policies globally.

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
