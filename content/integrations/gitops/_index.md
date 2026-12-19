---
type: docs
title: "Deploy Applications with GitOps"
linkTitle: "Use Radius with GitOps"
description: "Learn how Radius works with GitOps tools such as Argo CD and Flux"
weight: 100
no_list: true
aliases:
  - /guides/gitops/
  - /guides/gitops/overview/
---

With GitOps, a Git repository is the version-controlled source of truth for your Applications and infrastructure. A GitOps tool watches the repository and deploys each new revision, so changes are made by committing to Git instead of running commands against the cluster.

## How GitOps works with Radius

1. You store Bicep Application definitions, and any parameter files, in a Git repository.
1. When the repository changes, the GitOps tool and Radius compile the Bicep files into Radius `DeploymentTemplate` resources in the cluster.
1. The Radius controller deploys each `DeploymentTemplate` into a Radius Resource Group, then records the deployment status on the `DeploymentTemplate` so you can see whether the deployment succeeded.
1. When a deployment is removed from Git and its `DeploymentTemplate` is deleted from the cluster, Radius deletes the resources managed by that deployment.

## GitOps capabilities in Radius

1. **Declarative configuration:** Store Bicep Application definitions, parameters, and Radius deployment configuration in Git so the desired state is version controlled and reviewable.
1. **Continuous deployment:** The GitOps tool detects new repository revisions, and Radius deploys the Bicep files they contain.
1. **Reconciliation:** Each Bicep deployment is represented by a `DeploymentTemplate` that is created or updated with each revision. Deleting a `DeploymentTemplate` deletes the resources managed by that deployment.
1. **Security and compliance:** Git history provides an auditable record of changes. Repository access, branch protection, and review policies remain managed through the Git provider and the GitOps tool.
1. **Secret-backed parameters:** Parameter files can reference values in Kubernetes Secrets, so passwords and other sensitive values stay out of Git. See [Secret-backed parameters]({{< ref "/integrations/gitops/secret-parameters" >}}).

## Supported GitOps tools

Radius integrates with the following GitOps tools:

- [Argo CD]({{< ref "/integrations/gitops/argocd" >}}): Install the Radius config management plugin so Argo CD Applications can deploy Bicep definitions.
- [Flux]({{< ref "/integrations/gitops/flux" >}}): Configure a repository with `radius-gitops-config.yaml` so Radius deploys the Bicep files that Flux syncs.

{{% alert title="GitOps in DryRun and Enforce modes" color="info" %}}
When [internal component authorization]({{< ref "/management/internal-authorization#gitops-deployments" >}}) runs in `Enforce` mode, GitOps reconciliation is deny-by-default: you must authorize deployment namespaces in `global.rbac.namespaceMappings` and Flux repositories in `global.rbac.gitopsSources`, and [Secret-backed parameters]({{< ref "/integrations/gitops/secret-parameters" >}}) (`spec.parameterReferences`) are refused. In `DryRun` mode, unauthorized GitOps templates log would-deny previews.
{{% /alert %}}
