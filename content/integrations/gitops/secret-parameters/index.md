---
type: docs
title: "How to configure Secret access for GitOps deployments"
linkTitle: "Configure Secret access"
description: "Set up namespace-local Secret permissions and troubleshoot Secret-backed deployment parameters"
weight: 110
---

As a platform operator, use this guide to let Radius read approved Kubernetes Secrets for GitOps deployments. Set up access and provision the Secret before an Application developer follows the [Secret-backed parameter workflow]({{< ref "/integrations/gitops#use-secret-backed-parameters" >}}).

The examples use the `app` deployment namespace, a Secret named `database-credentials` with a `password` key, and a Radius controller installed in `radius-system`.

## Before you begin

Use matching versions of the Radius controller and CRDs. Upgrade them together before creating objects that use references. Do not run mixed controller versions or downgrade while those objects exist. See [migration guidance]({{< ref "/integrations/gitops#migrate-existing-literal-inputs" >}}) before changing an existing installation.

Only trusted authors should be able to register or change a watched `GitRepository` containing `radius-gitops-config.yaml`: Radius can deploy the templates they supply. Platform operators must also trust those templates. A source in `flux-system` can deploy to another namespace, such as `app`.

The reader's RBAC permissions limit which Secrets it can read in the destination namespace. They do not control which sources can deploy there or provide isolation from hostile tenants. All deployment authors targeting that namespace share its approved Secret access. Templates can also expose credentials through the resources they create. Control who can change sources, templates, destination namespaces, service accounts, and RBAC.

## Grant access to approved Secrets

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

Replace every `app` namespace above with your deployment namespace. Replace the controller subject's `radius-system` namespace with your Radius installation namespace. For a custom installation, check which service account the controller uses. Add only approved Secrets to `resourceNames`. GET permission allows access to the whole Secret, including all its keys. The reader does not need Secret list/watch permissions.

Apply the manifest as a platform operator:

```bash
kubectl apply -f radius-secret-inputs.yaml
```

## Provision the Secret

Use [SOPS with Flux](https://fluxcd.io/flux/guides/mozilla-sops/), [External Secrets Operator](https://external-secrets.io/), [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets), or your existing process to create `database-credentials` with a `password` key in `app`. Keep credentials out of Bicep and parameter files. Kubernetes Secrets use base64 encoding, which is not encryption. Operators must still protect cluster access and storage.

Radius does not decrypt files in raw Flux source artifacts. With SOPS, configure Flux decryption on a `Kustomization` that applies the encrypted Secret. With an external or sealed Secret, wait for its operator to create the Kubernetes Secret. The Radius source can stay in `flux-system`, but the Secret must exist in the destination namespace. References cannot select a Secret in another namespace.

Once access and the Secret are ready, the Application developer can [add the parameter reference]({{< ref "/integrations/gitops#step-2-add-the-parameter-reference" >}}).

## Check rotation and input status

Rotate the credential through the tool that provisions it. Ready deployments check for changes on a 60-second baseline with up to 20% jitter. Active deployments, retry backoff, and controller load can delay when the new value takes effect, so this interval is not a rotation deadline. You cannot configure the polling interval through a user-facing setting.

Radius uses Secret UID/resourceVersion metadata to detect changes. Updating only the metadata or recreating the Secret can trigger another deployment. If inputs change during a deployment, Radius handles them after that operation finishes. `status.attemptedInputRevision` records the attempt. `status.appliedInputRevision` advances after both deployment and output tracking succeed:

```bash
kubectl get deploymenttemplate app.bicep -n app \
  -o jsonpath='{.status.attemptedInputRevision}{"\n"}{.status.appliedInputRevision}{"\n"}'
```

Radius does not take ownership of externally provisioned Secrets. Removing a reference or deleting a deployment leaves those Secrets in place. Use their provisioning tool to manage retention.

## Troubleshoot Secret inputs

If a Secret or key is missing, access is denied, or a value is invalid, Radius fails before starting a new deployment and retries with backoff. A failed input lookup leaves previously deployed resources unchanged. Fix the provisioning or permissions and wait for a retry. Radius does not substitute a default or plaintext value.

A key with an empty value supplies an empty string if the template's constraints allow it; a missing key fails. Radius preserves whitespace and rejects invalid UTF-8 or values that violate secure-string constraints. You can use up to 64 references, with a limit of 64 KiB per value and 256 KiB across all resolved inputs.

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
