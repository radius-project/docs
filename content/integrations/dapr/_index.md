---
type: docs
title: "How to use Dapr and Radius together"
linkTitle: "Use Dapr with Radius"
description: "Learn how to configure Dapr sidecars and building blocks with Radius"
weight: 200
aliases:
  - /guides/dapr/
  - /guides/dapr/overview/
  - /guides/dapr/how-to-dapr-sidecar/
  - /guides/dapr/how-to-dapr-building-block/
  - /guides/dapr/how-to-dapr-secrets/
  - /guides/applications/dapr/
  - /guides/applications/dapr/overview/
  - /guides/applications/dapr/how-to-dapr-sidecar/
  - /guides/applications/dapr/how-to-dapr-building-block/
  - /guides/applications/dapr/how-to-dapr-secrets/
---

Radius integrates with [Dapr](https://dapr.io/) by configuring Dapr sidecars on containers and by modeling Dapr building blocks as Radius resources. Radius deploys the Dapr components with the Application and adds them to the Application graph.

See the [Dapr documentation](https://docs.dapr.io/) for how to install Dapr and use its APIs, SDKs, and building blocks.

{{% alert title="Preview" color="info" %}}
The `Radius.Dapr` Resource Types are in preview. Recipes for Kubernetes are available now. Recipes for Amazon EKS, Azure AKS, and Azure Container Apps (ACA) are planned. Radius does not register the `Radius.Dapr` recipes by default yet. Until it does, a platform engineer must register them. See [Choose recipes](#choose-recipes).
{{% /alert %}}

## What changed

Radius used to support Dapr with built-in `Applications.Dapr` Resource Types. Code in Radius created the Dapr components. You could not change how Radius created them.

Radius now supports Dapr with `Radius.Dapr` Resource Types. A recipe creates the Dapr component. This change gives you these benefits:

- A platform engineer chooses the recipe, and so chooses the component type, version, and metadata. Developers do not need to know these details.
- The same Application definition works on different platforms. Only the recipe changes.
- A platform engineer can replace a recipe or add a new one without a change to Radius.

| Dapr building block | Legacy Resource Type | Resource Type |
|---------------------|----------------------|---------------|
| State management | `Applications.Dapr/stateStores` | [`Radius.Dapr/stateStores`]({{< ref "/reference/resources/radius.dapr/2025-08-01-preview/statestores" >}}) |
| Pub/sub | `Applications.Dapr/pubSubBrokers` | [`Radius.Dapr/pubSubBrokers`]({{< ref "/reference/resources/radius.dapr/2025-08-01-preview/pubsubbrokers" >}}) |
| Secrets | `Applications.Dapr/secretStores` | [`Radius.Dapr/secretStores`]({{< ref "/reference/resources/radius.dapr/2025-08-01-preview/secretstores" >}}) |
| Configuration | `Applications.Dapr/configurationStores` | [`Radius.Dapr/configurationStores`]({{< ref "/reference/resources/radius.dapr/2025-08-01-preview/configurationstores" >}}) |

Dapr bindings, actors, and workflows are not part of this change.

## Configure a sidecar and building block

The following example defines:

- A container with a Dapr sidecar.
- A Dapr state store named `statestore`.
- A connection from the container to the state store.

```bicep
extension radius

@description('The Radius Environment ID. Injected automatically by the rad CLI.')
param environment string

resource myApplication 'Radius.Core/applications@2025-08-01-preview' = {
  name: 'dapr-demo'
  properties: {
    environment: environment
  }
}

resource stateStore 'Radius.Dapr/stateStores@2025-08-01-preview' = {
  name: 'statestore'
  properties: {
    environment: environment
    application: myApplication.id
  }
}

resource demo 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'demo'
  properties: {
    environment: environment
    application: myApplication.id
    containers: {
      demo: {
        image: 'ghcr.io/radius-project/samples/demo:latest'
        ports: {
          web: {
            containerPort: 3000
          }
        }
      }
    }
    connections: {
      orders: {
        source: stateStore.id
      }
    }
    extensions: {
      daprSidecar: {
        appId: 'demo'
        appPort: 3000
      }
    }
  }
}
```

The `daprSidecar` extension on `Radius.Compute/containers` configures Dapr for the container:

- `appId` is the Dapr application ID. Other services use it for service invocation.
- `appPort` is the port where the application listens for requests from the sidecar.
- `config` is the name of a Dapr configuration (optional).

The `Radius.Dapr/stateStores` resource represents a Dapr state store component. The recipe that the Environment selects for this Resource Type creates the component. If you do not set `componentType`, the Kubernetes recipe also deploys a single-replica Redis instance for development and test.

To use a different Dapr component, set `componentType`, `version`, and `metadata` on the resource. See the [Resource Type reference]({{< ref "/reference/resources/radius.dapr" >}}).

### Use the component name

The Dapr component name is the name of the `Radius.Dapr` resource. In the example, the component name is `statestore`.

The connection named `orders` gives the container the component name in the `CONNECTION_ORDERS_COMPONENTNAME` environment variable. The variable name is `CONNECTION_<CONNECTION-NAME>_COMPONENTNAME`. Use the variable in your code. Do not copy the component name into the container configuration.

Application code can pass the component name to the applicable [Dapr building block API or SDK](https://docs.dapr.io/developing-applications/building-blocks/).

### Limit which apps use a component

A connection does not limit which Dapr apps can use a component. Set `scopes` on the resource to the `appId` values of the containers that can use it. If you do not set `scopes`, every Dapr app in the namespace can use the component.

## Configure service invocation

Set a unique `appId` on the Dapr sidecar of each container. A calling service uses the `appId` of the target container to call it through Dapr.

In the example above, other services call the `demo` app ID with the [Dapr service invocation API or SDK](https://docs.dapr.io/developing-applications/building-blocks/service-invocation/). The calling container also needs a Dapr sidecar. It does not need a Radius connection to the target container.

## Reference secrets from a Dapr component

Do not put secret values in `metadata` `value`. Use `secretKeyRef` for sensitive metadata. Select the Dapr secret store with `auth.secretStore`. Use a `Radius.Dapr/secretStores` resource to deploy the secret store:

```bicep
resource secretStore 'Radius.Dapr/secretStores@2025-08-01-preview' = {
  name: 'secretstore'
  properties: {
    environment: environment
    application: myApplication.id
  }
}

resource stateStore 'Radius.Dapr/stateStores@2025-08-01-preview' = {
  name: 'statestore'
  properties: {
    environment: environment
    application: myApplication.id
    componentType: 'state.postgresql'
    version: 'v1'
    metadata: {
      connectionString: {
        secretKeyRef: {
          name: 'pg-credentials'
          key: 'connectionString'
        }
      }
    }
    auth: {
      secretStore: secretStore.properties.componentName
    }
  }
}
```

The referenced secret must exist in the selected Dapr secret store. See the [Dapr secret store documentation](https://docs.dapr.io/operations/components/setup-secret-store/) for provider-specific configuration.

## Choose recipes

Platform engineers choose how Radius creates each Dapr component. A [Recipe Pack]({{< ref "/concepts/recipe-packs" >}}) groups recipes by Resource Type. Assign the Recipe Pack to an Environment. Then Radius uses its recipes when a developer deploys a `Radius.Dapr` resource in that Environment.

The recipes and Resource Types are in the [`resource-types-contrib` repository](https://github.com/radius-project/resource-types-contrib/tree/main/Dapr), in the `Dapr/<type>` folders. See [Manage Recipe Packs]({{< ref "/management/recipe-packs" >}}) to create a Recipe Pack and assign it to an Environment.

| Platform | IaC language | Status |
|----------|--------------|--------|
| Kubernetes | Bicep, Terraform | Alpha |
| Amazon EKS | Not applicable | Planned |
| Azure AKS | Not applicable | Planned |
| Azure Container Apps | Not applicable | Planned |

The Dapr control plane must be installed on the target platform. The recipes do not install it.

The recipe owns the component type, version, and metadata. A developer can set `componentType`, `version`, and `metadata` on the resource to use a different component. The recipe then deploys only the Dapr component and not a backing store.

## Migrate from Applications.Dapr

{{% alert title="Deprecated" color="warning" %}}
The `Applications.Dapr` Resource Types are deprecated. Radius will remove them after `Radius.Dapr` reaches general availability. `Applications.Dapr/configurationStores` stays until a replacement is available. Use the `Radius.Dapr` Resource Types in new Applications.
{{% /alert %}}

To migrate an Application:

1. Make sure a Recipe Pack that includes the `Radius.Dapr` recipes is assigned to the Environment.
1. Replace each `Applications.Dapr` resource with the `Radius.Dapr` resource of the same building block. Keep the same resource `name`, so the Dapr component name does not change.
1. Replace `Applications.Core/containers` with `Radius.Compute/containers`. Change the `daprSidecar` extension from a list item with `kind: 'daprSidecar'` to the `extensions.daprSidecar` object.
1. Update the `environment` and `application` properties as in the examples on this page.
1. Update the property names as shown in the table below.
1. Deploy the Application and check that it works.

| Legacy property | New property |
|-----------------|--------------|
| `resourceProvisioning: 'manual'` | Set `componentType`. The recipe then deploys only the component. |
| `resourceProvisioning: 'recipe'` | Do not set `componentType`. |
| `type` | `componentType`. |
| `recipe` | Not used. Platform engineers register recipes in the Environment. |
| `resources` | Not used. |
| `metadata`, `version`, `auth`, `componentName` | No change. |
| Not available | `scopes`. Limits the Dapr apps that can load the component. |

The `Applications.Dapr/secretStores` type does not have `auth` or `resources`.

### Legacy example

The following example uses the deprecated types. Do not use it for new Applications.

```bicep
extension radius

@description('The Radius Application ID. Injected automatically by the rad CLI.')
param application string

@description('The Radius Environment ID. Injected automatically by the rad CLI.')
param environment string

resource demo 'Applications.Core/containers@2023-10-01-preview' = {
  name: 'demo'
  properties: {
    application: application
    container: {
      image: 'ghcr.io/radius-project/samples/demo:latest'
      ports: {
        web: {
          containerPort: 3000
        }
      }
    }
    extensions: [
      {
        kind: 'daprSidecar'
        appId: 'demo'
        appPort: 3000
      }
    ]
    connections: {
      redis: {
        source: stateStore.id
      }
    }
  }
}

resource stateStore 'Applications.Dapr/stateStores@2023-10-01-preview' = {
  name: 'statestore'
  properties: {
    environment: environment
    application: application
  }
}
```

The legacy connection named `redis` gives the container the `CONNECTION_REDIS_COMPONENTNAME` environment variable.
