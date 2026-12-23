---
type: docs
title: "External TLS operator contract"
linkTitle: "External TLS contract"
description: "Operator security requirements when running Radius internal component authorization with global.rbac.tls.provider=external"
weight: 100
tags: "Security, Authorization, TLS, Service Mesh"
---

With `--tls-provider external` (`global.rbac.tls.provider=external`) in `DryRun` or `Enforce`, internal component listeners serve HTTP instead of SPIFFE TLS. Your service mesh, CNI tunnel, or network layer provides authenticated encryption and workload identity. UCP's aggregated API on port `9443` keeps its `cert-manager` HTTPS certificate (`ucp-cert`) and verified aggregation-proxy client identity.

{{% alert title="Customer-enforced transport contract" color="warning" %}}
Projected component tokens are bearer credentials. Your infrastructure must meet every requirement on this page so tokens can't be intercepted, replayed, or sent to unauthenticated peers over plaintext HTTP.
{{% /alert %}}

For mode configuration and switching between `radius` and `external`, see [How to configure internal component authorization]({{< ref "/management/internal-authorization" >}}).

## Connections you must protect

Provide mutual authentication and encryption for each connection:

| Caller | Destination | Transport | Token audience (`aud`) |
| --- | --- | --- | --- |
| `applications-rp`, `dynamic-rp`, `controller`, `bicep-de` | `http://ucp.<namespace>.svc:9444` | HTTP over your authenticated encryption | `ucp` |
| `ucp` | `http://applications-rp.<namespace>.svc:5443` (and exposed port `5444`) | HTTP over your authenticated encryption | `applications-rp` |
| `ucp` | `http://dynamic-rp.<namespace>.svc:8082` | HTTP over your authenticated encryption | `dynamic-rp` |
| `ucp` | `http://bicep-de.<namespace>.svc:6443` (no anonymous `/metrics` in active modes) | HTTP over your authenticated encryption | `bicep-de` |
| Kubernetes API server | `ucp` Service port `443` to Pod port `9443` | HTTPS (`ucp-cert` plus verified aggregation-proxy identity) | Kubernetes aggregation TLS |

Also protect:

- **Outbound traffic** from Radius components to Kubernetes API servers, databases and queues, cloud provider APIs, private recipe registries, and remote target clusters.
- **Probe, pprof/diagnostic, and Prometheus metrics ports:** Untrusted workloads must not reach them.

## Prevent plaintext bypass

Built-in NetworkPolicies (`networkPolicies.enabled=true`) **are not sufficient**: they allow same-namespace plaintext HTTP and can't stop a captured bearer token from being replayed or forwarded to an unauthenticated destination. Your mesh, CNI tunnel, or policy layer must:

1. **Require strict mutual TLS** (never permissive or prefer-TLS) and verify peer workload identity on every connection above.
1. **Block plaintext** to Pod IPs, Service ClusterIPs, alternate container ports, and cluster ingress or load balancers.
1. **Verify the destination's identity** before any request carrying a projected token leaves the caller pod.
1. **Fail closed** instead of falling back to plaintext during pod startup, rollouts, sidecar restarts, missing sidecar injection, or mesh certificate expiry.
1. **Restrict RBAC** in the release namespace on mesh authentication policies, `Service` selectors and endpoints, `serviceaccounts/token`, `pods/portforward`, and `pods/exec`.

## Token audience and caller identity validation

Callers mount projected `ServiceAccount` tokens at `/var/run/radius/tokens/<receiver>/token` with `expirationSeconds: 600` and a single audience: the bare receiver name (`ucp`, `applications-rp`, `dynamic-rp`, or `bicep-de`). Receivers check on every request:

- **Signature and issuer:** Verified offline against the cluster's token signing keys and expected OIDC issuer.
- **Audience and lifetime:** `aud` contains **only** the receiver's bare name; `exp` and `nbf` are valid.
- **Subject:** `system:serviceaccount:<namespace>:<account>` in the Radius release namespace.
- **Caller authorization:** `applications-rp`, `dynamic-rp`, and `bicep-de` accept **only `ucp`**. `ucp` enforces per-component route and HTTP method grants for `applications-rp`, `dynamic-rp`, `controller`, and `bicep-de`.
- **Impersonation headers:** UCP port `9444` rejects `X-Remote-*` headers and `bicep-de` strips them, so internal callers can't spoof aggregated API user headers.

## Token rotation and offline revocation

### Rotation and clock synchronization

- **Go callers (`ucp`, `applications-rp`, `dynamic-rp`, `controller`)** reread rotated tokens at least once per minute and allow 1 minute of clock skew.
- **`bicep-de`** reads the token file on every outbound request and checks expiry with **zero clock skew**, but accepts `nbf` up to 60 seconds ahead. Keep node clocks synchronized with NTP.
- **Missing, empty, or unreadable token files** make outbound calls fail closed instead of going out unauthenticated.

### Offline verification and compromise response

Receivers validate JWTs offline with cached signing keys, without `TokenReview` or live Pod or `ServiceAccount` UID checks:

- **Deletion doesn't revoke tokens.** Deleting a Pod or `ServiceAccount`, or removing RBAC bindings, leaves issued tokens valid for up to 10 minutes, plus up to 1 minute past `exp` on Go receivers.
- **Key cache:** Components refresh signing keys every 5 minutes (with a 30-second rate limit on unknown-`kid` refreshes in Radius) and keep cached keys up to 15 minutes across failed refreshes.
- **On compromise:** Isolate the workload in your mesh or network policy, stop the pod, and revoke its permission to mint tokens. Then either keep it isolated until the token's `exp` plus 1 minute has passed, or rotate the cluster's signing keys. Rotation takes effect only after every component refreshes its cached keys.

## Fail-closed vs. DryRun behavior

| Condition | `Enforce` (`global.rbac.enabled=true`) | `DryRun` (`global.rbac.dryRun=true`) |
| --- | --- | --- |
| Missing or invalid bearer token | Radius returns `401 InvalidAuthenticationInfo`; `bicep-de` returns `401`. | Radius logs `authzWouldDeny` and proceeds without a verified caller; `bicep-de` logs invalid-token warnings and proceeds. |
| Disallowed caller or route | `403 AuthorizationFailed` (no fallback to port `9443`). | Logs `authzWouldDeny` and proceeds. |
| Signing keys unavailable | Radius returns `503 AuthorizationUnavailable`; `bicep-de` returns `503`. | Radius logs would-deny; `bicep-de` returns `503`. |
| `/healthz/internal-identity` probe | Requires a valid token. | Requires a valid token (never bypassed). |

{{% alert title="Keep full mesh encryption active in DryRun" color="warning" %}}
`DryRun` lets unauthenticated or unauthorized requests through after logging, so a successful `DryRun` deployment does **not** prove `Enforce` readiness. Keep strict mesh encryption on, verify `/healthz/internal-identity`, and confirm zero `authzWouldDeny`, `Execution approval preview` (`wouldIssue=false`), and invalid-token entries before promoting.
{{% /alert %}}
