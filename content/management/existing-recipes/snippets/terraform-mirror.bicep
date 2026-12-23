extension radius

//SETTINGS
@description('URL of your Terraform provider mirror, ending in /.')
param providerMirror string

resource terraformSettings 'Radius.Core/terraformSettings@2025-08-01-preview' = {
  name: 'terraform-settings'
  properties: {
    terraformrc: {
      providerInstallation: {
        networkMirror: {
          url: providerMirror
          include: ['registry.terraform.io/*/*']
        }
        direct: {
          exclude: ['registry.terraform.io/*/*']
        }
      }
    }
  }
}
//SETTINGS

resource terraformRecipes 'Radius.Core/recipePacks@2025-08-01-preview' = {
  name: 'terraform-recipes'
  properties: {
    recipes: {
      //RECIPE
      'MyCompany.Data/redisCaches': {
        kind: 'terraform'
        source: 'https://files.example.com/modules/redis-cache-0.1.0.zip'
      }
      //RECIPE
    }
  }
}

resource dev 'Radius.Core/environments@2025-08-01-preview' = {
  name: 'dev'
  properties: {
    recipePacks: [
      terraformRecipes.id
    ]
    terraformSettings: terraformSettings.id
    providers: {
      kubernetes: {
        namespace: 'dev'
      }
    }
  }
}
