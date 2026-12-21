---
type: docs
title: "External TLS operator contract"
linkTitle: "External TLS contract"
description: "Operator security requirements when running Radius internal component authorization with global.rbac.tls.provider=external"
weight: 100
tags: "Security, Authorization, TLS, Service Mesh"
---

When you configure `--tls-provider external` (`global.rbac.tls.provider=external`) in `DryRun` or `Enforce` mode, Radius internal component listeners serve HTTP instead of SPIFFE TLS and rely on your service mesh, CNI tunnel, or network layer for authenticated encryption and workload identity. UCP's Kubernetes aggregated API endpoint on port `9443` continues to use its `cert-manager` HTTPS certificate (`ucp-cert`) and verified aggregation-proxy client identity.

{{% alert title="Customer-enforced transport contract" color="warning" %}}
Projected component tokens are bearer credentials. Before running `--tls-provider external` in `DryRun` or `Enforce`, your infrastructure must satisfy every requirement on this page so tokens cannot be intercepted, replayed, or sent to unauthenticated peers over plaintext HTTP.
{{% /alert %}}

For general mode configuration and switching between `radius` and `external` TLS providers, see [How to configure internal component authorization]({{< ref "/management/internal-authorization" >}}).

## Connections you must protect

Your transport layer must provide mutual authentication and encryption for every internal control-plane connection below, as well as component egress and diagnostic ports:

| Caller | Destination endpoint | Transport in `external` mode | Token audience (`aud`) |
| --- | --- | --- | --- |
| `applications-rp`, `dynamic-rp`, `controller`, `bicep-de` | `http://ucp.<namespace>.svc:9444` | HTTP over customer-authenticated encryption | `ucp` |
| `ucp` | `http://applications-rp.<namespace>.svc:5443` (and exposed port `5444`) | HTTP over customer-authenticated encryption | `applications-rp` |
| `ucp` | `http://dynamic-rp.<namespace>.svc:8082` | HTTP over customer-authenticated encryption | `dynamic-rp` |
| `ucp` | `http://bicep-de.<namespace>.svc:6443` (no anonymous `/metrics` exception in active modes) | HTTP over customer-authenticated encryption | `bicep-de` |
| Kubernetes API server | `ucp` Service port `443` to Pod port `9443` | HTTPS (`ucp-cert` via `cert-manager` plus verified aggregation-proxy identity) | Kubernetes aggregation TLS |

You must also protect and restrict:

- **Control-plane outbound traffic:** Connections from Radius components to Kubernetes API servers, control-plane databases and queues, cloud provider APIs, private recipe registries, and remote target clusters.
- **Diagnostic, probe, and metrics ports:** Restrict network access to health probe, pprof/diagnostic, and Prometheus metrics ports so untrusted workloads cannot reach them directly.

## Prevent plaintext bypass

Built-in Kubernetes NetworkPolicies (`networkPolicies.enabled=true`) **are not sufficient** for `external` mode: they allow same-namespace plaintext HTTP and cannot prevent a replayable bearer token from being captured or forwarded to an unauthenticated destination.

Your service mesh, CNI encryption tunnel, or network policy layer must enforce all of the following:

1. **Strictly require authenticated encryption:** Configure strict mutual TLS (never permissive or prefer-TLS modes) and verify peer workload identity on every connection listed above.
1. **Block direct plaintext paths:** Block plaintext traffic directly to Pod IPs, Service ClusterIPs, alternate container ports, and cluster ingress or load balancers.
1. **Authenticate outbound destinations before sending tokens:** Verify the destination workload's identity on outbound connections before any HTTP request carrying a projected bearer token leaves the caller pod.
1. **Fail closed across lifecycle transitions:** Drop traffic rather than falling back to plaintext during pod startup, rollouts, sidecar restarts, missing sidecar injection, or mesh certificate expiration.
1. **Restrict cluster RBAC:** Limit who can modify mesh authentication policies, Kubernetes `Service` selectors and endpoints, `ServiceAccount` token issuance (`serviceaccounts/token`), `pods/portforward`, and `pods/exec` in the Radius release namespace.

## Token audience and caller identity validation

Each calling component mounts projected Kubernetes `ServiceAccount` tokens at `/var/run/radius/tokens/<receiver>/token` with `expirationSeconds: 600` and a single audience equal to the bare receiver name (`ucp`, `applications-rp`, `dynamic-rp`, or `bicep-de`).

On every request, the receiving component validates:

- **Signature and issuer:** Verified offline against the cluster's `ServiceAccount` token signing keys and expected OIDC issuer.
- **Audience and lifetime:** The token's `aud` claim must contain **only** that receiver's bare service name, and `exp` and `nbf` must be valid.
- **Subject namespace and identity:** The subject must match `system:serviceaccount:<namespace>:<account>` within the Radius release namespace.
- **Caller authorization:** `applications-rp`, `dynamic-rp`, and `bicep-de` accept **only `ucp`** as an authorized caller. `ucp` enforces per-component route and HTTP method grants for `applications-rp`, `dynamic-rp`, `controller`, and `bicep-de`.
- **Impersonation header stripping:** `X-Remote-*` headers are rejected on UCP port `9444` and stripped by `bicep-de` so internal callers cannot spoof aggregated API user headers.

## Token rotation and offline revocation

### Rotation and clock synchronization

- **Go control-plane callers (`ucp`, `applications-rp`, `dynamic-rp`, `controller`):** Reread rotated token files automatically (at least once per minute) and apply a 1-minute clock-skew allowance during validation.
- **Deployment Engine (`bicep-de`):** Reads the projected token file on every outbound request and validates incoming token expiration with **zero clock-skew allowance** while accepting a `nbf` claim up to 60 seconds in the future. Keep all Kubernetes node clocks synchronized with NTP.
- **Unreadable token files:** If a projected token file is missing, empty, or unreadable, outbound calls fail closed instead of sending unauthenticated requests.

### Offline verification and compromise response

Receivers validate JWTs offline using cached signing keys without calling Kubernetes `TokenReview` or checking live Pod or `ServiceAccount` UIDs:

- **No immediate revocation on Pod or RBAC deletion:** Deleting a Pod, deleting a `ServiceAccount`, or removing Kubernetes RBAC bindings **does not revoke** already-issued tokens. Tokens live for up to 10 minutes, and Go receivers accept them for up to 1 more minute past `exp` because of their clock-skew allowance.
- **Signing key cache:** Components refresh cluster signing keys every 5 minutes (with a 30-second rate limit on unknown `kid` refreshes in Radius) and retain cached keys for up to 15 minutes across failed refresh attempts.
- **Incident response on compromise:** If a pod or projected token is compromised, immediately isolate the workload in your mesh or network policy, stop the pod, revoke permission to mint new tokens, and either keep the workload isolated until the remaining token `exp` window plus the 1-minute receiver allowance has passed, or rotate the cluster's `ServiceAccount` signing keys. Receivers keep using cached signing keys until their next refresh, so key rotation takes effect only after every component has refreshed its keys.

## Fail-closed vs. DryRun behavior

| Condition | `Enforce` (`global.rbac.enabled=true`) | `DryRun` (`global.rbac.dryRun=true`) |
| --- | --- | --- |
| Missing or invalid bearer token | Radius returns `401 InvalidAuthenticationInfo`; `bicep-de` returns `401`. | Radius logs `authzWouldDeny` and proceeds without a verified caller identity; `bicep-de` logs invalid-token warnings and proceeds. |
| Disallowed caller or route | Radius returns `403 AuthorizationFailed` (with no fallback to port `9443`). | Radius logs `authzWouldDeny` and proceeds. |
| Signing keys unavailable | Radius returns `503 AuthorizationUnavailable`; `bicep-de` returns `503`. | Radius logs would-deny; `bicep-de` returns `503`. |
| `/healthz/internal-identity` probe | Requires a valid token. | Always requires a valid token (never bypassed in `DryRun`). |

{{% alert title="Keep full mesh encryption active in DryRun" color="warning" %}}
Because `DryRun` allows unauthenticated or unauthorized requests to proceed after logging warnings, a succeeding deployment in `DryRun` does **not** prove `Enforce` readiness on its own. Keep strict mesh encryption enabled throughout `DryRun`, verify `/healthz/internal-identity`, and confirm zero `authzWouldDeny`, `Execution approval preview` (`wouldIssue=false`), or invalid-token log entries before promoting to `Enforce`.
{{% /alert %}}
