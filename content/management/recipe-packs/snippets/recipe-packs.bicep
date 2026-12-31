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

output corePackId string = corePack.id
output myRecipesId string = myRecipes.id
