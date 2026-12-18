---
type: docs
title: "How to use Secret-backed parameters with GitOps"
linkTitle: "Secret-backed parameters"
description: "Pass passwords and other sensitive values to GitOps deployments from Kubernetes Secrets instead of Git"
weight: 300
---

Use Secret-backed parameters to pass a password or another sensitive value to an Application without storing the value in Git. Your Bicep parameter file names a Kubernetes Secret and a key within it instead of the value. This works the same way with [Argo CD]({{< ref "/integrations/gitops/argocd" >}}) and [Flux]({{< ref "/integrations/gitops/flux" >}}).

The reference, not the value, is stored in the generated `DeploymentTemplate`. The Radius controller reads the Secret value only when it deploys the template, so the value stays out of Git and out of the `DeploymentTemplate` manifest. Radius resolves the reference, not Argo CD or Flux. You still need to protect the Secret and any downstream systems that receive the value.

{{% alert title="⚠️ Don't put sensitive values in parameter files" color="warning" %}}
The `@secure()` decorator alone doesn't keep a value out of Git or the `DeploymentTemplate`. A literal value assigned in a parameter file is stored in both. Use a Secret reference for every sensitive value.
{{% /alert %}}

{{% alert title="Not supported in Enforce mode" color="info" %}}
When [internal component authorization]({{< ref "/management/internal-authorization#gitops-deployments" >}}) runs in `Enforce` mode, `DeploymentTemplate` `spec.parameterReferences` (Secret-backed parameters) are refused.
{{% /alert %}}

## Procedure summary

1. A platform operator [sets up Secret access](#set-up-secret-access) and provisions the Secret in the deployment namespace.
1. The Application developer [adds the parameter reference](#step-1-add-the-parameter-reference) to the Bicep parameter file.
1. The developer [selects the parameter file](#step-2-select-the-parameter-file) for the GitOps tool.
1. The developer commits the changes and [verifies the deployment](#step-3-deploy-and-verify).

The examples in this guide use the `app` deployment namespace and a Secret named `database-credentials` with a `password` key.

## Step 1: Add the parameter reference

In `app.bicep`, declare a secure string without a default value. Use this parameter where the Application needs the credential:

```bicep
@secure()
param databasePassword string
```

In `app.bicepparam`, link the template and bind the parameter to the Secret's `password` key:

```bicep
using './app.bicep'

param databasePassword = externalInput('radius.secretKeyRef', {
  name: 'database-credentials'
  key: 'password'
})
```

Keep ordinary, non-sensitive parameter assignments in the same file. The Secret must be in the same namespace as the `DeploymentTemplate`. A reference can't select a Secret in another namespace.

## Step 2: Select the parameter file

Each GitOps tool selects the parameter file and the deployment namespace differently:

{{< tabs "Argo CD" "Flux" >}}

{{% codetab %}}

The Radius plugin uses the parameter file next to each Bicep file that has the same name. Place `app.bicepparam` in the same directory as `app.bicep`:

```text
.
├── app.bicep
└── app.bicepparam
```

If `app.parameters.json` also exists in that directory, the plugin uses it instead of `app.bicepparam`, and the Secret reference is ignored. Remove the JSON parameter file.

The deployment namespace is the Argo CD Application's `destination.namespace`. See [Next steps]({{< ref "/integrations/gitops/argocd#next-steps" >}}) in the Argo CD installation guide.

{{% /codetab %}}

{{% codetab %}}

Select the parameter file with `params` in `radius-gitops-config.yaml`:

```yaml
config:
  - name: app.bicep
    params: app.bicepparam
    namespace: app
    resourceGroup: default
```

The deployment namespace is the entry's `namespace` field. See [Configure the repository]({{< ref "/integrations/gitops/flux#step-1-configure-the-repository" >}}) in the Flux guide.

{{% /codetab %}}

{{< /tabs >}}

## Step 3: Deploy and verify

Commit and push the updated Bicep and parameter files, along with `radius-gitops-config.yaml` if you use Flux. After the GitOps tool syncs the new revision, check that the `DeploymentTemplate` is ready:

```bash
kubectl get deploymenttemplates -n app
```

If the deployment fails while reading an input, see [Troubleshoot Secret inputs](#troubleshoot-secret-inputs).

## Set up Secret access

Platform operators complete this setup before the Application is deployed. It grants Radius read access to approved Secrets only, and provisions the Secret in the deployment namespace. The examples assume that the Radius controller is installed in `radius-system`.

### Grant access to approved Secrets

Create the deployment namespace before setting up its Secrets and permissions:

```bash
kubectl create namespace app --dry-run=client -o yaml | kubectl apply -f -
```

Save the following as `radius-secret-inputs.yaml`. It creates the `radius-deployer` service account in the deployment namespace and grants the reader and controller their permissions. The Radius controller checks that this account exists, then impersonates it to read the Secret. If a read fails, the controller doesn't retry with its own permissions.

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

Replace every `app` namespace with your deployment namespace, and replace `radius-system` with your Radius installation namespace. For a custom installation, check which service account the controller uses.

{{% alert title="⚠️ Grant least privilege" color="warning" %}}
Add only approved Secrets to `resourceNames`. GET permission allows access to the whole Secret, including all of its keys. Anyone who can change the Bicep parameter files in the watched repository can reference any Secret listed here, so grant access only to Secrets that those authors are trusted to use. The reader doesn't need `list` or `watch` permissions.
{{% /alert %}}

Apply the manifest:

```bash
kubectl apply -f radius-secret-inputs.yaml
```

### Provision the Secret

Create `database-credentials` with a `password` key in the deployment namespace by using [External Secrets Operator](https://external-secrets.io/), [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets), or your existing process. Keep credentials out of Bicep and parameter files. Kubernetes Secrets use base64 encoding, which isn't encryption, so you must still protect cluster access and storage.

Radius reads the Secret from the cluster and doesn't decrypt files in your repository. Manage the Secret separately from the Radius deployment:

- **Argo CD:** Sync the `ExternalSecret`, `SealedSecret`, or other Secret source with a separate Argo CD Application, or provision it outside Argo CD.
- **Flux:** You can also use [SOPS with Flux](https://fluxcd.io/flux/guides/mozilla-sops/). Configure decryption on a Flux `Kustomization` that applies the encrypted Secret. The Flux `GitRepository` can stay in `flux-system`, but the Secret must exist in the deployment namespace.

With an external or sealed Secret, wait for its operator to create the Kubernetes Secret before deploying.

## Troubleshoot Secret inputs

If a Secret or key is missing, access is denied, or a value is invalid, Radius reports a failure before starting a new deployment and retries with backoff. Previously deployed resources stay unchanged when an input lookup fails. Correct the provisioning or permissions and wait for a retry. Radius doesn't substitute a default or plaintext value.

Check the `DeploymentTemplate` status and events for these diagnostics:

| Diagnostic | What to check |
| --- | --- |
| `SecretInputUnavailable` | Check that the `radius-deployer` account and the Secret and key exist in the deployment namespace. Check the controller's GET and impersonation permissions and the reader's Secret GET permission. Missing and denied reads report the same diagnostic so that protected details aren't disclosed. |
| `SecretInputConflict` | Remove any literal value or template default that conflicts with the referenced parameter. |
| `SecretInputInvalid` | Check the secure string declaration, the reference syntax, value constraints, UTF-8 encoding, and input size limits. |
| `deployment operation failed; inspect restricted engine diagnostics and retry` | The input was submitted, but the deployment failed. Keep engine diagnostics restricted because they may contain sensitive downstream data. |

With Argo CD, if the `DeploymentTemplate` has no Secret reference, check that no `app.parameters.json` file is next to `app.bicep`.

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
