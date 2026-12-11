---
type: docs
title: "How to configure Secret access for GitOps deployments"
linkTitle: "Configure Secret access"
description: "Set up namespace-local Secret permissions and troubleshoot Secret-backed deployment parameters"
weight: 110
---

As a platform operator, grant Radius access to the Secrets an Application needs. Create the reader account and permissions, then provision the Secret before the Application developer [adds the parameter reference]({{< ref "/integrations/gitops#use-secret-backed-parameters" >}}).

The examples use the `app` deployment namespace, a Secret named `database-credentials` with a `password` key, and a Radius controller installed in `radius-system`.

## Grant access to approved Secrets

Create the destination namespace before setting up its Secrets and permissions:

```bash
kubectl create namespace app --dry-run=client -o yaml | kubectl apply -f -
```

Save the following as `radius-secret-inputs.yaml`. It creates the fixed `radius-deployer` service account in the `DeploymentTemplate` namespace and grants the reader and controller their permissions. The controller checks that the account exists, then impersonates it to make fresh Secret GET requests. If a read fails, the controller does not retry with its own Secret permissions. Platform operators manage this account.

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

## Troubleshoot Secret inputs

If a Secret or key is missing, access is denied, or a value is invalid, Radius reports a failure before starting a new deployment and retries with backoff. Previously deployed resources stay unchanged when an input lookup fails. Correct the provisioning or permissions and wait for a retry. Radius does not substitute a default or plaintext value.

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
