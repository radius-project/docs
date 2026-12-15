---
type: docs
title: "Model, visualize, and deploy applications with Radius Canvas"
linkTitle: "Radius Canvas"
weight: 2
description: "Use Radius Canvas to model, visualize, and deploy applications in the GitHub Copilot app"
---

{{% alert title="Preview release" color="info" %}}
The Radius Canvas preview supports containerized applications deployed to Azure and AWS.
{{% /alert %}}

## Prerequisites

Before you begin, you need:

- The latest version of the [GitHub Copilot app](https://docs.github.com/en/copilot/concepts/agents/github-copilot-app).
- The [GitHub CLI](https://cli.github.com/), installed and authenticated with package and workflow access:

  ```bash
  gh auth login --scopes read:packages,write:packages,workflow
  ```

- A GitHub repository with a containerized application. You must own the repository or have write access to it. Fork the repository if necessary.

You also need the following for your cloud:

{{< tabs Azure AWS >}}

{{% codetab %}}

- An Azure subscription. If you don't have one, [create one for free](https://azure.microsoft.com/pricing/purchase-options/azure-account).
- An [Azure Kubernetes Service (AKS) cluster](https://learn.microsoft.com/azure/aks/learn/quick-kubernetes-deploy-cli).
- The [Kubernetes command-line tool (`kubectl`)](https://kubernetes.io/docs/tasks/tools/), installed and configured to access your AKS cluster.
- The [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), installed and authenticated:

  ```bash
  az login
  ```

{{% /codetab %}}

{{% codetab %}}

- An AWS account. Radius Canvas supports commercial AWS Regions, not AWS GovCloud (US) or China.
- An [Amazon EKS cluster](https://docs.aws.amazon.com/eks/latest/userguide/getting-started.html) with:
  - [Access entries turned on](https://docs.aws.amazon.com/eks/latest/userguide/grant-k8s-access.html), so Radius can give the deploy role access to the cluster.
  - The [EKS Pod Identity Agent](https://docs.aws.amazon.com/eks/latest/userguide/pod-id-agent-setup.html) add-on, so your containers get AWS permissions. EKS Auto Mode clusters already include it.
  - Subnets in at least two Availability Zones, one subnet per zone.
  - If your Application uses persistent volumes, the [Amazon EBS CSI driver](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html) add-on and a default StorageClass. Clusters created with `eksctl` or the basic EKS console setup don't include them, unlike AKS.
- The [Kubernetes command-line tool (`kubectl`)](https://kubernetes.io/docs/tasks/tools/), installed and configured to access your EKS cluster.
- The [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) version 2.15.3 or later, signed in to the AWS account, for example with `aws sso login`. If you use static credentials, run `aws configure` instead.
- Permission for your AWS CLI sign-in to:
  - List and read EKS clusters and their add-ons, VPCs, subnets, route tables, and Availability Zones.
  - List the namespaces on the cluster with `kubectl`.
  - List and read IAM roles, OIDC identity providers, and their policies.
  - Create, tag, and delete IAM policies.
  - Create and tag IAM roles, or update the role you select: add and remove inline policies and update its trust policy. Delete a role that Radius created, when it rolls back a failed setup. If you can't create IAM roles, ask your platform team for a role you can select during setup.
  - Create, read, and delete EKS access entries, and attach EKS access policies to them.
  - Create an IAM OIDC identity provider, if the account doesn't have one for GitHub. If you can't, Radius shows a command for an IAM administrator to run.

{{% /codetab %}}

{{< /tabs >}}

### Sample repositories

You can use your own application or fork one of these open-source samples:

- [Docker Example Voting App](https://github.com/dockersamples/example-voting-app)
- [AKS Store Demo](https://github.com/Azure-Samples/aks-store-demo)
- [Example To-do List Application](https://github.com/dockersamples/todo-list-app)
- [Google Cloud Microservices Demo](https://github.com/GoogleCloudPlatform/microservices-demo)

## Step 1: Install the plugin

1. Open the GitHub Copilot app.
2. Open the **Customize** tab in the side menu, and then select **Plugins**. Search for `radius`, and then install the plugin.

   {{< image src="search-and-install-radius-plugin.png" alt="Available plugins filtered to show the Radius plugin with the Install action" width=800px >}}
   <br />

3. Restart your Copilot session so the skills and Radius Canvas become available.

After installation, use the plugin's three-dot menu to update or uninstall it.

## Step 2: Model your Application

1. Create a new Copilot session. Select **GitHub repository**, and then add the repository you want to model.

   {{< image src="select-github-repository.png" alt="GitHub Copilot app menu for starting a session from a GitHub repository" width=500px >}}
   <br />

2. In the Copilot chat, enter:

   ```text
   Show the application graph
   ```

   {{< image src="prompt-show-application-graph.png" alt="Copilot chat prompt to show the application graph" width=800px >}}
   <br />

   Copilot analyzes your source code, manifests, and Dockerfiles, generates an application definition at `.radius/app.bicep`, and opens it in the **Modeled** view of Radius Canvas.

   {{< image src="modeled-application-graph.png" alt="Radius Canvas Modeled view with the Create Environment action" width=800px >}}
   <br />

   The **Application graph** represents the workloads, routes, backing services, and connections Radius identified in the repository.

   Review the graph to confirm that it includes the expected workloads, backing services, infrastructure dependencies, and connections. Select a resource, and then select **View source code** to open the source file where Radius detected it.

3. Select **Create Environment** next to the **Modeled** view to begin configuring the Environment and planning the deployment.

## Step 3: Configure your Environment

An Environment defines where your Application runs and the infrastructure available to it. After you select **Create Environment**, Radius Canvas opens the Environment configuration flow.

{{< tabs Azure AWS >}}

{{% codetab %}}

1. Under **Choose Cloud credentials**, open the credential profile dropdown, and then select **Create new profile**.

   A credential profile is a reusable set of Azure tenant and subscription details that Radius uses to authenticate to Azure and configure OIDC trust for GitHub Actions.

   {{< image src="choose-cloud-credentials.png" alt="Choose cloud credentials step with the option to create a credential profile" width=800px >}}
   <br />

2. Enter a profile name, select **Azure** as the provider, and enter your Azure tenant ID and subscription.

   {{< image src="create-azure-credential-profile.png" alt="Create Credential Profile form for an Azure tenant and subscription" width=800px >}}
   <br />

3. Select **Verify credentials**.
4. After verification succeeds, select **Save and continue**.
5. Next, enter a name for the Environment and select the GitHub account and the saved credential profile under **Connect GitHub to a cloud**.

   {{< image src="connect-github-to-cloud.png" alt="Create Environment form connecting a GitHub account to an Azure credential profile" width=800px >}}
   <br />

6. Under **Deploy identity**, the Microsoft Entra app registration name is already populated.
7. Under **Infrastructure**, select the Azure resource group and AKS cluster. Select an existing Kubernetes namespace or enter a namespace such as `my-app`.
8. Select **Create the Environment**. You can follow the status of the Environment configuration.

   {{< image src="environment-creation-progress.png" alt="Environment creation progress showing deploy identity authorization, configuration, and credential verification" width=800px >}}
   <br />

   Radius establishes OIDC trust with GitHub Actions, so deployment workflows authenticate with short-lived credentials instead of long-lived secrets stored in the repository.

{{% /codetab %}}

{{% codetab %}}

1. Under **Choose cloud credentials**, open the **Credential profile** dropdown, and then select **Create new profile**.

   A credential profile is the AWS account and Region that an Environment deploys into. It doesn't store AWS credentials. Radius uses your AWS CLI sign-in instead.

2. Enter a profile name, select **AWS** as the provider, and enter your AWS **Account ID** and **Region**.

   <!-- Screenshot placeholder: create-aws-credential-profile.png, the Create Credential Profile form with Provider set to AWS, Account ID and Region filled in, and credentials verified. -->
   {{< image src="create-aws-credential-profile.png" alt="Create Credential Profile form for an AWS account and Region" width=800px >}}
   <br />

3. Select **Verify Credentials**. If your AWS CLI isn't signed in, select **Sign in to AWS CLI**.
4. After verification succeeds, select **Save & Continue**.
5. Enter a name for the Environment and select your GitHub account under **Connect GitHub to a cloud**.
6. Under **Deploy identity**, keep the suggested **IAM role** name. This is the deploy role: the IAM role that GitHub Actions uses to deploy your Application. Radius creates it for you.

   To use a role that your platform team manages instead, select **use an existing role…**. Radius lets this repository sign in as the role and adds the Environment's permissions and cluster access, but never deletes the role. Roles that Radius created for another repository aren't listed. Every repository that can sign in as a role can use all of its permissions, so share a role only between repositories that belong to the same product.

7. Under **Infrastructure**, select the **EKS Cluster**. Select an existing Kubernetes namespace or enter a namespace such as `my-app`.

   Radius fills in the cluster's **VPC** and selects its private **Subnets**. Databases and other AWS services that your Application uses are created in these subnets. Keep at least two Availability Zones selected, with one subnet per zone.

   <!-- Screenshot placeholder: connect-github-to-aws.png, the Create Environment form for an AWS credential profile, showing the IAM role and the Infrastructure section with an EKS cluster, VPC, and two private subnets in separate Availability Zones. -->
   {{< image src="connect-github-to-aws.png" alt="Create Environment form with an IAM role, an EKS cluster, and private subnets in two Availability Zones" width=800px >}}
   <br />

8. Select **Create Environment**. You can follow the status of the Environment configuration.

   <!-- Screenshot placeholder: aws-environment-creation-progress.png, Environment creation progress for AWS showing the deploy identity checks, configuration, and credential verification. -->
   {{< image src="aws-environment-creation-progress.png" alt="AWS Environment creation progress showing deploy identity authorization, configuration, and credential verification" width=800px >}}
   <br />

   Deployment workflows sign in to AWS as the deploy role with short-lived credentials, so no secrets are stored in the repository.

{{% alert title="What Radius creates in AWS" color="info" %}}

- A GitHub OIDC identity provider, if the account doesn't have one. It lets GitHub Actions sign in to AWS.
- The deploy role. A repository gets one deploy role per AWS account, and later Environments reuse it. The role gets permissions based on PowerUserAccess, limited to the Environment's Region, and cluster-admin access to the EKS cluster. It can't change who has access to the cluster.
- A permissions boundary for the Environment. Radius creates an IAM role for each `Radius.Compute/containers` resource, and the boundary limits those roles to what the deploy role can do in the Region, with no IAM changes.

{{% /alert %}}

{{% /codetab %}}

{{< /tabs >}}

## Step 4: Plan the deployment

When the Environment configuration is complete, Radius Canvas displays **Plan deployment**, which opens the **Planned** view.

1. Confirm that the correct Application, branch, and Environment are selected.
2. Review the planned Application and supporting infrastructure.
3. Select a resource to review its Radius resource type, connections, and links to **View source code** or **View app definition**.

{{< tabs Azure AWS >}}

{{% codetab %}}

{{< image src="planned-application-graph.png" alt="Radius Canvas Planned view showing Application workloads and supporting infrastructure" width=800px >}}
<br />

{{% /codetab %}}

{{% codetab %}}

Each resource shows the AWS service it creates, such as **Amazon RDS for MySQL**. Some AWS services need changes to your Application, such as TLS settings or a different client. Check the [`aws-eks` Recipe Pack README](https://github.com/radius-project/resource-types-contrib/blob/main/recipe-packs/aws-eks/README.md) before you deploy.

<!-- Screenshot placeholder: aws-planned-application-graph.png, the Planned view for an AWS Environment with an application node labeled Amazon EKS and a MySQL node labeled Amazon RDS for MySQL. -->
{{< image src="aws-planned-application-graph.png" alt="Planned view for an AWS Environment showing Amazon EKS and Amazon RDS for MySQL" width=800px >}}
<br />

AWS databases, caches, brokers, and search domains join the EKS cluster security group. If your nodes or pods use other security groups, add an inbound rule to the cluster security group for each service's port. Without it, the deploy succeeds but your Application can't connect.

{{% /codetab %}}

{{< /tabs >}}

Reviewing the plan does not deploy or change cloud resources.

## Step 5: Deploy your Application

In the **Planned** view, select **Deploy Application**.

{{< image src="deploy-application.png" alt="Deployments view for selecting an Application, Environment, and branch to deploy" width=800px >}}
<br />

Radius Canvas opens the **Deployments** view and dispatches a GitHub Actions workflow that provisions the required infrastructure and deploys the Application to the selected Environment. Monitor progress in the view, or open the workflow run for details.

The workflow is committed to your repository, so you can review it before it runs and maintain it alongside your application code.

When the deployment completes, return to the **Application graph** and open the **Deployed** view to see the Application and its resources running in the Environment.

{{< tabs Azure AWS >}}

{{% codetab %}}

{{< image src="deployed-application-graph.png" alt="Deployed view of the Application graph" width=800px >}}
<br />

{{% /codetab %}}

{{% codetab %}}

Select a deployed resource, and then select **View in AWS console** to open that service in the AWS console.

<!-- Screenshot placeholder: aws-deployed-application-graph.png, the Deployed view for an AWS Environment with the details panel open and the View in AWS console link. -->
{{< image src="aws-deployed-application-graph.png" alt="Deployed view for an AWS Environment with a View in AWS console link" width=800px >}}
<br />

{{% /codetab %}}

{{< /tabs >}}

## Step 6: Access your Application

In the Copilot chat, enter:

```text
Access my deployed application
```

Copilot sets up port forwarding and provides a URL. Open the URL to access the deployed Application.

## Step 7: Compare Application changes

Make changes to your Application on a branch, and then open the **Diff** view to compare the updated Application against `main`.

1. Select your Application.
2. Select `main` as the **Base** branch.
3. Select the branch containing your changes as the **Head** branch.
4. Review which components, connections, and dependencies your changes add, remove, or modify.

You can generate a Markdown summary of the **Diff** view and post it as part of a pull request comment, so reviewers can see the architectural impact alongside the code.

{{< image src="application-graph-diff.png" alt="Radius Canvas Diff view comparing Application resources and connections between two branches" width=800px >}}
<br />

## Step 8: Clean up

1. In the **Deployments** view, select **Delete Deployment**, and then confirm the deletion.
2. Monitor the deletion workflow until it completes. Radius deletes the Application and the infrastructure resources owned by it.
3. If you no longer need the Radius Environment, open the **Environments** view and delete it.

{{< tabs Azure AWS >}}

{{% codetab %}}

{{% alert title="Warning" color="warning" %}}
Deleting a deployment can permanently remove infrastructure and data owned by the Application. It does not delete the AKS cluster or Azure resource group.
{{% /alert %}}

{{% /codetab %}}

{{% codetab %}}

{{% alert title="Warning" color="warning" %}}
Deleting a deployment can permanently remove infrastructure and data owned by the Application. It does not delete the EKS cluster, its VPC, or its subnets.
{{% /alert %}}

When you delete a deployment, these stay:

- Final snapshots of RDS and DocumentDB databases. AWS bills them until you delete them.
- S3 buckets that still have objects. The delete fails after about 40 minutes. Empty the bucket with `aws s3 rm s3://<bucket> --recursive`, and then delete again.
- The MongoDB password Secret you created.

When you delete the Environment, Radius removes its permissions and cluster access from the deploy role. The progress panel lists what was removed and what was kept. These stay:

- The deploy role and the GitHub OIDC identity provider, because other Environments or repositories might use them. If nothing needs the deploy role, delete it in the [AWS IAM console](https://console.aws.amazon.com/iam/home#/roles).
- Cluster access for a role you selected, or that another Environment on the cluster uses.

{{% /codetab %}}

{{< /tabs >}}

## Troubleshooting

- **Radius Canvas does not open.** Ask Copilot to `Fix my Radius Canvas`. This invokes the Radius repair skill, which copies the required Radius Canvas files into place.
- **Modeling cannot find a Dockerfile.** Radius Canvas currently supports only applications with a Dockerfile. Ask Copilot to `Create a Dockerfile for my application`, and then model the Application again.
- **`gh` is not recognized or `command not found: gh`.** Install the [GitHub CLI](https://cli.github.com/) and restart your terminal, then run `gh auth login`.
- **The active GitHub account is missing the `read:packages` or `write:packages` scope.** Run the authentication command shown by Radius Canvas, and then retry. If `GH_TOKEN` controls authentication, use a token that includes both scopes.
- **`Timed out waiting for credential verification to complete`.** If the repository's default branch is protected, Environment setup might have created a pull request for the Radius workflow files. Open and merge that pull request, then retry verification.
- **`Branch not pushed yet` or `Extension "radius" is not recognized`.** Commit and push the complete generated `.radius` directory, including `bicepconfig.json`, to the branch you are deploying, and then deploy again.
- **An image build fails with `exec format error`.** Ask Copilot to review the Dockerfile's target-platform handling and update the application definition with supported build platforms, and then deploy again.

{{< tabs Azure AWS >}}

{{% codetab %}}

- **A removed resource remains after redeployment.** Radius re-deployments are incremental and do not automatically delete resources removed from the application definition. If the resource is no longer needed, delete it in the Azure portal.

{{% /codetab %}}

{{% codetab %}}

- If a removed resource remains after redeployment, delete it in the AWS console. Deploying again doesn't delete resources removed from the application definition.
- If you see `No active AWS CLI session`, select **Sign in to AWS CLI**, or run `aws configure` if you use static credentials.
- If your AWS CLI is signed in to a different account, sign in to the account in the credential profile, or fix the account ID in the credential profile.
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
- If setup says the deploy role is full, delete an Environment you no longer use, or choose another role.
- If the first database, cache, or Search deploy in an account fails with a service-linked role error, deploy again.
- If your Application can't connect to an AWS service, check that your pods can reach its port through the EKS cluster security group. See [Step 4](#step-4-plan-the-deployment).
- If a container gets no AWS credentials or gets `AccessDenied`, check that the cluster has the EKS Pod Identity Agent, the pod runs on a Linux EC2 node, its AWS SDK [supports EKS Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-id-minimum-sdk.html), and the container connects to the resource.

{{% /codetab %}}

{{< /tabs >}}

## Report bugs and feedback

Before opening an issue, check the [existing Radius AI extensions backlog](https://github.com/orgs/radius-project/projects/23/views/14?layout=table) for a matching report.

Submit bugs and feedback with the [feedback or bug report form](https://github.com/radius-project/ai-extensions/issues/new?template=feedback-or-bug-report.yml). You can also open the form from the feedback button in the bottom-right corner of Radius Canvas.

{{< image src="feedback.png" alt="Feedback button in Radius Canvas" width=250px >}}
