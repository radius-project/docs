---
type: docs
title: "Radius.Storage/objectStorage@2025-08-01-preview"
linkTitle: "ObjectStorage"
---

{{< schemaExample >}}

## Description

The Radius.Storage/objectStorage Resource Type deploys an object storage
container (an S3-style bucket / Azure Blob container / GCS bucket). To deploy
one, add an objectStorage resource to the application definition Bicep file.
Developers do not supply account keys. Managed Azure Storage generates its
keys. For the Kubernetes Blob Bicep recipe, the platform engineer supplies
an existing Kubernetes Secret name; Terraform retains generated keys in state.
```bicep
resource store 'Radius.Storage/objectStorage@2025-08-01-preview' = {
  name: 'store'
  properties: {
    environment: environment
    application: myApplication.id
    containerName: 'data'
  }
}
```

To connect your container to the store, create a connection from the
Container resource to the store as shown below. This verification test is
provisioning-only because the stock demo image has no Azure Blob backend, but
the type still exposes a connection surface for applications that can use it.
```bicep
resource frontend 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'frontend'
  properties: {
    application: myApplication.id
    environment: environment
    container: {
      image: 'frontend:1.25'
    }
    connections: {
      storage: {
        source: store.id
      }
    }
  }
}
```

On compatible Kubernetes Container Recipes, the connection injects environment
variables into the container for the storage properties. The variables are
named `CONNECTION_<CONNECTION-NAME>_<PROPERTY-NAME>`. In this example the
connection name is `storage` so the environment variables will be:

- CONNECTION_STORAGE_CONTAINERNAME
- CONNECTION_STORAGE_ENDPOINT
- CONNECTION_STORAGE_ACCOUNTNAME
- CONNECTION_STORAGE_CONNECTIONSTRING (secret-backed)
- CONNECTION_STORAGE_ACCOUNTKEY (secret-backed)

With Radius control-plane support from `radius-project/radius#12709` and
Kubernetes Container Recipe support from `resource-types-contrib#300` or
later, the same connection injects `connectionString` and `accountKey` through
Kubernetes secret references. For custom, older, or mixed-version Kubernetes
deployments, use `store.properties.secrets.name` as the `secretName` and the
desired key in an explicitly authored `secretKeyRef`.

The Azure and Kubernetes recipes expose the Azure Blob API. Kubernetes
recipes use Azurite, not managed Azure Storage. The AWS recipe creates an
Amazon S3 bucket and returns `protocol` `s3`. S3 uses a different API and
requires different application code; changing a recipe does not translate
requests or migrate data. Read `protocol` to tell them apart.

On Amazon S3 the connection injects these variables, and no keys:

- CONNECTION_STORAGE_PROTOCOL (`s3`)
- CONNECTION_STORAGE_CONTAINERNAME (the bucket name)
- CONNECTION_STORAGE_ENDPOINT
- CONNECTION_STORAGE_REGION

The container gets AWS credentials for the bucket from its own IAM role,
which an AWS SDK finds through its default credential chain. Pass the
bucket name and Region to the S3 client.

## Top-Level Properties

| Property | Type | Description |
|----------|------|-------------|
| `accountName` | string | (Read Only) The Blob account name. Set by the recipe or mapped from the Azure module's name output. |
| `application` | string | (Optional) The Radius Application ID. `myApplication.id` for example. |
| `awsIamPolicy` | string | (Read Only) The JSON IAM policy that lets a connected container use the Amazon S3 bucket. Set by the Amazon S3 recipe. The AWS EKS containers recipe adds it to the container's IAM role. |
| `codeReference` | string | Optional URI to the source code of this resource type. ex: https://github.com/radius-project/radius/blob/4fab87e8127adf1db6f43b7029d5235fbe82c5c9/cmd/controller/main.go#L27 |
| `connections` | [object](#connections) | Map of connection name to connection data. |
| `containerName` | string | (Optional) The object container (blob container / S3 bucket) name to create inside the storage account. Defaults to `data` if not provided. The Amazon S3 recipe replaces it with the name of the bucket it creates, because S3 bucket names must be unique. |
| `endpoint` | string | (Read Only) The Blob account endpoint, or the regional Amazon S3 endpoint. Set by the recipe or mapped from the Azure module's primaryBlobEndpoint output. |
| `environment` | string | (Required) The Radius Environment ID. Typically set by the rad CLI. Typically value should be `environment`. |
| `protocol` | string | (Read Only) The API served by the recipe. Kubernetes Blob recipes return azureBlob, and the Amazon S3 recipe returns s3. Older recipes can omit this property.<br />Allowed values: `azureBlob`, `s3`. |
| `region` | string | (Read Only) The AWS Region of the Amazon S3 bucket. Set by the Amazon S3 recipe. |
| `secrets` | [object](#secrets) | (Read-only) Recipe secrets. The reserved `name` sub-property references the managed Radius.Security/secrets resource Radius materializes from the Recipe's `result.secrets`; the other sub-properties declare secret keys whose values are written only into that managed secret (never onto this resource). Consumers bind a key into a container env var via `secretKeyRef`, using `<resource>.properties.secrets.name` as `secretName`. |

## Object Properties

### `connections` {#connections}

| Property | Type | Description |
|----------|------|-------------|
| `disableDefaultEnvVars` | boolean | Disables the automatic injection of environment variables from the connected resource's properties. |
| `source` | string | Resource ID of the source resource for this connection. |

### `secrets` {#secrets}

| Property | Type | Description |
|----------|------|-------------|
| `accountKey` | string | (Read Only) The Blob account access key, delivered through the managed secret. |
| `connectionString` | string | (Read Only) The Azure Blob connection string, delivered through the managed secret. This is not an S3 connection string. |
| `name` | string | (Reserved) Name of the managed Radius.Security/secrets resource. Use as `secretName` in a container `secretKeyRef`. |
