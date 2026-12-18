---
type: docs
title: "How to use other container platforms"
linkTitle: "Use other container platforms"
description: "Choose where your containers run using Recipe Packs"
weight: 500
aliases:
  - /extensibility/container-platforms/
---

In Radius, every resource in an application is deployed through a [recipe]({{< ref "/concepts/recipe-packs" >}}), including the application's containers. A container is modeled with the `Radius.Compute/containers` Resource Type, and just like a database or a message queue, Radius provisions it by running the recipe that the Environment's [Recipe Pack]({{< ref "/management/recipe-packs" >}}) maps to that Resource Type. Because the container recipe is customizable like any other recipe, you control which platform your containers run on by choosing the Recipe Pack, without changing the application definition.

## The default Recipe Pack deploys containers to Kubernetes

Out of the box, Radius comes configured with a `default` Recipe Pack that deploys every resource, including containers, to Kubernetes. When you install Radius with `rad initialize`, the Kubernetes Recipe Pack is assigned to the `default` Environment, so `Radius.Compute/containers` resources run as Kubernetes Deployments with no additional configuration. The same pack also provides recipes for the other Resource Types, such as databases and caches, so a newly installed Radius can deploy a complete application to Kubernetes immediately.

## Use an alternative container platform

To run containers on a platform other than Kubernetes, assign the Environment a Recipe Pack whose `Radius.Compute/containers` recipe provisions the container on that platform. The [Radius community maintains Recipe Packs](https://github.com/radius-project/resource-types-contrib/tree/main/recipe-packs) for several platforms, or you can author your own by following [How to manage Recipe Packs]({{< ref "/management/recipe-packs" >}}).

Because each Resource Type can have only one recipe across the Recipe Packs assigned to an Environment, assigning a pack that provides a `Radius.Compute/containers` recipe replaces the default Kubernetes container recipe. Application definitions do not change: the same `Radius.Compute/containers` resource deploys to the new platform.

## Choose a container platform

| Platform | Recipe Pack | Prerequisites | Guide |
| -------- | ----------- | ------------- | ----- |
| Kubernetes | `default` Kubernetes Recipe Pack, assigned to the `default` Environment by `rad initialize` | A Kubernetes cluster with Radius installed. Persistent volumes also need a suitable [StorageClass]({{< ref "/management/recipe-packs#using-community-recipe-packs" >}}) | [The default Recipe Pack](#the-default-recipe-pack-deploys-containers-to-kubernetes) on this page |
| Azure Container Instances (ACI) | `azure-aci` community Recipe Pack, which also provides persistent volumes and secrets backed by Azure Files and Azure Key Vault | Azure credentials registered with Radius and an Environment with the Azure provider configured | [Deploy containers to ACI]({{< ref "/management/container-platforms/aci" >}}) |

## Deploy containers to Azure Container Instances {#example-deploy-containers-to-azure-container-instances}

To run `Radius.Compute/containers` on Azure Container Instances, follow [How to deploy containers to Azure Container Instances]({{< ref "/management/container-platforms/aci" >}}). The guide covers the Azure prerequisites, deploying the `azure-aci` Recipe Pack, assigning it to your Environment, and deploying an application.

## Next steps

Now that you can target other container platforms, learn how to manage Workspaces.

{{< button text="Next step: How to manage Workspaces" page="/management/workspaces" >}}
