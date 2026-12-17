---
type: docs
title: "How to manage Recipe Packs"
linkTitle: "Manage Recipe Packs"
description: "Learn how to create, assign, update, and manage Recipe Packs"
weight: 300
aliases:
  - /guides/recipe-packs/
---

A [Recipe Pack]({{< ref "/concepts/recipe-packs" >}}) is a Radius resource that groups recipes by Resource Type. Recipe Packs are created in the Radius control plane and assigned to Environments to control how Radius provisions infrastructure. This guide focuses on using community-maintained Recipe Packs and creating fully custom Recipe Packs.

## Using community Recipe Packs

The Radius community maintains a set of Recipe Packs and respective recipes in the [radius/project/resource-types-contrib repository](https://github.com/radius-project/resource-types-contrib/tree/main/recipe-packs/). When Radius is installed, the [`kubernetes` Recipe Pack](https://github.com/radius-project/resource-types-contrib/tree/main/recipe-packs/kubernetes) is created within Radius and named `default`. This Recipe Pack deploys all applications and its resources to Kubernetes.

**Persistent storage prerequisites:** To use persistent-volume recipes in the default Kubernetes Recipe Pack, the target cluster needs a storage driver with permission to create volumes and a suitable StorageClass. Radius and the Recipe Pack don’t install the driver or grant its cloud permissions. AKS and kind clusters both include a default StorageClass, while EKS does not. If your cluster has no default, configure one or select an existing class through the recipe's `storageClass` parameter, where supported. This parameter affects only the recipe; it does not change the cluster default.

For standard EKS clusters with EC2 worker nodes, follow [Persistent storage on Amazon EKS]({{< ref "/aws-and-azure#persistent-storage-on-amazon-eks" >}}).

The community also maintains Recipe Packs for deploying applications to AWS and Azure. For example, the `azure-aks` Recipe Pack includes Bicep recipes that deploy containers to Kubernetes and databases to managed Azure services such as Azure Database for PostgreSQL and Azure Cache for Redis. Deploy it directly from its URL:

```bash
rad deploy https://raw.githubusercontent.com/radius-project/resource-types-contrib/main/recipe-packs/azure-aks/azure-aks.bicep
```

This creates the `azure-aks` Recipe Pack in the Radius control plane.

List the Recipe Packs in a Resource Group:

```bash
rad recipe-pack list --group default
```

Show the details of the Recipe Pack:

```bash
rad recipe-pack show azure-aks
```

Then [assign it to an Environment]({{< ref "/management/environments#update-an-environment" >}}).

## Creating a new Recipe Pack

Define the Recipe Pack in a file named `recipe-pack.bicep`. Each key in `recipes` is the Resource Type that the recipe provisions. Set `kind` to `bicep` or `terraform`, and set `source` to the published recipe location:

```bicep
extension radius

resource dataRecipes 'Radius.Core/recipePacks@2025-08-01-preview' = {
  name: 'data-recipes'
  properties: {
    recipes: {
      'Radius.Data/redisCaches': {
        kind: 'bicep'
        source: 'ghcr.io/my-org/recipes/redis:v1.1.0'
        parameters: {
          sku: 'development'
        }
      }
      'Radius.Data/postgreSqlDatabases': {
        kind: 'terraform'
        source: 'git::https://github.com/my-org/recipes.git//postgresql?ref=v1.2.0'
      }
    }
  }
}
```

Deploy the file to create the Recipe Pack. `rad deploy` creates the Recipe Pack when it does not exist and updates it when it already exists:

```bash
rad deploy recipe-pack.bicep
```

List the Recipe Packs in a Resource Group:

```bash
rad recipe-pack list --group default
```

Show the details of the Recipe Pack:

```bash
rad recipe-pack show data-recipes
```

Then [assign it to an Environment]({{< ref "/management/environments#update-an-environment" >}}).

## Update a Recipe Pack

Edit `recipe-pack.bicep`, then deploy it again:

```bash
rad deploy recipe-pack.bicep
```

Keep the Recipe Pack name stable so existing Environment references remain valid. Before changing a recipe source, parameters, or outputs, review every Environment that references the pack. The change applies the next time you deploy that Resource Type in those Environments. Redeploying deletes anything the new recipe no longer manages, including databases and their data. See [Redeploy an Application]({{< ref "/applications/deploy#redeploy-an-application" >}}).

Prefer publishing a new immutable recipe version and updating the `source` property to that version. Test the updated pack in a non-production Environment before using it in production.

## Delete a Recipe Pack

Delete the Recipe Pack from the Radius control plane:

```bash
rad recipe-pack delete data-recipes
```

The command prompts for confirmation, removes the Recipe Pack from every Environment that references it, and then deletes the Recipe Pack. If Radius cannot update one of those Environments, the command returns an error and does not delete the Recipe Pack.

Use `--yes` only in automation where the deletion has already been validated.

## Use Recipes from your own registry

If your cluster can only pull from your own registry, your Recipe Packs must point at Recipes there. First install Radius and copy the core Recipes to your registry, as in [Install Radius in an air-gapped cluster]({{< ref "/installation/air-gapped" >}}). The commands below use the variables from [step 1]({{< ref "/installation/air-gapped#step-1-set-your-registry" >}}) of that guide.

### Point the core Recipes at your registry

Radius uses four core Recipes for containers, persistent volumes, routes, and secrets. Today, Radius can't read these from a registry that needs a password ([radius#14008](https://github.com/radius-project/radius/issues/14008)). Keep them in a repository that allows pulls without a password.

Save this as `recipe-packs.bicep`:

```bicep
extension radius

@description('Host of your registry.')
param recipeRegistry string

// Where you copied the core Recipes in the air-gapped install.
var coreRecipes = '${recipeRegistry}/radius-project/kube-recipes'

resource corePack 'Radius.Core/recipePacks@2025-08-01-preview' = {
  name: 'kubernetes-core'
  properties: {
    recipes: {
      'Radius.Compute/containers': {
        kind: 'bicep'
        source: '${coreRecipes}/containers:latest'
      }
      'Radius.Compute/persistentVolumes': {
        kind: 'bicep'
        source: '${coreRecipes}/persistentvolumes:latest'
      }
      'Radius.Compute/routes': {
        kind: 'bicep'
        source: '${coreRecipes}/routes:latest'
        parameters: {
          gatewayName: 'radius'
          gatewayNamespace: 'radius-system'
        }
      }
      'Radius.Security/secrets': {
        kind: 'bicep'
        source: '${coreRecipes}/secrets:latest'
      }
    }
  }
}

resource myRecipes 'Radius.Core/recipePacks@2025-08-01-preview' = {
  name: 'my-recipes'
  properties: {
    recipes: {
      // One entry per Resource Type, for example:
      'MyCompany.Data/redisCaches': {
        kind: 'bicep'
        source: '${recipeRegistry}/recipes/redis-cache:0.1.0'
      }
    }
  }
}
```

### Add your own Recipes

Under `myRecipes`, add one entry for each of your Resource Types. Publish your Recipes to your registry, for example:

```bash
rad bicep publish --file redis-cache.bicep --target "br:$MIRROR/recipes/redis-cache:0.1.0"
```

The default Recipe Pack also has Recipes for Redis, MySQL, PostgreSQL, and RabbitMQ. Those Recipes pull their images from Docker Hub, and you can't change that. Use your own Recipes for those types instead.

### Create the Recipe Packs

```bash
rad group create dev
rad resource-type create --from-file types.yaml   # only if you have your own Resource Types
rad deploy recipe-packs.bicep --group dev --parameters recipeRegistry="$MIRROR"
```

If your registry needs a password to pull your Recipes, the Environment needs that password. See [Create an Environment for a private registry]({{< ref "/management/environments#create-an-environment-for-a-private-registry" >}}).

## Next steps

Now that Recipe Packs have been created, learn how to use existing modules as recipes.

{{< button text="Next step: How to use existing modules as recipes" page="/management/existing-recipes" >}}
