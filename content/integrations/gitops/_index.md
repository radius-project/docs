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

{{< edge >}}
For sensitive parameters, set up [Secret-backed inputs](#use-secret-backed-parameters) before committing the parameter file. A literal value still appears in the generated deployment object when the parameter is marked `@secure()`.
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

## Use Secret-backed parameters

Use matching versions of the Radius controller and CRDs. Both the local CLI and the controller need Bicep 0.37.4 or later to compile `externalInput()`.

Flux compiles each Secret binding into `DeploymentTemplate.spec.parameterReferences`. Compiling source files, generating manifests, and comparing manifests do not read the Secret value. The shared Radius deployment controller reads it when preparing a deployment. You do not need Argo CD for this workflow.

### Set up destination access

Only trusted authors should be able to register or change a watched `GitRepository` containing `radius-gitops-config.yaml`: Radius can deploy the templates they supply. Platform operators must also trust those templates. A source in `flux-system` can deploy to another namespace, such as `app`.

The reader's RBAC permissions limit which Secrets it can read in the destination namespace. They do not control which sources can deploy there or provide isolation from hostile tenants. All deployment authors targeting that namespace share its approved Secret access. Templates can also expose credentials through the resources they create. As a platform operator, control who can change sources, templates, destination namespaces, service accounts, and RBAC.

Create the destination namespace before setting up its Secrets and permissions:

```bash
kubectl create namespace app --dry-run=client -o yaml | kubectl apply -f -
```

Save the following as `radius-secret-inputs.yaml`. Platform operators manage the fixed `radius-deployer` service account in the `DeploymentTemplate` namespace. The controller checks that the account exists, then impersonates it to make fresh Secret GET requests. If that read fails, the controller does not use its own Secret permissions to try again.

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

Replace every `app` namespace above with your deployment namespace. Replace the controller subject's `radius-system` namespace with your Radius installation namespace. For a custom installation, check which service account the controller uses. Add only approved Secrets to `resourceNames`. GET permission allows access to the whole Secret, including all its keys. The reader does not need Secret list/watch permissions.

### Provision the Secret outside plaintext Git

Use [SOPS with Flux](https://fluxcd.io/flux/guides/mozilla-sops/), [External Secrets Operator](https://external-secrets.io/), [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets), or your existing process to create `database-credentials` with a `password` key in `app`. Keep credentials out of Bicep and parameter files. Kubernetes Secrets use base64 encoding, which is not encryption. Operators must still protect cluster access and storage.

Radius does not decrypt files in raw Flux source artifacts. With SOPS, configure Flux decryption on a `Kustomization` that applies the encrypted Secret. With an external or sealed Secret, wait for its operator to create the Kubernetes Secret. The Radius source can stay in `flux-system`, but the Secret must exist in the destination namespace. References cannot select a Secret in another namespace.

### Bind a secure string in the linked parameter file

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

### Verify deployment and rotation

Commit and push the files containing the references, then follow Step 3 to check the Flux source and deployment. This command shows the reference and status without displaying Secret data or existing literal parameters:

```bash
kubectl get deploymenttemplate app.bicep -n app \
  -o jsonpath='{.spec.parameterReferences}{"\n"}{.status.phrase}{"\n"}{.status.coordinator.message}{"\n"}'
```

Rotate the credential through the tool that provisions it. You do not need to change Git, the generated manifest, or the reference. Ready deployments check for changes on a 60-second baseline with up to 20% jitter. Active deployments, retry backoff, and controller load can delay when the new value takes effect, so this interval is not a rotation deadline. You cannot configure the polling interval through a user-facing setting.

Radius uses Secret UID/resourceVersion metadata to detect changes. Updating only the metadata or recreating the Secret can trigger another deployment. If inputs change during a deployment, Radius handles them after that operation finishes. `status.attemptedInputRevision` records the attempt. `status.appliedInputRevision` advances after both deployment and output tracking succeed:

```bash
kubectl get deploymenttemplate app.bicep -n app \
  -o jsonpath='{.status.attemptedInputRevision}{"\n"}{.status.appliedInputRevision}{"\n"}'
```

If a Secret or key is missing, access is denied, or a value is invalid, Radius fails before starting a new deployment and retries with backoff. A failed input lookup leaves previously deployed resources unchanged. Fix the provisioning or permissions and wait for a retry. Radius does not substitute a default or plaintext value.

A key with an empty value supplies an empty string if the template's constraints allow it; a missing key fails. Radius preserves whitespace and rejects invalid UTF-8 or values that violate secure-string constraints. You can use up to 64 references, with a limit of 64 KiB per value and 256 KiB across all resolved inputs.

Radius does not take ownership of externally provisioned Secrets. Removing a reference or deleting a deployment leaves those Secrets in place. Use their provisioning tool to manage retention.

### Migrate existing literal inputs

You can migrate one parameter at a time; adoption is optional. Upgrade the CRDs and controller together before creating objects that use references. Do not run mixed controller versions or downgrade while these objects exist. Before downgrading, migrate the deployments to inputs supported by the target controller and let the newer controller finish reconciling them. Moving credentials back inline exposes them again.

For each credential, remove the literal assignment and any template default, add the direct reference, and set up the Secret and reader permissions in the deployment namespace. Literal values remain visible in generated manifests and `DeploymentTemplate.spec.parameters`, even when declared `@secure()`.

Rotate any credentials you previously supplied inline. Editing current files and objects does not erase copies in Git history, generated artifacts, logs, backups, or other storage. Keeping references in deployment objects does not guarantee that the deployment engine erases stored credentials or that every provider redacts them.

### Diagnose Secret input failures

Check deployment status and events for these diagnostics:

| Diagnostic | What to check |
| --- | --- |
| `SecretInputUnavailable` | Check that the destination `radius-deployer` account and Secret/key exist. Check the controller's GET/impersonation permissions and the reader's Secret GET permissions. Missing and denied reads use the same diagnostic to avoid disclosing protected details. |
| `SecretInputConflict` | Remove any literal/reference conflict or template default for the referenced parameter. |
| `SecretInputInvalid` | Check the secure-string declaration, direct reference syntax, value constraints, UTF-8, and input size limits. |
| `deployment operation failed; inspect restricted engine diagnostics and retry` | The input was submitted, but deployment failed. Keep engine diagnostics restricted because they may contain sensitive downstream data. |

If you are authorized to impersonate these accounts, check the reader and controller permissions without reading credentials:

```bash
kubectl auth can-i get secrets/database-credentials -n app \
  --as=system:serviceaccount:app:radius-deployer
kubectl auth can-i get serviceaccounts/radius-deployer -n app \
  --as=system:serviceaccount:radius-system:controller
kubectl auth can-i impersonate serviceaccounts/radius-deployer -n app \
  --as=system:serviceaccount:radius-system:controller
```

These checks show permissions, not whether the Secret or key exists. Check your provisioning tool's status separately without printing Secret values. Avoid `kubectl get secret -o yaml`, decoding credentials in the terminal, or copying restricted diagnostics into public issues.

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
