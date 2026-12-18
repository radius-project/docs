extension radius

@description('Host of the registry that holds your own Recipes.')
param recipeRegistry string

@secure()
param registryUsername string

@secure()
param registryPassword string

// Creates the Recipe Packs from recipe-packs.bicep in the same folder.
module packs 'recipe-packs.bicep' = {
  name: 'recipe-packs'
  params: {
    recipeRegistry: recipeRegistry
  }
}

// Holds the registry password. It must be in its own Environment.
resource credentialsEnv 'Radius.Core/environments@2025-08-01-preview' = {
  name: 'dev-credentials'
  properties: {
    recipePacks: [
      packs.outputs.corePackId
    ]
    providers: {
      kubernetes: {
        namespace: 'dev-credentials'
      }
    }
  }
}

resource registrySecret 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'recipe-registry'
  properties: {
    environment: credentialsEnv.id
    data: {
      username: {
        value: registryUsername
      }
      password: {
        value: registryPassword
      }
    }
  }
}

resource bicepSettings 'Radius.Core/bicepSettings@2025-08-01-preview' = {
  name: 'bicep-settings'
  properties: {
    registryAuthentications: {
      '${recipeRegistry}': {
        authenticationMethod: 'BasicAuth'
        basicAuthSecretId: registrySecret.id
      }
    }
  }
}

resource dev 'Radius.Core/environments@2025-08-01-preview' = {
  name: 'dev'
  properties: {
    bicepSettings: bicepSettings.id
    recipePacks: [
      packs.outputs.corePackId
      packs.outputs.myRecipesId
    ]
    providers: {
      kubernetes: {
        namespace: 'dev'
      }
    }
  }
}
