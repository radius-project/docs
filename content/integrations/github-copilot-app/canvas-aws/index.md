---
type: docs
title: "Use Radius Canvas with AWS"
linkTitle: "Radius Canvas on AWS"
weight: 3
description: "What Radius Canvas creates in your AWS account, what your Application needs on AWS, and how to clean up"
---

To deploy to AWS, follow the [Radius Canvas walkthrough]({{< ref "integrations/github-copilot-app/canvas-extension" >}}) and select the **AWS** tabs. This page explains what Radius creates in your AWS account, what your Application needs on AWS, how to clean up, and how to fix common problems.

## What Radius creates in AWS

When you select **Create Environment**, Radius uses your AWS CLI sign-in to set up the following:

- **GitHub OIDC identity provider.** Lets GitHub Actions sign in to your AWS account without stored secrets. Radius creates it only if the account doesn't have one.
- **Deploy role.** The IAM role that GitHub Actions uses to deploy. One repository gets one deploy role per AWS account, and later Environments reuse it.
- **Permissions for the Environment.** Radius lets GitHub Actions in this repository and Environment sign in as the deploy role. It gives the role a policy based on PowerUserAccess, limited to the Environment's Region and without permission to manage EKS cluster access, plus a policy that lets it create IAM roles for your containers only under the permissions boundary below.
- **Cluster access.** Radius gives the deploy role cluster-admin access to the EKS cluster.
- **Container permissions limit.** Each containers resource in your Application gets its own IAM role. A permissions boundary caps what those roles can do: at most what the deploy role can do in the Region, and no IAM changes.

Radius also creates a GitHub environment and commits the deployment workflows to the repository, as it does for Azure.

### Use a role your platform team manages

Under **Deploy identity**, select **use an existing role…**, and then select a role. Radius adds this repository's sign-in, the Environment's permissions, and cluster access to the role, and never deletes it. Roles that Radius created for another repository aren't listed.

Every repository that can sign in as a role can use all of its permissions. Share a role only between repositories that belong to the same product.

### Permissions you need

Your AWS CLI sign-in needs permission to:

- List and read EKS clusters and their add-ons, VPCs, subnets, route tables, and Availability Zones.
- List the namespaces on the cluster with `kubectl`.
- List and read IAM roles and OIDC identity providers.
- Create, tag, and delete IAM policies.
- Create and tag IAM roles, or update the role you select: add inline policies and update its trust policy.
- Create EKS access entries and attach EKS access policies to them.
- Create an IAM OIDC identity provider, if the account doesn't have one for GitHub. If you can't, Radius shows a command for an IAM administrator to run.

## What your Application gets on AWS

Each dependency in your Application becomes an AWS service. Some services need changes to your Application. Check this table before you deploy.

| Dependency | AWS service | Port | What your Application needs |
| ---------- | ----------- | ---- | --------------------------- |
| MySQL | Amazon RDS for MySQL | 3306 | Clients that verify the server certificate need the [RDS CA bundle](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html). |
| PostgreSQL | Amazon RDS for PostgreSQL | 5432 | Same as MySQL. |
| SQL Server | Amazon RDS for SQL Server, Express edition | 1433 | Same as MySQL. Also retry the first connection. The database can appear a few minutes after the deploy finishes. |
| Redis | Amazon ElastiCache Serverless for Valkey | 6379, 6380 | Use TLS and a Redis client in cluster mode. |
| MongoDB | Amazon DocumentDB | 27017 | Before you deploy, create a Kubernetes Secret in the Environment's namespace with the password in a `password` key. Name it `<resource name>-mongodb-credentials`. If the deploy fails, it shows the name it expects. Clients need the RDS CA bundle. |
| RabbitMQ | Amazon MQ for RabbitMQ | 5671, 443 | Set a password on the resource. Connect with `amqps://`. You can't change the username or password later. |
| Search | Amazon OpenSearch Service | 443 | Sign requests with the container's AWS credentials. There is no API key. |
| Object storage | Amazon S3 | none | Use an S3 client, not an Azure Blob client. |
| AI models | Amazon Bedrock | none | Call the model with a Bedrock Runtime client. There is no API key. |

Secrets, persistent volumes, and routes stay on Kubernetes. Bedrock creates no AWS resource.

Containers run on the EKS cluster. Each containers resource gets its own IAM role through [EKS Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-identities.html), with permissions only for the resources it connects to, so no access keys are stored. Use an [AWS SDK version that supports EKS Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-id-minimum-sdk.html).

Your pods must be able to reach each service on its port. The services join the EKS cluster security group. If your nodes or pods use other security groups, add an inbound rule to the cluster security group for each port. Without it, the deploy succeeds but your Application can't connect.

Bedrock uses the `global.amazon.nova-2-lite-v1:0` model by default, which can run requests in any commercial Region.

In the **Planned** view, resources show their AWS service when Radius Canvas recognizes it, such as **Amazon RDS for MySQL**.

<!-- Screenshot placeholder: aws-planned-application-graph.png, the Planned view for an AWS Environment with an application node labeled Amazon EKS and a MySQL node labeled Amazon RDS for MySQL. -->
{{< image src="aws-planned-application-graph.png" alt="Planned view for an AWS Environment showing Amazon EKS and Amazon RDS for MySQL" width=800px >}}
<br />

<!-- Screenshot placeholder: aws-deployed-application-graph.png, the Deployed view for an AWS Environment with the details panel open and the View in AWS console link. -->
{{< image src="aws-deployed-application-graph.png" alt="Deployed view for an AWS Environment with a View in AWS console link" width=800px >}}
<br />

For more about each service, see the [`aws-eks` Recipe Pack README](https://github.com/radius-project/resource-types-contrib/blob/main/recipe-packs/aws-eks/README.md).

## Clean up on AWS

When you delete a deployment, Radius deletes the AWS services it created, except:

- RDS and DocumentDB keep a final snapshot. AWS bills it until you delete it.
- An S3 bucket that still has objects. The delete fails after about 41 minutes. Empty the bucket with `aws s3 rm s3://<bucket> --recursive`, and then delete again.
- The MongoDB password Secret that you created.

When you delete the Environment, Radius removes its permissions and cluster access from the deploy role. The progress panel lists what was removed and what was kept. Radius keeps:

- The deploy role and the GitHub OIDC identity provider, because other Environments or repositories might use them. If nothing needs the deploy role, delete it in the [AWS IAM console](https://console.aws.amazon.com/iam/home#/roles).
- Cluster access for a role you selected, or that another Environment on the cluster uses.
- The EKS cluster, its VPC, and its subnets.

## Limits

- Only commercial AWS Regions are supported. S3 buckets can't be created in `me-south-1` or `me-central-1`, which don't have the S3 account regional namespace that the recipe uses, and the default Bedrock model isn't available in every Region, such as `sa-east-1`.
- A deploy role fits about 14 Environments.
- Each namespace backs one Environment.
- Subnets must span at least two Availability Zones, with at most one subnet per zone. Local Zone, Wavelength Zone, and Outpost subnets aren't supported.
- Containers get AWS credentials only on Linux EC2 nodes, not on Fargate or Windows nodes. SQL Server needs an amd64 Linux node.
- Databases, brokers, and search domains run as a single instance, with no failover. Redis runs across Availability Zones.

## Troubleshooting on AWS

- If you see `No active AWS CLI session`, select **Sign in to AWS CLI**, or run `aws configure` if you use static credentials.
- If your AWS CLI is signed in to a different account, sign in to the account in the credential profile, or fix the account ID.
- If your AWS CLI is older than 2.15.3, [upgrade it](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html).
- If the cluster uses `CONFIG_MAP` authentication, turn on access entries:

  ```bash
  aws eks update-cluster-config --name <cluster> --region <region> --access-config authenticationMode=API_AND_CONFIG_MAP
  ```

- If the cluster doesn't have the EKS Pod Identity Agent add-on, install it:

  ```bash
  aws eks create-addon --cluster-name <cluster> --addon-name eks-pod-identity-agent --region <region>
  ```

- If you can't create the GitHub OIDC identity provider, ask an IAM administrator to run the command Radius shows.
- If you can't create IAM roles, select an existing role, or ask an IAM administrator to allow `iam:CreateRole`.
- If an IAM role with that name already exists, choose a different name. If Radius didn't create that role, you can select it with **use an existing role…** instead.
- If setup says the deploy role reached its inline-policy limit or trust policy size limit, delete an Environment you no longer use, or choose another role.
- If the first Search deploy in an account fails with `you must enable a service-linked role`, deploy again.
- If the first database or cache deploy in an account fails with a service-linked role error, deploy again.
- If your Application can't connect to a service, check that your pods can reach its port. See [What your Application gets on AWS](#what-your-application-gets-on-aws).
- If a container gets no AWS credentials or gets `AccessDenied`, check that the cluster has the EKS Pod Identity Agent, the pod runs on a Linux EC2 node, its AWS SDK supports EKS Pod Identity, and the container connects to the resource.
