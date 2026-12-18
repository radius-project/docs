---
type: docs
title: "How to deploy containers to Azure Container Instances"
linkTitle: "Azure Container Instances"
description: "Learn how to run Radius containers on Azure Container Instances"
weight: 100
---

The `azure-aci` Recipe Pack provisions `Radius.Compute/containers` on Azure Container Instances (ACI), along with the `Radius.Compute/persistentVolumes` and `Radius.Security/secrets` those containers use, backed by Azure Files and Azure Key Vault. Assigning the pack to an Environment replaces the default Kubernetes container recipe, so the same application definition runs its containers on ACI. To learn how Recipe Packs select a container platform, see [How to use other container platforms]({{< ref "/management/container-platforms" >}}).

For more information on the platform itself, consult the [Azure Container Instances documentation](https://learn.microsoft.com/azure/container-instances/). To see exactly how these resources are provisioned, review the [ACI recipes in `resource-types-contrib`](https://github.com/radius-project/resource-types-contrib/tree/main/Compute/containers/recipes/azure/bicep).

## Prerequisites

The ACI recipes provision Azure resources, so before you use the pack you need:

- **Azure credentials registered with Radius.** Register a [service principal]({{< ref "/aws-and-azure/cloud-providers/azure-service-principal" >}}) or [Workload Identity]({{< ref "/aws-and-azure/cloud-providers/azure-workload-identity" >}}) credential. See [How to configure cloud provider credentials]({{< ref "/aws-and-azure/cloud-providers" >}}) for an overview.
- **An Environment with the Azure provider configured** with the Azure subscription ID and resource group the recipes provision into. See [How to design and manage Environments]({{< ref "/management/environments#update-an-environment" >}}).

For the complete cloud setup path, see [Configure AWS and Azure deployments]({{< ref "/aws-and-azure" >}}).

## Deploy the ACI Recipe Pack

The `azure-aci` Recipe Pack is maintained in the [`resource-types-contrib`](https://github.com/radius-project/resource-types-contrib/tree/main/recipe-packs/azure-aci) repository, where it is defined as a single `Radius.Core/recipePacks` resource that maps each Resource Type to its published ACI recipe. Deploy the pack directly from its URL. `rad deploy` resolves and deploys remote Bicep templates, so you do not need to clone the repository or author the file locally:

```bash
rad deploy https://raw.githubusercontent.com/radius-project/resource-types-contrib/main/recipe-packs/azure-aci/azure-aci.bicep
```

This creates the `azure-aci` Recipe Pack in the Radius control plane. To review the exact recipes and source versions the pack wires together, open [`azure-aci.bicep`](https://github.com/radius-project/resource-types-contrib/blob/main/recipe-packs/azure-aci/azure-aci.bicep).

## Assign the Recipe Pack to your Environment

[Assign the `azure-aci` Recipe Pack]({{< ref "/management/environments#update-an-environment" >}}) to your Azure-configured Environment. This replaces the container recipe so subsequent deployments run containers on ACI:

```bash
rad environment update <environment-name> \
  --recipe-packs azure-aci
```

The `azure-aci` pack covers only `Radius.Compute/containers`, `Radius.Compute/persistentVolumes`, and `Radius.Security/secrets`, so assign it alongside any additional Recipe Packs that provide the other Resource Types your applications use, such as a data Recipe Pack:

```bash
rad environment update <environment-name> \
  --recipe-packs azure-aci,data-recipes
```

## Deploy an application

Deploy an application to the Environment as you normally would:

```bash
rad deploy app.bicep
```

Its `Radius.Compute/containers` resources now run on Azure Container Instances instead of Kubernetes. The application definition is unchanged: only the Recipe Pack assigned to the Environment determines where the containers run.

## Next steps

Now that you can run containers on Azure Container Instances, learn how to manage Workspaces.

{{< button text="Next step: How to manage Workspaces" page="/management/workspaces" >}}
