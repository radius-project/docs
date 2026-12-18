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
`Radius.Dapr` is in preview. Radius does not register these Resource Types or include their recipes in the default Recipe Pack yet. A platform engineer must set up both before you can deploy the examples.
{{% /alert %}}

## Prerequisites

- Install [Radius]({{< ref "/installation" >}}) on your Kubernetes cluster and configure your development workstation.
- [Install the Dapr control plane](https://docs.dapr.io/operations/hosting/kubernetes/kubernetes-deploy/) on the same cluster. The recipes do not install Dapr.
- Have a platform engineer [register the Resource Types and assign a Recipe Pack](#choose-recipes). Configure the `dapr` extension in `bicepconfig.json` before you use the examples.

## Dapr Resource Types

Each `Radius.Dapr` resource uses a recipe to deploy a Dapr component. The platform engineer selects the recipe and its defaults. See the linked definitions for the preview schemas.

| Dapr building block | Resource Type |
| --- | --- |
| State management | [`Radius.Dapr/stateStores`](https://github.com/radius-project/resource-types-contrib/blob/main/Dapr/stateStores/stateStores.yaml) |
| Pub/sub | [`Radius.Dapr/pubSubBrokers`](https://github.com/radius-project/resource-types-contrib/blob/main/Dapr/pubSubBrokers/pubSubBrokers.yaml) |
| Secrets | [`Radius.Dapr/secretStores`](https://github.com/radius-project/resource-types-contrib/blob/main/Dapr/secretStores/secretStores.yaml) |
| Configuration | [`Radius.Dapr/configurationStores`](https://github.com/radius-project/resource-types-contrib/blob/main/Dapr/configurationStores/configurationStores.yaml) |

The preview does not cover Dapr bindings, actors, or workflows.

{{% alert title="Existing Applications" color="info" %}}
`Applications.Dapr` remains supported while `Radius.Dapr` is in preview. Changing a Resource Type creates a separate Radius resource. The default recipe can also create a new backing store. Before switching an existing Application, plan how to retain or move its data, and test the new component before you retire the old one. See the [contributed type guides](https://github.com/radius-project/resource-types-contrib/tree/main/Dapr) for property mappings.
{{% /alert %}}

## Configure a sidecar and building block

The following example defines:

- A container with a Dapr sidecar.
- A Dapr state store named `statestore`.
- A connection from the container to the state store.

```bicep
extension radius
extension dapr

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
- `config` is the optional name of a Dapr `Configuration` custom resource on the cluster. It controls sidecar settings such as tracing and metrics. It does not refer to a `Radius.Dapr/configurationStores` resource.

The `Radius.Dapr/stateStores` resource represents a Dapr state store component. The recipe that the Environment selects for this Resource Type creates the component. If you do not set `componentType`, the Kubernetes recipe also deploys a single-replica Redis instance for development and test.

With the contributed Kubernetes recipe, set `componentType`, `version`, and `metadata` to use an existing backing service. See [Dapr Resource Types](#dapr-resource-types) for the preview schemas.

### Use the component name

The Dapr component name is the name of the `Radius.Dapr` resource. In the example, the component name is `statestore`.

With a compatible Kubernetes container recipe, the connection named `orders` gives the container the component name in the `CONNECTION_ORDERS_COMPONENTNAME` environment variable. The variable name is `CONNECTION_<CONNECTION-NAME>_COMPONENTNAME`. Use the variable in your code instead of copying the component name into the container configuration.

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

The referenced secret must exist in the selected Dapr secret store. With `secretstores.kubernetes`, use Kubernetes RBAC to grant the consumer Pod's ServiceAccount read access only to the secrets it needs. `scopes` limits which Dapr apps load the named component. It does not limit Kubernetes API reads or access through Dapr's built-in Kubernetes secret store. See the [Dapr secret store documentation](https://docs.dapr.io/operations/components/setup-secret-store/) for provider-specific configuration.

## Choose recipes

For the preview, a platform engineer must register the types and configure the recipes separately:

1. Download the YAML definitions for the types you need from [Dapr Resource Types](#dapr-resource-types). [Register each definition]({{< ref "/extensibility/resource-types" >}}) with `rad resource-type create --from-file <definition.yaml>`. Registering the types makes them available to the Radius control plane.
1. [Distribute a Bicep extension for those definitions]({{< ref "/installation/dev-workstation#distribute-bicep-extensions-to-developers" >}}). Add it to the `extensions` map in `bicepconfig.json` under the name `dapr`, as used in the example. Include the state store and secret store definitions to use both examples.
1. Choose a Bicep or Terraform recipe from the [`Dapr/<type>` folders](https://github.com/radius-project/resource-types-contrib/tree/main/Dapr). Follow [Manage Recipe Packs]({{< ref "/management/recipe-packs" >}}) to map each Resource Type to a recipe source and assign the Pack to the Environment. The container recipe must also support the Dapr sidecar and connection environment variables.

| Target | IaC language | Status |
| --- | --- | --- |
| Kubernetes, including EKS and AKS | Bicep, Terraform | Alpha: in-cluster components and backing services, or components that connect to existing services |
| Amazon EKS with cloud-managed backing services | TBD | Planned |
| Azure AKS with cloud-managed backing services | TBD | Planned |
| Azure Container Apps | TBD | Planned |

Use the in-cluster Redis defaults for development and test only. With the contributed Kubernetes recipes, setting `componentType` makes the recipe deploy only the Dapr component. It does not provision the backing service.
