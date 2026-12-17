---
type: docs
title: "Radius.Dapr/stateStores@2025-08-01-preview"
linkTitle: "StateStores"
---

{{< schemaExample >}}

## Description

The Radius.Dapr/stateStores Resource Type deploys a [Dapr state store](https://docs.dapr.io/developing-applications/building-blocks/state-management/) component. It replaces the legacy `Applications.Dapr/stateStores` Resource Type. This Resource Type is in preview.

If you do not set `componentType`, the Kubernetes recipe deploys a Redis instance and a `state.redis` component that uses it. Use this mode for development and test only.

```bicep
resource stateStore 'Radius.Dapr/stateStores@2025-08-01-preview' = {
  name: 'statestore'
  properties: {
    environment: environment
    application: myApplication.id
  }
}
```

To use a different Dapr state store, set `componentType`, `version`, and `metadata`. The recipe then deploys only the Dapr component. Use `secretKeyRef` and `auth.secretStore` for secret values.

```bicep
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

To use the state store, enable the Dapr sidecar on a container and connect the container to the state store.

```bicep
resource backend 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'backend'
  properties: {
    environment: environment
    application: myApplication.id
    containers: {
      backend: {
        image: 'myregistry/backend:latest'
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
        appId: 'backend'
        appPort: 3000
      }
    }
  }
}
```

The Dapr component name is the resource name. On compatible Kubernetes Container Recipes, the connection injects environment variables named `CONNECTION_<CONNECTION-NAME>_<PROPERTY-NAME>`. In this example, the application reads the component name from `CONNECTION_ORDERS_COMPONENTNAME`.

A connection does not limit which Dapr apps can use the component. Set `scopes` to the `appId` values of the consumer containers.

## Recipes

| Platform | IaC language | Status |
|----------|--------------|--------|
| Kubernetes | Bicep, Terraform | Alpha |
| Amazon EKS, Azure AKS, Azure Container Apps | Not applicable | Planned |

See [Use Dapr with Radius]({{< ref "/integrations/dapr#choose-recipes" >}}) to choose recipes.

## Migrate from Applications.Dapr/stateStores

| Legacy property | New property |
|-----------------|--------------|
| `resourceProvisioning: 'manual'` | Set `componentType`. The recipe then deploys only the component. |
| `resourceProvisioning: 'recipe'` | Do not set `componentType`. |
| `type` | `componentType`. |
| `recipe` | Not used. Platform engineers register recipes in the Environment. |
| `resources` | Not used. |
| `metadata`, `version`, `auth`, `componentName` | No change. |
| Not available | `scopes`. Limits the Dapr apps that can load the component. |

## Top-Level Properties

| Property | Type | Description |
|----------|------|-------------|
| `application` | string | (Optional) The Radius Application ID. `myApplication.id` for example. |
| `auth` | [object](#auth) | (Optional) Authentication settings for the Dapr component. |
| `componentName` | string | (Read Only) The name of the Dapr component. Use this value with the Dapr client. |
| `componentType` | string | (Optional) The Dapr component type, such as `state.redis` or `state.postgresql`. If not set, the recipe deploys a default Redis state store. See the [Dapr supported state stores](https://docs.dapr.io/reference/components-reference/supported-state-stores/). |
| `environment` | string | (Required) The Radius Environment ID. Typically set by the rad CLI. Typically value should be `environment`. |
| `metadata` | [object](#metadata) | (Optional) Map of Dapr component metadata names to values. Each entry sets `value` or `secretKeyRef`. Do not put secret values in `value`. In default mode, these entries override the default metadata. |
| `scopes` | array of string | (Optional) The Dapr app IDs that can use this component. Set each value to the `daprSidecar.appId` of a consumer container. If not set, every Dapr app in the namespace can use the component. |
| `version` | string | (Optional) The Dapr component version. Defaults to `v1`. |

## Object Properties

### `auth` {#auth}

| Property | Type | Description |
|----------|------|-------------|
| `secretStore` | string | (Optional) The name of the Dapr secret store component that resolves `secretKeyRef` values. Defaults to the Kubernetes secret store. |

### `metadata` {#metadata}

Each entry in the map has these properties:

| Property | Type | Description |
|----------|------|-------------|
| `secretKeyRef` | object | (Optional) A reference to a value in the Dapr secret store set in `auth.secretStore`. It has the required properties `name` (the secret name) and `key` (the key in the secret). |
| `value` | string | (Optional) The plain text value of the metadata entry. |
