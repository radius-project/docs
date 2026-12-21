---
type: docs
title: "How to configure internal component authorization"
linkTitle: "Internal authorization"
description: "Configure DryRun and Enforce modes for Radius internal component authorization, switch between modes, and prepare Environments, GitOps, and cloud credentials"
weight: 700
no_list: true
tags: "Security, Authorization, RBAC, Operations"
---

Radius internal component authorization authenticates service-to-service calls across the control plane and Deployment Engine (`bicep-de`), enforces per-operation execution approvals in UCP, and replaces standing `cluster-admin` privileges with per-Environment Kubernetes identities and brokered cloud credentials.

{{% alert title="Internal component authorization vs. user-facing Radius RBAC" color="info" %}}
Internal component authorization (`global.rbac.dryRun` and `global.rbac.enabled`, reported as runtime `authorization.mode`: `off`, `dryRun`, or `enforce`) secures communication, credentials, and execution boundaries **between Radius components**. It is distinct from user-facing Radius RBAC (`Disabled`, `DryRun`, and `Enforce`), which evaluates user and workload access policies defined with [`Radius.Core/roleDefinitions`]({{< ref "/reference/resources/radius.core/2025-08-01-preview/roledefinitions" >}}), [`Radius.Core/roleAssignments`]({{< ref "/reference/resources/radius.core/2025-08-01-preview/roleassignments" >}}), and [`rad auth`]({{< ref "rad_auth" >}}).
{{% /alert %}}

## Modes at a glance

Set at most one global Helm flag when installing or upgrading Radius. Setting both `global.rbac.dryRun=true` and `global.rbac.enabled=true` fails Helm chart rendering.

| Mode | Helm configuration | Runtime `authorization.mode` | Behavior |
| --- | --- | --- | --- |
| **Off** (default) | `global.rbac.enabled=false`<br>`global.rbac.dryRun=false` | `off` | No `cert-manager` requirement, component tokens, or UCP execution approvals. Components use standing credentials and shared stores. |
| **DryRun** | `global.rbac.dryRun=true` | `dryRun` | Enables internal authentication across Radius and `bicep-de` plus UCP execution-approval previews. Logs would-deny decisions (`authzWouldDeny` and `Execution approval preview` with `wouldIssue=false`, `authzCaller`, `authzReason`, `authzFields`) without blocking requests, while components keep standing credentials and stores. |
| **Enforce** | `global.rbac.enabled=true` | `enforce` | Rejects failed component checks, enforces per-operation UCP execution records, deploys templates with per-Environment Kubernetes identities, and isolates provider stores, queues, databases, and cloud credentials. |

### Automatic Deployment Engine configuration

Enabling `DryRun` or `Enforce` automatically turns on internal authentication across all five control-plane components: `ucp`, `applications-rp`, `dynamic-rp`, `controller`, and `bicep-de` (supported by the token protocol shipped in Deployment Engine `v0.63.0`, including the chart's default image tag).

- **Deprecated `de.internalAuth.enabled` value:** You no longer need to pass `de.internalAuth.enabled`. If set on the command line or stored in Helm release values from an earlier installation, it must match the global mode. Clear a saved override during upgrade with `rad upgrade kubernetes --set de.internalAuth.enabled=null`.
- **Protocol v1 compatibility:** Active modes require Helm charts and revisions annotated with `radius.io/internal-auth-protocol: "1"` in `Chart.yaml`. [`rad install kubernetes`]({{< ref "rad_install_kubernetes" >}}), [`rad upgrade kubernetes`]({{< ref "rad_upgrade_kubernetes" >}}), and [`rad rollback kubernetes`]({{< ref "rad_rollback_kubernetes" >}}) reject charts or revisions that lack this annotation.
- **Image overrides:** In `DryRun` and `Enforce`, per-component image or tag overrides on `ucp`, `rp`, `dynamicrp`, and `controller` are rejected; use `global.imageRegistry` and `global.imageTag` instead. Overriding `de.image` or `de.tag` remains allowed with an unverified-pairing warning, and the custom Deployment Engine image must implement internal auth protocol v1 alongside UCP's credential-broker and execution contracts.

## Enable DryRun or Enforce

### Prerequisites

Both `DryRun` and `Enforce` require `cert-manager` v1.20.0 or later (CRDs, controller, and webhook):

- **`rad install kubernetes` and `rad upgrade kubernetes`** install and verify `cert-manager` automatically.
- **Direct `helm` installations** require installing `cert-manager` v1.20.0 or later in the cluster before installing or upgrading the Radius chart.

### Install Radius with DryRun or Enforce

Install a new control plane in `DryRun` mode to audit component calls and preview execution approvals before enforcing them:

```bash
rad install kubernetes --set global.rbac.dryRun=true
```

Install a new control plane directly in `Enforce` mode:

```bash
rad install kubernetes --set global.rbac.enabled=true
```

### Certificate and TLS options

By default, Radius provisions SPIFFE server TLS certificates through `cert-manager`. You can customize certificate issuance and transport encryption when installing or upgrading:

| Setting | Options | Summary |
| --- | --- | --- |
| `global.rbac.tls.provider` | `radius` (default) | Uses SPIFFE server TLS (`spiffe://<trustDomain>/ns/<namespace>/sa/<receiver>`, where `global.rbac.spiffe.trustDomain` defaults to `radius.internal`) with server certificates at `/var/run/radius/spiffe` and public `ca.crt` at `/var/run/radius/ca`. |
| `global.rbac.tls.provider` | `external` (`--tls-provider external`) | Serves internal component listeners over HTTP behind customer-provided authenticated encryption, while UCP's aggregated API on port `9443` keeps its HTTPS certificate. Requires fulfilling the [External TLS operator contract]({{< ref "/management/internal-authorization/external-tls" >}}). |
| `global.rbac.certificates.mode` | `selfSigned` (default) | Bootstraps independent `radius-ca` and `radius-apiserver-ca` certificate authorities (only `radius-apiserver-ca` with the `external` TLS provider). |
| `global.rbac.certificates.mode` | `caSecret` | Uses a customer-supplied CA (`--ca-secret`, or `--ca-cert` with `--ca-key`). `--ca-bundle` applies only to `issuerRef`. |
| `global.rbac.certificates.mode` | `issuerRef` | Uses an external `cert-manager` issuer (`--cert-issuer` plus `--ca-bundle`), with operator `CertificateRequest` approval restricted to the release namespace and the single expected SAN. |

## Switch between modes

### Promote DryRun to Enforce

1. Exercise your Applications, recipes, and GitOps pipelines in `DryRun`, then inspect component logs for `authzWouldDeny` and `Execution approval preview` entries (`wouldIssue=false`, `authzCaller`, `authzReason`, `authzFields`). Resolve any missing namespace `RoleBinding`s, GitOps mappings, or `dynamicrp.ownedResourceTypes` entries first.
1. Record the latch token (`LATCH_TOKEN`) from the most recent UCP startup log entry `Published the non-enforce execution mode latch` (the `token` field). Every UCP start in `Off` or `DryRun` publishes a new token that replaces the previous one, so use the latest entry and make sure no further non-Enforce UCP starts before the upgrade.
1. Stop all non-Enforce UCP instances and wait for all work they forwarded to resource providers and workers to finish. Stopping UCP does not retract work it already dispatched.
1. Upgrade Radius, explicitly setting `global.rbac.dryRun=false` because `rad upgrade kubernetes` merges saved release values:

   ```bash
   rad upgrade kubernetes \
     --set global.rbac.dryRun=false \
     --set global.rbac.enabled=true \
     --set "ucp.executionModeFence.confirmNonEnforceStopped=$LATCH_TOKEN"
   ```

UCP activates `Enforce` only after the latch token matches and live `providerRevocation` verification succeeds. Until then, UCP's internal execution mutation APIs return `503 AuthorizationUnavailable`, while the read-only internal execution status route (`/internal/execution/status`, which still requires an authenticated component caller) stays available. If the token is missing or stale, the Enforce UCP logs `Execution APIs stay closed until every non-enforce UCP has stopped` with the latch's current `token`; confirm that token with another `rad upgrade kubernetes --set "ucp.executionModeFence.confirmNonEnforceStopped=<token>"`.

### Switch from DryRun or Enforce to Off

Disable internal component authorization in place:

```bash
rad upgrade kubernetes --set global.rbac.enabled=false --set global.rbac.dryRun=false
```

Switching to `Off` retains `radius-ca`, `radius-apiserver-ca`, `radius-selfsigned-bootstrap`, the public trust Secrets, the `radius-certificate-bootstrap` journal, and `cert-manager` so you can re-enable authorization later. Run [`rad uninstall kubernetes`]({{< ref "/installation/uninstall" >}}) (with or without `--purge`) to remove retained certificate material.

### Enable DryRun or Enforce from Off

- **Previously enabled `selfSigned` installations:** If an earlier enabled installation used `selfSigned` certificates and left its bootstrap journal and CAs intact, re-enable `DryRun` or `Enforce` in place with `rad upgrade kubernetes` or `rad install kubernetes --reinstall` (`rad` stages UCP through `radius-apiserver-transition`). `rad rollback kubernetes` cannot re-enable authorization from `Off`. A UCP that ran in `Off` also publishes a non-Enforce latch, so when the target is `Enforce`, record and confirm the latest latch token as described in [Promote DryRun to Enforce](#promote-dryrun-to-enforce).
- **Fresh `Off` or bring-your-own-certificate installations:** If authorization was never enabled on the installation, or if the installation used `caSecret` or `issuerRef`, in-place enablement is not supported. Run `rad uninstall kubernetes --purge` (which deletes stored Radius data) and perform a fresh `rad install kubernetes` with `DryRun` or `Enforce`.

### Switch TLS providers or rotate CAs

- **Change TLS provider (`radius` and `external`):** Run `rad upgrade kubernetes --tls-provider <radius|external> --confirm-tls-provider-outage`. The transition stops every Radius workload until the new provider is verified, requires `DryRun` or `Enforce`, and cannot change the authorization mode in the same upgrade. Switching from `external` to `radius` supports only `selfSigned` certificates; `caSecret` and `issuerRef` installations cannot switch back ([`radius-project/radius#14047`](https://github.com/radius-project/radius/issues/14047)). Use `--recover-tls-provider-transition` to abandon an interrupted transition that is still stopping workloads; once it begins applying the new release, finish it by rerunning the same `rad upgrade kubernetes` selection. When passing `--reset-values`, restate any stored TLS provider explicitly.
- **Rotate CAs:** Advance through `--ca-rotation-phase` (`publish`, `adopt`, `issue`, `retire`, or `recover` before issuance). Each phase waits for component loaded-trust reports; internal-CA rotation remains gated on Deployment Engine loaded-trust reporting ([`radius-project/radius#14047`](https://github.com/radius-project/radius/issues/14047)).

## What changes for users and operators

### Direct CLI and API commands

User-initiated direct writes (such as `rad init`, `rad env create`, `rad resource create`, `rad resource delete`, `listSecrets`, and direct Application creation) receive single-resource `direct` execution records from UCP automatically. Once your Kubernetes namespaces and `RoleBinding`s are in place, direct CLI commands work the same way in `Enforce` as in `Off`.

### Namespaces and RoleBindings

In `Enforce` mode, `bicep-de` no longer holds standing `cluster-admin` permissions. Instead, template deployments run as a per-Environment `ServiceAccount` named `radius-template-<hash>` in the `radius-deployers` namespace (`global.rbac.identities.templateNamespace`).

`<hash>` is the first 20 hexadecimal characters of the SHA-256 digest of the lowercased Environment resource ID. For example, for the `dev` Environment in the `default` Resource Group (`8816ee8b8f751ae8e365`):

```bash
printf '%s' '/planes/radius/local/resourcegroups/default/providers/radius.core/environments/dev' \
  | shasum -a 256 | cut -c1-20
```

To inspect `ServiceAccount`s that Radius has already created for existing Environments:

```bash
kubectl get serviceaccounts -n radius-deployers \
  -o 'custom-columns=NAME:.metadata.name,ENVIRONMENT:.metadata.annotations.radius\.dev/environment'
```

Radius automatically creates `RoleBinding/radius-template` (bound to `ClusterRole/radius-template`) **only** in namespaces that Radius itself created for that Environment. How you prepare namespaces depends on how you create the Environment:

| Workflow | Namespace and `RoleBinding` behavior in `Enforce` |
| --- | --- |
| `rad init` / `rad init --full` (`rad initialize`, in-cluster) | Automatically creates `RoleBinding/radius-template-<hash>` to `ClusterRole/radius-template` in the selected existing namespace (`default` for plain `rad init`) using your Kubernetes user credentials. If the namespace is missing, `rad init` fails and asks you to create it. If you lack RBAC to create `RoleBinding`s there, `rad init` fails and names the `ClusterRole`, `ServiceAccount`, and namespace an administrator must bind (see the example `RoleBinding` manifest below). On a remote target cluster, `rad init` reminds you to create the `RoleBinding` on the target cluster. |
| `rad env create` (`rad environment create`) or Bicep `Radius.Core/environments` | Never creates the Kubernetes `Namespace` or `RoleBinding`. You must create both beforehand, or Radius rejects the Environment with HTTP 400 naming the missing binding and `ServiceAccount`. |
| Legacy `Applications.Core/environments` and `<env-ns>-<app>` namespaces | Radius creates and binds missing namespaces automatically, **except** pre-existing namespaces (such as `default`), unowned namespaces, namespaces deleted and recreated with a new UID, or an `extension kubernetes` resource deployed in parallel in the same template that creates a new `Applications.Core` Environment. Pre-bind those namespaces or deployments fail with `Forbidden`. |

Before running `rad env create` or deploying a `Radius.Core/environments` resource in `Enforce`, create the target namespace and bind `ClusterRole/radius-template` to `radius-template-<hash>`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: dev
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: radius-template
  namespace: dev
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: radius-template
subjects:
  - kind: ServiceAccount
    name: radius-template-8816ee8b8f751ae8e365
    namespace: radius-deployers
```

Additional template and recipe identity rules in `Enforce`:

- **Kubernetes-only Bicep templates:** Templates containing only `extension kubernetes` resources must still declare or reference a Radius Environment (or an Application that references one) so Radius can select the Environment's `ServiceAccount`.
- **Supported resources and extra CRDs:** `ClusterRole/radius-template` permits standard Kubernetes workload resources, namespaced `roles` and `rolebindings` (without `escalate` or `bind`), Contour `httpproxies`, CSI `secretproviderclasses`, Dapr `components`, and Gateway API routes (`httproutes`, `tlsroutes`, `tcproutes`, and `udproutes` with `get`, `create`, `patch`, and `delete`). Grant extra CRD permissions through `global.rbac.identities.templateAdditionalRules`.
- **Kubernetes recipes:** Approved Kubernetes recipes run as `ServiceAccount/radius-recipe` using `global.rbac.identities.recipeClusterRole` (`cluster-admin` by default).

### Pod Security labels and control-plane isolation

In both `DryRun` and `Enforce`:

- **Pod Security Admission labels:** Radius applies additive Pod Security labels (`global.rbac.podSecurityLevel`, `baseline` by default, or `restricted`) to namespaces it creates or updates, setting `warn` and `audit` in `DryRun` and adding `enforce` in `Enforce`. Applied labels remain on namespaces even if Radius is later switched to `Off`.
- **Control-plane namespace isolation:** Environments, Applications, Secret references, and `Applications.Core/secretStores` that target the Radius control-plane namespace (`radius-system` by default, unless they deploy to a distinct `global.targetCluster`) or the Kubernetes system namespaces `kube-system`, `kube-public`, and `kube-node-lease` are rejected with `AdmissionPolicyDenied` in `Enforce` (and logged as would-deny in `DryRun`). Separately, per-Environment template identities refuse to deploy into any `kube-` prefixed namespace. On Kubernetes 1.30 and later, this isolation is also enforced by the `radius-control-plane-isolation` and `radius-control-plane-secrets` `ValidatingAdmissionPolicy` resources.

### GitOps deployments

GitOps reconciliation via `DeploymentTemplate` and [Flux]({{< ref "/integrations/gitops/flux" >}}) is **deny-by-default** in `Enforce` (and logs would-deny previews in `DryRun`):

- **Authorize `DeploymentTemplate` namespaces:** Configure `global.rbac.namespaceMappings.<namespace>` with a positive integer `revision`, canonical `resourceGroups` resource IDs (such as `/planes/radius/local/resourceGroups/default`), and exact `environments` resource IDs. Increment `revision` on every edit. To withdraw authority from a namespace, keep the namespace key with empty lists and a higher `revision` rather than deleting the key.
- **Authorize Flux `GitRepository` sources:** Register each repository in `global.rbac.gitopsSources` with its `namespace`, `name`, exact `url` (including any `.git` suffix), `revision`, and allowed `destinations` (target Kubernetes namespace names). In `Enforce`, Radius rejects `spec.include` and escaped or interpolated Bicep paths, and never auto-prunes removed templates. `DryRun` only logs these would-deny decisions: it still applies each revision and deletes `DeploymentTemplate`s removed from the repository configuration.
- **Secret-backed parameters and deletion:** `DeploymentTemplate` `spec.parameterReferences` ([Secret-backed parameters]({{< ref "/integrations/gitops/secret-parameters" >}})) are refused in `Enforce`. Deleting a `DeploymentTemplate` deletes its recorded Radius-plane outputs through UCP.

Example Helm values for authorizing a Flux repository and `app` deployment namespace:

```yaml
global:
  rbac:
    enabled: true
    namespaceMappings:
      app:
        revision: 1
        resourceGroups:
          - /planes/radius/local/resourceGroups/default
        environments:
          - /planes/radius/local/resourceGroups/default/providers/Radius.Core/environments/dev
    gitopsSources:
      - namespace: flux-system
        name: radius-flux-app
        url: https://github.com/my-org/my-app.git
        revision: 1
        destinations:
          - app
```

### Custom Resource Types

`dynamic-rp` owns the built-in `Radius.AI`, `Radius.Compute`, `Radius.Data`, `Radius.Messaging`, `Radius.Security`, and `Radius.Storage` namespaces automatically. In `Enforce` mode, any [custom Resource Type]({{< ref "/extensibility/resource-types" >}}) registered with `rad resource-type create` must also be listed in `dynamicrp.ownedResourceTypes`:

```bash
rad upgrade kubernetes --set 'dynamicrp.ownedResourceTypes={MyCompany.Resources/widgets}'
```

### Cloud credentials, recipes, databases, and remote target clusters

In `Enforce` mode, standing cloud and cluster credentials are consolidated in `ucp`:

- **Credential brokering:** Only `ucp` mounts [Azure Workload Identity]({{< ref "/aws-and-azure/cloud-providers/azure-workload-identity" >}}), [AWS IRSA]({{< ref "/aws-and-azure/cloud-providers/aws-irsa" >}}), or a remote `global.targetCluster` kubeconfig. `applications-rp`, `dynamic-rp`, and `bicep-de` request per-operation credentials from UCP's credential broker (`aws`, `azure`, and `kubernetes`).
- **Private Bicep recipe registries:** [`Radius.Core/bicepSettings`]({{< ref "/reference/resources/radius.core/2025-08-01-preview/bicepsettings" >}}) must authenticate with `BasicAuth` (`basicAuthentication`), not workload identity (`AzureWI`) or IRSA (`AwsIrsa`).
- **Terraform `azurerm` provider:** Fails closed in `Enforce` because UCP's Azure credential broker issues Azure Resource Manager (ARM) tokens only.
- **AWS IAM access keys:** Brokered through STS `GetFederationToken`. Use [AWS IRSA]({{< ref "/aws-and-azure/cloud-providers/aws-irsa" >}}) on `ucp` when recipes require `iam:*` actions or `sts:AssumeRole`.
- **Control-plane database:** External PostgreSQL (`database.external.host`) is supported in `Off` and `DryRun` only and is rejected in `Enforce`.
- **Remote target clusters (`global.targetCluster.enabled=true`):** A `cluster-admin` target kubeconfig automatically bootstraps `radius-recipe`, `radius-deployers`, `ClusterRole/radius-template`, and per-Environment `ServiceAccount`s on the target cluster. A least-privilege target kubeconfig returns `503 TargetClusterNotReady` naming the missing objects and verbs until an administrator provisions them (retried every 10 seconds), and pre-existing target namespaces still require `RoleBinding/radius-template`.

## Next steps

If you use `--tls-provider external` (`global.rbac.tls.provider=external`) with a service mesh or network encryption layer, review the [External TLS operator contract]({{< ref "/management/internal-authorization/external-tls" >}}) before enabling `DryRun` or `Enforce`.

{{< button text="External TLS operator contract" page="/management/internal-authorization/external-tls" >}}
