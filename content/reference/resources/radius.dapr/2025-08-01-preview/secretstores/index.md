---
type: docs
title: "Radius.Dapr/secretStores@2025-08-01-preview"
linkTitle: "SecretStores"
---

{{< schemaExample >}}

## Description

The Radius.Dapr/secretStores Resource Type deploys a [Dapr secret store](https://docs.dapr.io/developing-applications/building-blocks/secrets/) component. It replaces the legacy `Applications.Dapr/secretStores` Resource Type. This Resource Type is in preview.

If you do not set `componentType`, the Kubernetes recipe deploys a `secretstores.kubernetes` component. The component reads Kubernetes secrets in the namespace of the Application. The recipe does not deploy a backing secret store.

```bicep
resource secretStore 'Radius.Dapr/secretStores@2025-08-01-preview' = {
  name: 'secretstore'
  properties: {
    environment: environment
    application: myApplication.id
  }
}
```

To use a different Dapr secret store, set `componentType`, `version`, and `metadata`. Use `secretKeyRef` for secret values. A `secretKeyRef` reads a Kubernetes secret.

```bicep
resource secretStore 'Radius.Dapr/secretStores@2025-08-01-preview' = {
  name: 'secretstore'
  properties: {
    environment: environment
    application: myApplication.id
    componentType: 'secretstores.hashicorp.vault'
    version: 'v1'
    metadata: {
      vaultAddr: {
        value: 'https://vault.vault.svc.cluster.local:8200'
      }
      vaultToken: {
        secretKeyRef: {
          name: 'vault-token'
          key: 'token'
        }
      }
    }
  }
}
```

Other Dapr components can read secrets from this secret store. Set `auth.secretStore` on the component to the name of this secret store. See [Use Dapr with Radius]({{< ref "/integrations/dapr#reference-secrets-from-a-dapr-component" >}}).

The Dapr component name is the resource name. A container connection injects the component name in the `CONNECTION_<CONNECTION-NAME>_COMPONENTNAME` environment variable. A connection does not limit which Dapr apps can use the component. Set `scopes` to the `appId` values of the consumer containers.

### Secret read access

The Dapr sidecar reads Kubernetes secrets with the ServiceAccount of its Pod. The Dapr Helm chart gives the `default` ServiceAccount read access to secrets only in the `default` namespace. In other namespaces, a platform engineer must give the sidecar read access to the secrets that it needs. The recipe does not give this access.

## Recipes

| Platform | IaC language | Status |
|----------|--------------|--------|
| Kubernetes | Bicep, Terraform | Alpha |
| Amazon EKS, Azure AKS, Azure Container Apps | Not applicable | Planned |

See [Use Dapr with Radius]({{< ref "/integrations/dapr#choose-recipes" >}}) to choose recipes.

## Migrate from Applications.Dapr/secretStores

| Legacy property | New property |
|-----------------|--------------|
| `resourceProvisioning: 'manual'` | Set `componentType`. |
| `resourceProvisioning: 'recipe'` | Do not set `componentType`. |
| `type` | `componentType`. |
| `recipe` | Not used. Platform engineers register recipes in the Environment. |
| `metadata`, `version`, `componentName` | No change. |
| Not available | `scopes`. Limits the Dapr apps that can load the component. |

## Top-Level Properties

| Property | Type | Description |
|----------|------|-------------|
| `application` | string | (Optional) The Radius Application ID. `myApplication.id` for example. |
| `componentName` | string | (Read Only) The name of the Dapr component. Use this value with the Dapr client. |
| `componentType` | string | (Optional) The Dapr component type, such as `secretstores.kubernetes` or `secretstores.azure.keyvault`. Defaults to `secretstores.kubernetes`. See the [Dapr supported secret stores](https://docs.dapr.io/reference/components-reference/supported-secret-stores/). |
| `environment` | string | (Required) The Radius Environment ID. Typically set by the rad CLI. Typically value should be `environment`. |
| `metadata` | [object](#metadata) | (Optional) Map of Dapr component metadata names to values. Each entry sets `value` or `secretKeyRef`. Do not put secret values in `value`. |
| `scopes` | array of string | (Optional) The Dapr app IDs that can use this component. Set each value to the `daprSidecar.appId` of a consumer container. If not set, every Dapr app in the namespace can use the component. |
| `version` | string | (Optional) The Dapr component version. Defaults to `v1`. |

## Object Properties

### `metadata` {#metadata}

Each entry in the map has these properties:

| Property | Type | Description |
|----------|------|-------------|
| `secretKeyRef` | object | (Optional) A reference to a Kubernetes secret. It has the required properties `name` (the secret name) and `key` (the key in the secret). |
| `value` | string | (Optional) The plain text value of the metadata entry. |
