---
type: docs
title: "Configure AWS and Azure deployments"
linkTitle: "AWS and Azure"
description: "Configure credentials, Environments, and Recipe Packs to deploy application resources to AWS and Azure."
weight: 450
aliases:
  - /installation/cloud-providers/
  - /guides/installation/cloud-providers/
  - /guides/installation/cloud-providers/aws/
  - /guides/installation/cloud-providers/azure/
  - /guides/installation/providers/
  - /guides/installation/providers/overview/
---

Radius supports deploying application resources to Amazon Web Services (AWS) and Microsoft Azure. The default Recipe Pack deploys resources to Kubernetes, but you can also [run containers on a cloud container platform](#run-containers-on-a-cloud-container-platform) such as Azure Container Instances. To use AWS or Azure cloud services, configure credentials, a target Environment, and recipes for those services.

The Radius control plane runs on a [supported Kubernetes cluster]({{< ref "/installation#supported-kubernetes-clusters" >}}), including Amazon EKS and Azure Kubernetes Service (AKS). Installing Radius on EKS or AKS does not, by itself, configure recipes to provision cloud services.

## Configure a cloud deployment

1. **Register cloud credentials.** Choose an identity from the table below and follow its [credential guide]({{< ref "/aws-and-azure/cloud-providers" >}}). The identity needs permission to provision the resources your recipes create.
2. **Configure the Environment.** Set the AWS account and region, or the Azure subscription and resource group, where resources will be deployed. See [Update an Environment]({{< ref "/management/environments#update-an-environment" >}}).
3. **Assign Recipe Packs.** Choose or author recipes for the target cloud, then assign their Recipe Packs to the Environment. See [Manage Recipe Packs]({{< ref "/management/recipe-packs" >}}). Each Resource Type the application uses needs a recipe, and the assigned packs must not define duplicate recipes for the same Resource Type.

With the Environment configured, [deploy the application to it]({{< ref "/management/environments#target-the-environment" >}}).
For an end-to-end walkthrough, see the [Multi-cloud deployment tutorial]({{< ref "/tutorials/multi-cloud-deployment" >}}).

## Run containers on a cloud container platform

By default, `Radius.Compute/containers` resources run on Kubernetes. To run them on a managed cloud container platform instead, assign the Environment a Recipe Pack whose container recipe targets that platform. The application definition does not change. See [How to use other container platforms]({{< ref "/management/container-platforms" >}}) for how Recipe Packs select the container platform.

| Cloud | Container platform | Guide |
| ----- | ------------------ | ----- |
| Azure | Azure Container Instances (ACI) | [Deploy containers to Azure Container Instances]({{< ref "/management/container-platforms/aci" >}}) |

## Supported cloud providers and identities

| Provider | Identity | Description |
| ---------- | ---------- | ------------- |
| AWS | [IAM access key]({{< ref "/aws-and-azure/cloud-providers/aws-access-key" >}}) | Deploy and connect to AWS resources using an IAM access key |
| | [IAM Roles for Service Accounts (IRSA)]({{< ref "/aws-and-azure/cloud-providers/aws-irsa" >}}) | Deploy and connect to AWS resources using AWS IRSA |
| Azure | [Service principal]({{< ref "/aws-and-azure/cloud-providers/azure-service-principal" >}}) | Deploy and connect to Azure resources using a service principal |
| | [Workload Identity]({{< ref "/aws-and-azure/cloud-providers/azure-workload-identity" >}}) | Deploy and connect to Azure resources using Workload Identity |

## AWS permissions

Give the AWS identity permission to manage each AWS resource your applications and recipes deploy.

Some resource types need one more permission, because Radius reads extra values with another AWS call:

| Resource type                                         | Extra permission            | Why                                                                                                                                       |
|-------------------------------------------------------|-----------------------------|-------------------------------------------------------------------------------------------------------------------------------------------|
| `AWS::MSK::Cluster` and `AWS::MSK::ServerlessCluster` | `kafka:GetBootstrapBrokers` | Radius reads the cluster's broker addresses, so a recipe can output them. Without this permission, deploying or reading the cluster fails |

## Persistent storage on Amazon EKS

These steps prepare a workload cluster for the [default Kubernetes Recipe Pack's persistent-volume recipes]({{< ref "/management/recipe-packs#using-community-recipe-packs" >}}). They are not required to install the Radius control plane.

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

## Resource support and portability

The [community Recipe Packs]({{< ref "/management/recipe-packs#using-community-recipe-packs" >}}) provide implementations for AWS and Azure. Check the selected pack's resource mappings, recipe parameters, and prerequisites before deploying. AWS and Azure support does not mean that every Resource Type has a recipe for both clouds.

An application definition can be reused across clouds when each Environment provides recipes that implement the Resource Types and properties it uses. Cloud-specific resource definitions remain tied to their cloud. See [Deploying across AWS and Azure]({{< ref "/concepts#deploying-across-aws-and-azure" >}}) for an example.
