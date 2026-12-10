---
type: docs
title: "How to Install Radius"
linkTitle: "Install Radius"
description: "Install Radius on Kubernetes, including Amazon EKS and Azure AKS, and configure AWS and Azure deployments."
weight: 400
aliases:
  - /guides/installation/
---

Radius runs as a control plane on a Kubernetes cluster, including Amazon EKS and Azure Kubernetes Service (AKS). The cluster that hosts Radius and the cloud resources it deploys are separate choices. To deploy AWS or Azure resources, register cloud credentials and configure the target Environment and its Recipe Packs.

This guide covers:

- How to install the [Radius CLI]({{< ref "/installation/cli" >}}) on your workstation.
- How to install the [Radius control plane]({{< ref "/installation/control-plane" >}}) on a Kubernetes cluster.
- How to set up a [developer workstation]({{< ref "/installation/dev-workstation" >}}) to use Radius.
- How to configure access to the [Radius Dashboard]({{< ref "/installation/dashboard/" >}}).

After installation, follow [Configure AWS and Azure deployments]({{< ref "/aws-and-azure" >}}) to configure cloud credentials, an Environment, and Recipe Packs.

## System requirements

To install and run the Radius control plane you need:

- A Kubernetes cluster running a currently supported version. Radius tracks the upstream Kubernetes [version support policy](https://kubernetes.io/releases/version-skew-policy/#supported-versions), which maintains the three most recent minor releases.
- [`kubectl`](https://kubernetes.io/docs/tasks/tools/) installed and configured with a context pointing to your target cluster.
- Cluster-administrator (`cluster-admin`) access to the cluster. Radius installs CRDs, namespaces, RBAC resources, and an [aggregated API server](https://kubernetes.io/docs/concepts/extend-kubernetes/api-extension/apiserver-aggregation/), all of which require cluster-wide privileges.
- Outbound network access from the cluster to pull the Radius container images and Helm chart from `ghcr.io`.
- For local clusters (kind or k3d): a container runtime such as Docker Desktop with at least 8 GB of memory allocated.

Applications that use persistent volumes also need storage on the target workload cluster. For dynamic provisioning, configure a storage driver with the required permissions and a StorageClass. Recipes that do not select a class need a default StorageClass. If the recipe exposes a `storageClass` parameter, you can select a class without changing the cluster default. Radius and the Kubernetes Recipe Pack do not install cluster storage drivers or configure their cloud permissions.

### Supported Kubernetes clusters

Radius is tested and validated against the following Kubernetes distributions:

- [Azure Kubernetes Service (AKS)](https://learn.microsoft.com/azure/aks/)
- [Amazon Elastic Kubernetes Service (Amazon EKS)](https://docs.aws.amazon.com/eks/latest/userguide/getting-started.html)
- [k3d](https://k3d.io)
- [kind](https://kind.sigs.k8s.io/)

### Persistent storage on Amazon EKS

On standard EKS clusters with EC2 worker nodes, Amazon EBS storage needs the EBS CSI driver, its IAM permissions, and a suitable StorageClass. A default StorageClass alone is not sufficient. Without these prerequisites, a PersistentVolumeClaim (PVC) can stay `Pending` and prevent its consuming Pod from being scheduled.

The following example uses [EKS Pod Identity for add-on permissions](https://docs.aws.amazon.com/eks/latest/eksctl/pod-identity-associations.html#pod-id-support). Use current versions of the AWS CLI and `eksctl`, credentials that can manage EKS add-ons and their IAM roles, and `kubectl` access to the target cluster. Review the [AWS EBS CSI guide](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html) for supported versions and permissions. EBS volumes cannot be mounted by Fargate Pods.

**EKS Auto Mode:** Do not use this setup unchanged. Auto Mode manages its own storage controller and uses the `ebs.csi.eks.amazonaws.com` provisioner, not `ebs.csi.aws.com`. Follow the [Auto Mode storage guide](https://docs.aws.amazon.com/eks/latest/userguide/create-storage-class.html) instead.

1. Set the cluster name, region, and AWS profile. The commands below use Bash.

   ```bash
   CLUSTER_NAME="my-cluster"
   AWS_REGION="us-west-2"
   AWS_PROFILE="my-profile"

   aws eks update-kubeconfig --name "$CLUSTER_NAME" \
     --region "$AWS_REGION" --profile "$AWS_PROFILE"
   kubectl get storageclass
   ```

1. Install the Pod Identity agent, then the EBS CSI add-on with its recommended IAM policy and Pod Identity association. These commands create add-ons and IAM resources. If either add-on is already installed, review its configuration and use the AWS guide to update it instead.

   ```bash
   eksctl create addon --name eks-pod-identity-agent \
     --cluster "$CLUSTER_NAME" --region "$AWS_REGION" \
     --profile "$AWS_PROFILE" --wait

   eksctl create addon --name aws-ebs-csi-driver \
     --cluster "$CLUSTER_NAME" --region "$AWS_REGION" \
     --profile "$AWS_PROFILE" \
     --auto-apply-pod-identity-associations --wait
   ```

   The driver's IAM role is separate from the cloud credentials registered with Radius. Custom KMS keys need additional permissions; see the AWS guide.

1. Reuse a suitable existing StorageClass, or save this example as `gp3-storageclass.yaml` and run `kubectl apply -f gp3-storageclass.yaml`:

   ```yaml
   apiVersion: storage.k8s.io/v1
   kind: StorageClass
   metadata:
     name: gp3
   provisioner: ebs.csi.aws.com
   parameters:
     type: gp3
     encrypted: "true"
   volumeBindingMode: WaitForFirstConsumer
   reclaimPolicy: Delete
   allowVolumeExpansion: true
   ```

   `WaitForFirstConsumer` delays volume creation until Kubernetes can place a consuming Pod in a suitable availability zone. `Delete` removes the backing EBS volume when its claim is deleted. Choose a retention policy that meets your data requirements.

1. Pass `gp3` through the persistent-volume recipe's `storageClass` parameter if supported. Otherwise, a cluster administrator can make it the default:

   ```bash
   kubectl annotate storageclass gp3 \
     storageclass.kubernetes.io/is-default-class=true --overwrite
   kubectl get storageclass
   ```

   Check for an existing default before this change. Prefer an explicit recipe parameter on shared clusters. If you change the default, remove the default annotation from the previous class so that only one class is marked as default. The default affects other workloads that do not select a class.

1. Deploy an application that mounts a persistent volume. Check the claim and its consuming Pod in the application's namespace:

   ```bash
   kubectl get pvc,pods -n my-namespace
   kubectl describe pvc my-claim -n my-namespace
   kubectl describe pod my-pod -n my-namespace
   ```

   Replace the namespace, claim, and Pod names with your application's values. With `WaitForFirstConsumer`, a claim can remain `Pending` until a consuming Pod exists. After scheduling and provisioning, expect the PVC to be `Bound` and the Pod to be `Ready`. Check events for a missing class, driver errors, or IAM `UnauthorizedOperation` errors if provisioning fails. Confirm that the application can write and read a file, then replace the Pod without deleting its PVC and confirm that it can read the saved file.

### Prepare a k3d cluster

Use a recent k3d release with a Kubernetes version that meets the [system requirements](#system-requirements). Disable the bundled Traefik ingress controller because `rad install kubernetes` and `rad initialize` install Contour by default. Running both controllers can cause port conflicts and Gateway API CRD ownership errors.

Create a new cluster with Traefik disabled and an HTTP port mapping:

```bash
k3d cluster create radius \
  -p "127.0.0.1:18081:80@loadbalancer" \
  --k3s-arg "--disable=traefik@server:*"
```

The port mapping forwards traffic from `localhost:18081` to port 80 on the cluster nodes. Replace `18081` with another available local port if needed. Binding to `127.0.0.1` limits access to your workstation.

Leave the bundled k3s service load balancer (`servicelb`) enabled: it exposes Contour's Envoy proxy on the nodes so the port mapping can reach it. Do not add `--disable=servicelb`. Older Radius instructions disabled it because the previous Contour chart exposed Envoy directly through host ports; the current chart uses a Kubernetes `LoadBalancer` Service instead.

If an existing cluster runs Traefik, create a separate cluster with the options above before installing Radius. Creating a new cluster does not migrate workloads from the existing cluster. To use your own gateway controller instead of Contour, see [Use a different gateway controller]({{< ref "/integrations/routes#use-a-different-gateway-controller" >}}).

After creating the cluster, [install the Radius CLI]({{< ref "/installation/cli" >}}), then [install the Radius control plane]({{< ref "/installation/control-plane" >}}). Once you have [deployed an HTTP route]({{< ref "/integrations/routes#deploy-and-access-the-application" >}}), access it through the mapped port using the hostname configured on that route:

```bash
curl -H "Host: frontend.example.com" http://localhost:18081/
```

Replace `frontend.example.com` with your route's hostname. The port mapping alone does not create an application route, and a request without a matching hostname returns HTTP 404.

## Organization

This guide is organized into a separate page for each component you install and configure: the Radius CLI, the control plane, a developer workstation, and the Dashboard. Start with the Radius CLI, then continue through the remaining pages in order.

{{< button text="Next step: How to install the Radius CLI" page="installation/cli" >}}
