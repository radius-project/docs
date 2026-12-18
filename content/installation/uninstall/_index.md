---
type: docs
title: "How to uninstall Radius"
linkTitle: "Uninstall Radius"
description: "Learn how to uninstall the Radius control plane from your Kubernetes cluster, and what is retained or removed"
weight: 700
aliases:
  - /guides/installation/control-plane/uninstall/
---

Use [`rad uninstall kubernetes`]({{< ref rad_uninstall_kubernetes >}}) to remove the Radius control plane from a Kubernetes cluster. By default, Radius configuration and data are kept so that you can reinstall Radius later. Add `--purge` to delete them as well.

## Before you begin

Uninstalling Radius without `--purge` leaves the resources your Applications deployed in place. With `--purge`, Radius also deletes discovered Environment namespaces other than `default`, including all resources in those namespaces. Neither mode replaces deleting your Applications through Radius to clean up their external cloud resources. If you no longer need your Applications, delete them with [`rad application delete`]({{< ref rad_application_delete >}}) while the control plane is still running:

```bash
rad application delete my-app --group my-group
```

## What is removed

| | `rad uninstall kubernetes` | `rad uninstall kubernetes --purge` |
| --- | --- | --- |
| Radius control plane services and the Contour installation that `rad install` added | Removed | Removed |
| cert-manager, when `rad` installed it and no other workloads use it | Removed | Removed |
| `radius-system` namespace, including the stored Radius data such as Resource Groups, Environments, and Applications | Retained | Removed |
| Radius custom resource definitions (CRDs) | Retained | Removed |
| `v1alpha3.api.ucp.dev` API service | Removed | Removed |
| Workloads and other objects in discovered Environment namespaces | Retained | Removed with their namespaces, except `default`; skipped if Environment discovery fails |
| External cloud resources deployed by your Applications | Retained | Retained; delete Applications before uninstalling to clean these up |
| Local CLI configuration and Workspaces in `~/.rad/config.yaml` | Retained | Retained |

Before it makes any changes, `rad uninstall kubernetes` lists what it will remove and asks for confirmation. Use `--yes` to skip the prompt, for example in scripts, and `--kubecontext` to uninstall Radius from a cluster other than the one selected by the current `kubectl` context.

## Retain configuration and data

To uninstall the Radius control plane while keeping your Radius configuration and data, run:

```bash
rad uninstall kubernetes
```

Radius stores its data in the `radius-system` namespace, so the namespace and the Radius CRDs remain in the cluster. When you reinstall Radius in the same cluster, your existing Resource Groups, Environments, and Applications are available again. If [internal component authorization]({{< ref "/management/internal-authorization#switch-between-modes" >}}) was previously enabled and switched to `Off`, uninstalling Radius also removes the retained certificate authorities and bootstrap journal; fresh `Off` or bring-your-own-certificate installations require `rad uninstall kubernetes --purge` before performing a fresh `DryRun` or `Enforce` installation.

## Delete configuration and data

To remove Radius and all of its data from the cluster, run:

```bash
rad uninstall kubernetes --purge
```

Before uninstalling the control plane, the command attempts to delete discovered Environments through the Radius APIs. After uninstalling the control plane, it deletes the `v1alpha3.api.ucp.dev` API service, the Radius CRDs, the `radius-system` namespace, and discovered Environment namespaces other than `default`. It waits for namespace deletion to complete. If Environment discovery fails, it warns and skips Environment namespace cleanup.

{{% alert title="Warning" color="warning" %}}
Purge deletes all objects in the Environment namespaces it removes, including workloads and objects not managed by Radius. Review the namespace list before confirming. Purged data can't be recovered. Reinstalling Radius afterwards starts with a fresh control plane, so you need to recreate your Resource Groups and Environments and update any Workspaces that refer to them.
{{% /alert %}}

## Delete data after uninstalling

`--purge` only takes effect while Radius is installed. If you already ran `rad uninstall kubernetes` without `--purge`, running it again reports that Radius is not installed and leaves the retained data in place. To delete that data, remove the `radius-system` namespace and the Radius CRDs with `kubectl`:

```bash
kubectl delete namespace radius-system
kubectl delete crd deploymentresources.radapp.io deploymenttemplates.radapp.io recipes.radapp.io queuemessages.ucp.dev resources.ucp.dev --ignore-not-found
```

## Troubleshooting

### The `radius-system` namespace is stuck in `Terminating`

Deleting the `radius-system` namespace with `kubectl delete namespace` while Radius is still installed can hang indefinitely. Radius registers the cluster-wide `v1alpha3.api.ucp.dev` API service, which is served from the `radius-system` namespace. Once namespace deletion stops that service, Kubernetes can no longer discover the `api.ucp.dev` API group and can't finish deleting the namespace.

To confirm the cause, inspect the namespace conditions:

```bash
kubectl describe namespace radius-system
```

The conditions include a `NamespaceDeletionDiscoveryFailure` message similar to:

```text
Discovery failed for some groups, 1 failing: unable to retrieve the complete list of server APIs: api.ucp.dev/v1alpha3: stale GroupVersion discovery: api.ucp.dev/v1alpha3
```

Messages such as `Failed to delete all resource types` or `Some resources are remaining: pods` might also appear while the namespace is stuck.

Delete the stale API service so that Kubernetes can finish deleting the namespace, then check that the namespace is gone:

```bash
kubectl delete apiservice v1alpha3.api.ucp.dev
kubectl get namespace radius-system
```

Deleting the namespace directly bypasses `rad uninstall kubernetes`, so cluster-wide objects that Radius installed, such as its CRDs and RBAC roles, remain in the cluster. To remove them, reinstall Radius with [`rad install kubernetes`]({{< ref rad_install_kubernetes >}}), then run `rad uninstall kubernetes --purge`.

To avoid this problem, don't delete the namespace while Radius is installed. Run `rad uninstall kubernetes --purge`, or run `rad uninstall kubernetes` and then follow [Delete data after uninstalling](#delete-data-after-uninstalling) if you want to keep your Environment namespaces.
