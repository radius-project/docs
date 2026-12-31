---
type: docs
title: "How to configure internal component authorization"
linkTitle: "Internal authorization"
description: "Configure DryRun and Enforce modes for Radius internal component authorization, switch between modes, and prepare Environments, GitOps, and cloud credentials"
weight: 700
no_list: true
tags: "Security, Authorization, RBAC, Operations"
---

Internal component authorization authenticates calls between the control plane and the Deployment Engine (`bicep-de`), enforces per-operation execution approvals in UCP, and replaces standing `cluster-admin` privileges with per-Environment Kubernetes identities and brokered cloud credentials.

{{% alert title="Internal component authorization vs. user-facing Radius RBAC" color="info" %}}
Internal component authorization (`global.rbac.dryRun` and `global.rbac.enabled`; runtime `authorization.mode` `off`, `dryRun`, or `enforce`) secures traffic, credentials, and execution **between Radius components**. User-facing Radius RBAC (`Disabled`, `DryRun`, `Enforce`) is separate: it evaluates user and workload access defined with [`Radius.Core/roleDefinitions`]({{< ref "/reference/resources/radius.core/2025-08-01-preview/roledefinitions" >}}), [`Radius.Core/roleAssignments`]({{< ref "/reference/resources/radius.core/2025-08-01-preview/roleassignments" >}}), and [`rad auth`]({{< ref "rad_auth" >}}).
{{% /alert %}}

## Modes at a glance

Set at most one of the two flags. Setting both `global.rbac.dryRun=true` and `global.rbac.enabled=true` fails Helm chart rendering.

| Mode | Helm configuration | Runtime `authorization.mode` | Behavior |
| --- | --- | --- | --- |
| **Off** (default) | `global.rbac.enabled=false`<br>`global.rbac.dryRun=false` | `off` | No `cert-manager`, component tokens, or execution approvals. Components use standing credentials and shared stores. |
| **DryRun** | `global.rbac.dryRun=true` | `dryRun` | Internal authentication and execution-approval previews run but never block. Would-deny decisions are logged as `authzWouldDeny` and `Execution approval preview` (`wouldIssue=false`, `authzCaller`, `authzReason`, `authzFields`). Standing credentials and stores remain. |
| **Enforce** | `global.rbac.enabled=true` | `enforce` | Rejects failed component checks, requires per-operation UCP execution records, deploys templates with per-Environment Kubernetes identities, and isolates provider stores, queues, databases, and cloud credentials. |

### Automatic Deployment Engine configuration

`DryRun` and `Enforce` turn on internal authentication for all five components: `ucp`, `applications-rp`, `dynamic-rp`, `controller`, and `bicep-de`. Deployment Engine `v0.63.0` (the chart's default image tag) ships the required token protocol.

- **`de.internalAuth.enabled` is deprecated.** Don't set it. A value set on the command line or saved in release values must match the global mode; clear it with `rad upgrade kubernetes --set de.internalAuth.enabled=null`.
- **Protocol v1:** [`rad install kubernetes`]({{< ref "rad_install_kubernetes" >}}), [`rad upgrade kubernetes`]({{< ref "rad_upgrade_kubernetes" >}}), and [`rad rollback kubernetes`]({{< ref "rad_rollback_kubernetes" >}}) reject charts or revisions whose `Chart.yaml` lacks `radius.io/internal-auth-protocol: "1"`.
- **Image overrides:** Per-component image or tag overrides on `ucp`, `rp`, `dynamicrp`, and `controller` are rejected; use `global.imageRegistry` and `global.imageTag`. Overriding `de.image` or `de.tag` is allowed with an unverified-pairing warning; the custom image must implement internal auth protocol v1 and UCP's credential-broker and execution contracts.

## Enable DryRun or Enforce

### Prerequisites

Both modes require `cert-manager` v1.20.0 or later (CRDs, controller, and webhook). `rad install kubernetes` and `rad upgrade kubernetes` install and verify it automatically. For direct `helm` installs, install it before installing or upgrading the Radius chart.

### Install Radius with DryRun or Enforce

```bash
# Audit component calls and preview execution approvals
rad install kubernetes --set global.rbac.dryRun=true

# Enforce
rad install kubernetes --set global.rbac.enabled=true
```

### Certificate and TLS options

By default, Radius issues SPIFFE server TLS certificates through `cert-manager`. Set these at install or upgrade:

| Setting | Value | Behavior |
| --- | --- | --- |
| `global.rbac.tls.provider` | `radius` (default) | SPIFFE server TLS (`spiffe://<trustDomain>/ns/<namespace>/sa/<receiver>`; `global.rbac.spiffe.trustDomain` defaults to `radius.internal`). Server certificates at `/var/run/radius/spiffe`, public `ca.crt` at `/var/run/radius/ca`. |
| `global.rbac.tls.provider` | `external` (`--tls-provider external`) | Internal listeners serve HTTP behind your authenticated encryption; UCP's aggregated API on port `9443` keeps its HTTPS certificate. You must meet the [External TLS operator contract]({{< ref "/management/internal-authorization/external-tls" >}}). |
| `global.rbac.certificates.mode` | `selfSigned` (default) | Bootstraps separate `radius-ca` and `radius-apiserver-ca` CAs (only `radius-apiserver-ca` with the `external` provider). |
| `global.rbac.certificates.mode` | `caSecret` | Your CA via `--ca-secret`, or `--ca-cert` with `--ca-key`. `--ca-bundle` applies only to `issuerRef`. |
| `global.rbac.certificates.mode` | `issuerRef` | External `cert-manager` issuer (`--cert-issuer` plus `--ca-bundle`). Operator `CertificateRequest` approval is limited to the release namespace and the single expected SAN. |

## Switch between modes

### Promote DryRun to Enforce

1. Run your Applications, recipes, and GitOps pipelines in `DryRun`. Check component logs for `authzWouldDeny` and `Execution approval preview` (`wouldIssue=false`, `authzCaller`, `authzReason`, `authzFields`), and fix missing namespace `RoleBinding`s, GitOps mappings, or `dynamicrp.ownedResourceTypes` entries.
1. Save the `token` field from the latest UCP log entry `Published the non-enforce execution mode latch` as `LATCH_TOKEN`. Each `Off` or `DryRun` UCP start replaces the token, so no non-Enforce UCP may start after you record it.
1. Stop all non-Enforce UCP instances and wait for work they already forwarded to resource providers and workers to finish. Stopping UCP doesn't retract dispatched work.
1. Upgrade. Set `global.rbac.dryRun=false` explicitly because `rad upgrade kubernetes` merges saved release values:

   ```bash
   rad upgrade kubernetes \
     --set global.rbac.dryRun=false \
     --set global.rbac.enabled=true \
     --set "ucp.executionModeFence.confirmNonEnforceStopped=$LATCH_TOKEN"
   ```

UCP activates `Enforce` only after the token matches and live `providerRevocation` verification succeeds. Until then, internal execution mutation APIs return `503 AuthorizationUnavailable`; the read-only `/internal/execution/status` route stays available to authenticated component callers. If the token is missing or stale, UCP logs `Execution APIs stay closed until every non-enforce UCP has stopped` with the current `token`. Confirm it with `rad upgrade kubernetes --set "ucp.executionModeFence.confirmNonEnforceStopped=<token>"`.

### Switch from DryRun or Enforce to Off

```bash
rad upgrade kubernetes --set global.rbac.enabled=false --set global.rbac.dryRun=false
```

`Off` keeps `radius-ca`, `radius-apiserver-ca`, `radius-selfsigned-bootstrap`, the public trust Secrets, the `radius-certificate-bootstrap` journal, and `cert-manager` so you can re-enable later. [`rad uninstall kubernetes`]({{< ref "/installation/uninstall" >}}) (with or without `--purge`) removes the retained certificate material.

### Enable DryRun or Enforce from Off

- **Previously enabled with `selfSigned`, journal and CAs intact:** Re-enable in place with `rad upgrade kubernetes` or `rad install kubernetes --reinstall` (`rad` stages UCP through `radius-apiserver-transition`). `rad rollback kubernetes` can't re-enable from `Off`. An `Off` UCP also publishes a latch, so for `Enforce`, confirm the latest token as in [Promote DryRun to Enforce](#promote-dryrun-to-enforce).
- **Never enabled, or `caSecret`/`issuerRef`:** In-place enablement isn't supported. Run `rad uninstall kubernetes --purge` (deletes stored Radius data), then a fresh `rad install kubernetes` with `DryRun` or `Enforce`.

### Switch TLS providers or rotate CAs

- **Change TLS provider:** `rad upgrade kubernetes --tls-provider <radius|external> --confirm-tls-provider-outage`. Requires `DryRun` or `Enforce`, can't change the mode in the same upgrade, and stops every Radius workload until the new provider is verified. Switching from `external` to `radius` supports only `selfSigned`; `caSecret` and `issuerRef` can't switch back ([`radius-project/radius#14047`](https://github.com/radius-project/radius/issues/14047)). `--recover-tls-provider-transition` abandons an interrupted transition that is still stopping workloads; once it starts applying the new release, rerun the same `rad upgrade kubernetes` selection to finish. With `--reset-values`, restate any stored TLS provider.
- **Rotate CAs:** Step through `--ca-rotation-phase` (`publish`, `adopt`, `issue`, `retire`, or `recover` before issuance). Each phase waits for component loaded-trust reports. Internal-CA rotation stays gated on Deployment Engine loaded-trust reporting ([`radius-project/radius#14047`](https://github.com/radius-project/radius/issues/14047)).

## What changes for users and operators

### Direct CLI and API commands

Direct writes (`rad init`, `rad env create`, `rad resource create`, `rad resource delete`, `listSecrets`, direct Application creation) get single-resource `direct` execution records automatically. With namespaces and `RoleBinding`s in place, they behave the same in `Enforce` as in `Off`.

### Namespaces and RoleBindings

In `Enforce`, `bicep-de` loses standing `cluster-admin`. Template deployments run as a per-Environment `ServiceAccount` `radius-template-<hash>` in `radius-deployers` (`global.rbac.identities.templateNamespace`), where `<hash>` is the first 20 hex characters of the SHA-256 of the lowercased Environment resource ID. For example, `dev` in Resource Group `default` gives `8816ee8b8f751ae8e365`:

```bash
printf '%s' '/planes/radius/local/resourcegroups/default/providers/radius.core/environments/dev' \
  | shasum -a 256 | cut -c1-20
```

List existing template `ServiceAccount`s:

```bash
kubectl get serviceaccounts -n radius-deployers \
  -o 'custom-columns=NAME:.metadata.name,ENVIRONMENT:.metadata.annotations.radius\.dev/environment'
```

Radius creates `RoleBinding/radius-template` (to `ClusterRole/radius-template`) **only** in namespaces it created for that Environment:

| Workflow | Behavior in `Enforce` |
| --- | --- |
| `rad init` / `rad init --full` (`rad initialize`, in-cluster) | Creates `RoleBinding/radius-template-<hash>` in the selected existing namespace (`default` for plain `rad init`) with your Kubernetes credentials. Fails if the namespace is missing, or if you can't create `RoleBinding`s there (the error names the `ClusterRole`, `ServiceAccount`, and namespace to bind). On a remote target cluster, reminds you to create the `RoleBinding` there. |
| `rad env create` (`rad environment create`) or Bicep `Radius.Core/environments` | Never creates the `Namespace` or `RoleBinding`. Create both first, or Radius rejects the Environment with HTTP 400 naming the missing binding and `ServiceAccount`. |
| Legacy `Applications.Core/environments` and `<env-ns>-<app>` namespaces | Creates and binds missing namespaces, **except** pre-existing (such as `default`), unowned, or deleted-and-recreated (new UID) namespaces, and an `extension kubernetes` resource deployed in parallel in the template that creates a new `Applications.Core` Environment. Pre-bind these or deployments fail with `Forbidden`. |

Before `rad env create` or a `Radius.Core/environments` deployment, create the namespace and binding:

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

Other `Enforce` identity rules:

- **Kubernetes-only templates:** Templates with only `extension kubernetes` resources must still declare or reference an Environment (directly or through an Application) so Radius can pick its `ServiceAccount`.
- **Allowed resources:** `ClusterRole/radius-template` permits standard Kubernetes workloads, namespaced `roles` and `rolebindings` (no `escalate` or `bind`), Contour `httpproxies`, CSI `secretproviderclasses`, Dapr `components`, and Gateway API `httproutes`, `tlsroutes`, `tcproutes`, and `udproutes` (`get`, `create`, `patch`, `delete`). Add CRD permissions with `global.rbac.identities.templateAdditionalRules`.
- **Kubernetes recipes:** Approved recipes run as `ServiceAccount/radius-recipe` with `global.rbac.identities.recipeClusterRole` (`cluster-admin` by default).

### Pod Security labels and control-plane isolation

Applies in `DryRun` and `Enforce`:

- **Pod Security labels:** Radius adds Pod Security labels (`global.rbac.podSecurityLevel`: `baseline` by default, or `restricted`) to namespaces it creates or updates: `warn` and `audit` in `DryRun`, plus `enforce` in `Enforce`. Labels stay after switching to `Off`.
- **Namespace isolation:** Environments, Applications, Secret references, and `Applications.Core/secretStores` targeting the control-plane namespace (`radius-system` by default, unless they deploy to a separate `global.targetCluster`) or `kube-system`, `kube-public`, or `kube-node-lease` are rejected with `AdmissionPolicyDenied` in `Enforce` and logged as would-deny in `DryRun`. Template identities also refuse any `kube-` prefixed namespace. On Kubernetes 1.30+, the `radius-control-plane-isolation` and `radius-control-plane-secrets` `ValidatingAdmissionPolicy` resources enforce this too.

### GitOps deployments

`DeploymentTemplate` and [Flux]({{< ref "/integrations/gitops/flux" >}}) reconciliation is **deny-by-default** in `Enforce` and logs would-deny previews in `DryRun`:

- **`DeploymentTemplate` namespaces:** Map each in `global.rbac.namespaceMappings.<namespace>` with a positive integer `revision`, canonical `resourceGroups` IDs (such as `/planes/radius/local/resourceGroups/default`), and exact `environments` IDs. Increment `revision` on every edit. To revoke a namespace, keep its key with empty lists and a higher `revision`; don't delete the key.
- **Flux `GitRepository` sources:** Register each in `global.rbac.gitopsSources` with `namespace`, `name`, exact `url` (including any `.git` suffix), `revision`, and allowed `destinations` (target namespaces). `Enforce` rejects `spec.include` and escaped or interpolated Bicep paths, and never auto-prunes removed templates. `DryRun` only logs these; it still applies each revision and deletes `DeploymentTemplate`s removed from the repository configuration.
- **Secret-backed parameters and deletion:** `Enforce` refuses `spec.parameterReferences` ([Secret-backed parameters]({{< ref "/integrations/gitops/secret-parameters" >}})). Deleting a `DeploymentTemplate` deletes its recorded Radius-plane outputs through UCP.

Example Helm values:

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

`dynamic-rp` automatically owns `Radius.AI`, `Radius.Compute`, `Radius.Data`, `Radius.Messaging`, `Radius.Security`, and `Radius.Storage`. In `Enforce`, add each [custom Resource Type]({{< ref "/extensibility/resource-types" >}}) registered with `rad resource-type create` to `dynamicrp.ownedResourceTypes`:

```bash
rad upgrade kubernetes --set 'dynamicrp.ownedResourceTypes={MyCompany.Resources/widgets}'
```

### Cloud credentials, recipes, databases, and remote target clusters

In `Enforce`, standing cloud and cluster credentials live only in `ucp`:

- **Credential brokering:** Only `ucp` mounts [Azure Workload Identity]({{< ref "/aws-and-azure/cloud-providers/azure-workload-identity" >}}), [AWS IRSA]({{< ref "/aws-and-azure/cloud-providers/aws-irsa" >}}), or a remote `global.targetCluster` kubeconfig. `applications-rp`, `dynamic-rp`, and `bicep-de` get per-operation credentials from UCP's broker (`aws`, `azure`, `kubernetes`).
- **Private Bicep registries:** [`Radius.Core/bicepSettings`]({{< ref "/reference/resources/radius.core/2025-08-01-preview/bicepsettings" >}}) must use `BasicAuth` (`basicAuthentication`), not `AzureWI` or `AwsIrsa`.
- **Terraform `azurerm`:** Fails closed; the Azure broker issues Azure Resource Manager (ARM) tokens only.
- **AWS IAM access keys:** Brokered through STS `GetFederationToken`. Use [AWS IRSA]({{< ref "/aws-and-azure/cloud-providers/aws-irsa" >}}) on `ucp` if recipes need `iam:*` or `sts:AssumeRole`.
- **Database:** External PostgreSQL (`database.external.host`) works in `Off` and `DryRun` only; `Enforce` rejects it.
- **Remote target clusters (`global.targetCluster.enabled=true`):** A `cluster-admin` kubeconfig bootstraps `radius-recipe`, `radius-deployers`, `ClusterRole/radius-template`, and per-Environment `ServiceAccount`s on the target. A least-privilege kubeconfig returns `503 TargetClusterNotReady`, naming missing objects and verbs, until an administrator provisions them (retried every 10 seconds). Pre-existing target namespaces still need `RoleBinding/radius-template`.

## Next steps

Using `--tls-provider external` (`global.rbac.tls.provider=external`) with a service mesh or network encryption layer? Review the [External TLS operator contract]({{< ref "/management/internal-authorization/external-tls" >}}) before enabling `DryRun` or `Enforce`.

{{< button text="External TLS operator contract" page="/management/internal-authorization/external-tls" >}}
