---
type: docs
title: "Use Radius Canvas with AWS"
linkTitle: "Radius Canvas on AWS"
weight: 3
description: "What Radius Canvas creates in your AWS account, what it provisions for your Application, and AWS limits"
---

This page covers what Radius Canvas creates in your AWS account when you set up an Environment, what the AWS recipes provision for your Application, how to clean up, and AWS limits. To set up an AWS Environment and deploy an Application, follow the [Radius Canvas walkthrough]({{< ref "integrations/github-copilot-app/canvas-extension" >}}) and select the **AWS** tabs.

## What Environment setup creates in AWS

When you select **Create Environment**, Radius uses your AWS CLI session to make the following changes. Before it changes anything, it checks the AWS CLI version, that the EKS cluster is active and accepts access entries, and that the cluster runs the EKS Pod Identity Agent, unless the cluster uses EKS Auto Mode.

| Resource | When Radius creates it | When you delete the Environment |
| -------- | ---------------------- | ------------------------------- |
| GitHub OIDC identity provider for `token.actions.githubusercontent.com` | Only if the account doesn't have one. | Kept. Other repositories in the account can use it. |
| IAM role, `radius-deploy-<owner>-<repo>` by default, tagged `radius-managed`, `radius-repository`, and `radius-repository-id` | When the repository doesn't have a role in the account yet. Later Environments in the same account reuse it. | Kept. Delete it in the IAM console if nothing needs it. |
| Trust for `repo:<owner>/<repo>:environment:<environment>` on the role | For every Environment. | Removed. |
| Inline policy `radius-deploy-<environment>-<repository ID>` on the role, with PowerUserAccess permissions limited to the Environment's Region | For every Environment. | Removed. |
| Inline policy `radius-app-roles-<repository ID>` on the role, which lets it create IAM roles for your containers only under a permissions boundary | Once per repository. | Removed with the repository's last Environment on the role. |
| Permissions boundary `radius-app-boundary-<repository ID>-<environment>` under the IAM path `/radius/apps/<repository ID>/<environment>/` | For every Environment. | Removed when no IAM role for your containers uses it. |
| EKS access entry for the role, with cluster-admin access | For every cluster. | Removed when no other Environment of the repository uses the cluster. Kept for a role that you selected and Radius didn't create. |

Radius also creates a GitHub environment and commits the deployment workflows to the repository, as it does for Azure. In policy and boundary names, the Environment name is lowercased, and a name that IAM can't hold as is ends with a short hash.

The inline policy lets the deploy role create service-linked roles only for Amazon RDS (also used by Amazon DocumentDB), Amazon ElastiCache, Amazon OpenSearch Service, and Amazon MQ. The permissions boundary caps the IAM role that each container gets: it allows at most what the deploy role can do in the Environment's Region, and no IAM actions.

### Use an existing IAM role

If your platform team manages IAM roles, select **use an existing role…** under **Deploy identity**, and then select a role in the account. Radius adds this repository's trust, the Environment's permissions, and cluster access to the role, and never deletes it. Roles that Radius created for another repository aren't listed.

Every repository that a role trusts can use the role's AWS permissions. Share a role only between repositories that belong to the same product.

### Permissions you need for setup

Your AWS CLI identity needs permission to:

- List EKS clusters, read the selected cluster and its add-ons, and read the cluster's VPC, subnets, and route tables for the **Infrastructure** section.
- Create and delete IAM policies.
- Create the IAM role, or update the trust policy and inline policies of an existing role.
- Create EKS access entries and associate access policies with them.
- Create an IAM OIDC identity provider, if the account doesn't have one for GitHub. If you can't, setup stops and shows the `aws iam create-open-id-connect-provider` command for an IAM administrator to run.

## What the AWS recipes provision

When you deploy to an AWS Environment, Radius uses the [`aws-eks` Recipe Pack](https://github.com/radius-project/resource-types-contrib/blob/main/recipe-packs/aws-eks/README.md) to decide which AWS service backs each Radius resource type.

| Dependency | Radius resource type | AWS outcome |
| ---------- | -------------------- | ----------- |
| Containers | `Radius.Compute/containers` | Kubernetes Deployment on the EKS cluster, with its own IAM role through EKS Pod Identity |
| MySQL | `Radius.Data/mySqlDatabases` | Amazon RDS for MySQL |
| PostgreSQL | `Radius.Data/postgreSqlDatabases` | Amazon RDS for PostgreSQL |
| SQL Server | `Radius.Data/sqlServerDatabases` | Amazon RDS for SQL Server, Express edition |
| Redis | `Radius.Data/redisCaches` | Amazon ElastiCache Serverless for Valkey |
| MongoDB | `Radius.Data/mongoDatabases` | Amazon DocumentDB |
| RabbitMQ | `Radius.Messaging/rabbitMQ` | Amazon MQ for RabbitMQ |
| Search | `Radius.AI/search` | Amazon OpenSearch Service |
| Object storage | `Radius.Storage/objectStorage` | Amazon S3 bucket |
| AI models | `Radius.AI/models` | Amazon Bedrock model. No AWS resource is created. |

Container images, routes, persistent volumes, and secrets use the same Kubernetes recipes as on Azure.

In the **Planned** view, a resource whose recipe Radius Canvas recognizes shows its AWS service, such as **Amazon RDS for MySQL**.

<!-- Screenshot placeholder: aws-planned-application-graph.png, the Planned view for an AWS Environment with an application node labeled Amazon EKS and a MySQL node labeled Amazon RDS for MySQL. -->
{{< image src="aws-planned-application-graph.png" alt="Planned view for an AWS Environment showing Amazon EKS and Amazon RDS for MySQL" width=800px >}}
<br />

After a deployment, select a resource in the **Deployed** view, and then select **View in AWS console** to open that service's list in the AWS console. Resources without an AWS resource, such as Bedrock models, have no link.

<!-- Screenshot placeholder: aws-deployed-application-graph.png, the Deployed view for an AWS Environment with the details panel open and the View in AWS console link. -->
{{< image src="aws-deployed-application-graph.png" alt="Deployed view for an AWS Environment with a View in AWS console link" width=800px >}}
<br />

### What your Application needs on AWS

The same application definition deploys to Azure and AWS, but some AWS services behave differently. Check these before you deploy:

- **Network access.** Databases, caches, brokers, and search domains join the EKS cluster security group. Pods whose traffic doesn't use that security group, for example pods on nodes with launch template security groups or pods with security groups for pods, need an inbound rule for the service's ports: 3306 for MySQL, 5432 for PostgreSQL, 1433 for SQL Server, 27017 for DocumentDB, 6379 and 6380 for Redis, 5671 and 443 for Amazon MQ, and 443 for OpenSearch. If a pod can't reach the service, the deploy still succeeds and the Application fails when it connects.
- **AWS credentials.** Each container gets its own IAM role through EKS Pod Identity, with permissions only for the resources it connects to. No access keys are stored. Use an [AWS SDK version that supports EKS Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-id-minimum-sdk.html).
- **TLS.** DocumentDB, ElastiCache, and Amazon MQ accept only TLS connections. RDS and DocumentDB server certificates come from the Amazon RDS certificate authority, so clients that verify the certificate need the [RDS CA bundle](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html).
- **MongoDB.** Before you deploy, create a Kubernetes Secret in the Environment's namespace, with the administrator password in its `password` key. For a resource name of up to 43 lowercase characters, name it `<resource name>-mongodb-credentials`. For other names, a failed deploy reports the Secret name the recipe expects. Create the namespace first if it doesn't exist yet. Without the Secret, the deploy fails and creates nothing in AWS.
- **RabbitMQ.** Set a `password` on the resource. Clients connect with `amqps://` on port `5671`. You can't change the username or password after the broker exists.
- **Redis.** Clients must use TLS and a client in Redis Cluster mode. The cache has no password.
- **Object storage.** The bucket serves the S3 API, not the Azure Blob API, so use an S3 client. The `protocol` output is `s3`.
- **AI models.** Applications call the model with a Bedrock Runtime client, without an API key. The default model is `global.amazon.nova-2-lite-v1:0`, an inference profile that can run requests in any commercial AWS Region.
- **Search.** Applications sign requests to OpenSearch with their AWS credentials. There is no API key, and an application written for Azure AI Search doesn't work against OpenSearch without changes.

For each service's settings and limits, see the [`aws-eks` Recipe Pack README](https://github.com/radius-project/resource-types-contrib/blob/main/recipe-packs/aws-eks/README.md).

## Clean up on AWS

**Delete Deployment** removes the AWS resources that the recipes created, with these exceptions:

- Amazon RDS and Amazon DocumentDB keep a final snapshot, and AWS bills its storage until you delete it.
- S3 deletes only empty buckets. While a bucket has objects, the delete retries for about 41 minutes and then fails with `The bucket you tried to delete is not empty`. Empty the bucket, for example with `aws s3 rm s3://<bucket> --recursive`, and then delete the deployment again.
- The MongoDB password Secret that you created stays in the namespace.

Deleting the Environment removes what the Environment added to the IAM role and the cluster, as listed in [What Environment setup creates in AWS](#what-environment-setup-creates-in-aws). The progress panel lists what was removed and what was kept. Radius never deletes the IAM role or the GitHub OIDC identity provider, because other Environments or repositories might use them. If nothing needs the role, delete it in the [AWS IAM console](https://console.aws.amazon.com/iam/home#/roles).

Radius doesn't delete the EKS cluster, its VPC, or its subnets.

## Limits

- **Regions.** Only commercial AWS Regions are supported. S3 buckets can't be created in Middle East (Bahrain), `me-south-1`, or Middle East (UAE), `me-central-1`. The default Bedrock model can't be called from every Region, for example `sa-east-1`.
- **Environments per IAM role.** A repository gets one IAM role per AWS account. Each Environment adds an inline policy to the role, and IAM's 10,240-character inline policy limit, which can't be raised, fits about 14 Environments. Each Environment also adds trust to the role's trust policy, which has a length quota that an AWS administrator can raise.
- **Namespaces.** A namespace backs one Environment. Use a namespace that no other Environment on the cluster uses.
- **Subnets.** Subnets must be in the cluster's VPC and span at least two Availability Zones. Local Zone, Wavelength Zone, and Outpost subnets can't be selected. Select at most one subnet per Availability Zone: an ElastiCache cache fails to deploy when two subnets share a zone.
- **Nodes.** EKS Pod Identity works only for Linux pods on EC2 nodes, so pods on Fargate or Windows nodes get no AWS credentials. SQL Server database creation runs in a pod that needs an amd64 Linux node.
- **Availability.** The recipes create single-instance services: single-AZ RDS instances, a one-instance DocumentDB cluster, a single-instance Amazon MQ broker, and a one-node OpenSearch domain. They have no failover.

## Troubleshooting on AWS

- **`No active AWS CLI session`.** Select **Sign in to AWS CLI** to run `aws sso login`, or run `aws configure` if you use static credentials, and then verify again.
- **`Your AWS CLI session is signed in to account <account>, but the requested account is <account>`.** Sign in to the account in the credential profile, or correct the account ID, and then retry.
- **The AWS CLI version is too old.** Radius needs AWS CLI 2.15.3 or later, the first release with EKS access entries. [Upgrade the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html), and then retry.
- **`Cluster <cluster> uses CONFIG_MAP authentication`.** Radius grants cluster access with an access entry. Enable access entries, and then retry:

  ```bash
  aws eks update-cluster-config --name <cluster> --region <region> --access-config authenticationMode=API_AND_CONFIG_MAP
  ```

- **`Cluster <cluster> doesn't have the EKS Pod Identity Agent add-on`.** Install the add-on, and then retry:

  ```bash
  aws eks create-addon --cluster-name <cluster> --addon-name eks-pod-identity-agent --region <region>
  ```

- **`Account <account> has no GitHub identity provider, and the signed-in identity could not create one`.** Ask an IAM administrator to run the command shown, and then retry.
- **`An IAM role named <role> already exists, but Radius did not create it`.** Choose a different name, or select that role with **use an existing role…**.
- **`The signed-in AWS identity is not permitted to create IAM roles`.** Select an existing role, or ask an IAM administrator to allow `iam:CreateRole`.
- **`IAM role <role> has reached the 10,240-character inline-policy limit`.** Delete an Environment that you no longer use, or choose another role.
- **The first Search deploy in an account fails with `you must enable a service-linked role`.** OpenSearch Service creates its service-linked role during that deploy but doesn't wait for it. Deploy again. To avoid the failure, create the role first with `aws iam create-service-linked-role --aws-service-name opensearchservice.amazonaws.com`.
- **The first database or cache deploy in a new account fails with a service-linked role error.** AWS usually creates the role during that deploy, but ElastiCache can fail with `ServiceLinkedRoleNotFoundFault`. Deploy again, or create the role first with `aws iam create-service-linked-role --aws-service-name rds.amazonaws.com`, or `elasticache.amazonaws.com` for a cache.
- **The Application can't connect to a database, cache, broker, or search domain.** Check that the pod's traffic can reach the service through the EKS cluster security group. See [What your Application needs on AWS](#what-your-application-needs-on-aws).
- **A container gets no AWS credentials, or gets `AccessDenied`.** Check that the cluster runs the EKS Pod Identity Agent, that the pod runs on a Linux EC2 node, that the AWS SDK supports EKS Pod Identity, and that the container connects to the resource in the application definition.
