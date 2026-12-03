---
type: docs
title: "rad install kubernetes CLI reference"
linkTitle: "rad install kubernetes"
slug: rad_install_kubernetes
url: /reference/cli/rad_install_kubernetes/
description: "Details on the rad install kubernetes Radius CLI command"
---
## rad install kubernetes

Installs Radius onto a kubernetes cluster

### Synopsis

Install Radius in a Kubernetes cluster using the Radius Helm chart.
By default 'rad install kubernetes' will install Radius with the version matching the rad CLI version.

Radius will be installed in the 'radius-system' namespace. For more information visit https://docs.radapp.io/concepts#technical-architecture

This command installs the Radius control plane only. It does not create a resource group,
an environment, or any recipes. Use 'rad init' to install Radius and set up a default
resource group, environment, and recipe pack for deploying applications.

Overrides can be set by specifying Helm chart values with the '--set' flag. For more information visit https://docs.radapp.io/guides/operations/kubernetes/install/.

Warning: Radius RBAC is a work in progress. Full functionality is not guaranteed.
The 'global.rbac.enabled' and 'global.rbac.dryRun' Helm settings are experimental.
Do not rely on RBAC for production access control.

Contour chart values can be set with '--contour-set' and '--contour-set-file'. They take precedence over the values that Radius sets.
When the cluster already has Gateway API CRDs from another installer, such as the Traefik chart in k3s, Radius uses them
instead of letting Contour take them over. Before it installs anything, Radius checks that they serve the versions that Contour needs,
and that installing Contour neither takes over nor deletes CRDs. On a k3s or RKE2 cluster that is still installing the Traefik CRDs,
Radius first waits for them. Radius then installs Contour, followed by the Radius control plane.
When Radius is installed but Contour is not, or the latest Contour release revision failed or did not finish, rerun the command with '--reinstall' to install or repair Contour.

For authorization-enabled installations, use '--ca-secret' for an existing dedicated signing CA
or '--ca-cert' with '--ca-key' to import one. The key is stored only in a create-only Kubernetes
Secret outside Helm ownership, retained on failure and uninstall. Without these flags the chart
uses its self-signed CAs. Use '--cert-issuer Issuer/name' or 'ClusterIssuer/name' with '--ca-bundle'
for an existing external issuer and exactly one public dedicated CA certificate, without its
key or parent chain. A connected render checks issuer readiness, not approval policy. Operators must restrict
approval to the selected issuer, actual request namespace and sole permitted receiver URI or
aggregation DNS name, without another grant that bypasses these restrictions.
Reinstall preserves stored certificate settings; switching modes, issuers or trust requires
coordinated CA migration.
Turning authorization on with a dedicated CA or external issuer, including a fresh installation,
requires the paired certificate lifecycle. This command rejects it before dependency or Secret changes.
Certificate flags apply to both TLS providers: internal SPIFFE server identities and UCP's
aggregation DNS certificate with provider radius, or aggregation DNS only with provider external.
CA validation checks the selected profiles and supplied parent constraints; it does not prove
that an external backend will issue them. Public trust staging and convergence require the paired
certificate lifecycle implementation.


```
rad install kubernetes [flags]
```

### Examples

```
# Install Radius with default settings in current Kubernetes context
rad install kubernetes

# Install Radius with default settings in specified Kubernetes context
rad install kubernetes --kubecontext mycluster

# Install Radius without Contour ingress controller
rad install kubernetes --skip-contour-install

# Install Radius on a k3s cluster with Traefik, whose Gateway API CRDs lack TLSRoute, TCPRoute, and
# BackendTLSPolicy v1alpha3, by turning off the Contour features that use them
rad install kubernetes --contour-set "contour.extraArgs={--disable-feature=tlsroutes,--disable-feature=tcproutes,--disable-feature=backendtlspolicies}"

# Install Radius with overrides in the current Kubernetes context
rad install kubernetes --set key=value

# Confirm the same operator-owned CA on an existing authorization-enabled installation
rad install kubernetes --reinstall --ca-secret my-radius-ca

# Confirm the same previously imported CA without passing its key through Helm values
rad install kubernetes --reinstall --ca-cert /path/to/ca.crt --ca-key /path/to/ca.key

# Confirm the same external issuer on an existing authorization-enabled installation
rad install kubernetes --reinstall --cert-issuer Issuer/radius-ca --ca-bundle /path/to/public-ca.pem

# Install Radius with a custom container registry
# Images will be pulled as: myregistry.azurecr.io/controller, myregistry.azurecr.io/ucpd, etc.
rad install kubernetes --set global.imageRegistry=myregistry.azurecr.io

# Install Radius with a specific version tag for all components
rad install kubernetes --set global.imageTag=0.48

# Install Radius with custom registry and tag
# Images will be pulled as: myregistry.azurecr.io/controller:0.48, etc.
rad install kubernetes --set global.imageRegistry=myregistry.azurecr.io,global.imageTag=0.48

# Install Radius with private registry and image pull secrets
# Note: Secret must be created in radius-system namespace first
rad install kubernetes --set global.imageRegistry=myregistry.azurecr.io --set 'global.imagePullSecrets[0].name=regcred'

# Install Radius with multiple image pull secrets for different registries
rad install kubernetes --set 'global.imagePullSecrets[0].name=azure-cred' \
                       --set 'global.imagePullSecrets[1].name=aws-cred'

# Install Radius with the intermediate root CA certificate in the current Kubernetes context
rad install kubernetes --set-file global.rootCA.cert=/path/to/rootCA.crt

# Install Radius with zipkin server for distributed tracing
rad install kubernetes --set global.zipkin.url=http://localhost:9411/api/v2/spans

# Install Radius with central prometheus monitoring service
rad install kubernetes --set global.prometheus.path=/customdomain.com/metrics,global.prometheus.port=443,global.rootCA.cert=/path/to/rootCA.crt

# Install Radius using a helmchart from specified file path
rad install kubernetes --chart /root/radius/deploy/Chart

# Force re-install Radius with latest version
rad install kubernetes --reinstall

# Install Radius with custom Terraform log level
rad install kubernetes --set global.terraform.loglevel=DEBUG

# Install Radius, allowing more time for the control plane to become ready on a slow cluster
rad install kubernetes --timeout 15m

```

### Options

```
      --ca-bundle string                    Path to exactly one public dedicated signing CA PEM for --cert-issuer; never a private key or parent chain
      --ca-cert string                      Path to a dedicated signing CA PEM (requires --ca-key; private material is never stored in Helm)
      --ca-key string                       Path to the signing CA private key (requires --ca-cert; imports a retained, create-only Kubernetes Secret)
      --ca-rotation-phase string            CA rotation phase (blocked pending authenticated consumer observation; CA recovery is unsupported)
      --ca-secret string                    Existing operator-owned TLS signing Secret in radius-system; never adopted or overwritten
      --cert-issuer string                  Existing cert-manager.io Issuer/name or ClusterIssuer/name; requires dedicated public --ca-bundle on fresh install; connected checks establish issuer readiness only
      --chart string                        Specify a file path to a helm chart to install Radius from
      --contour-chart string                Specify a local file path to a helm chart to install Contour from
      --contour-set stringArray             Set Contour chart values on the command line (can specify multiple or separate values with commas: key1=val1,key2=val2)
      --contour-set-file stringArray        Set Contour chart values from files on the command line (can specify multiple or separate files with commas: key1=filename1,key2=filename2)
  -h, --help[=true|false]                   help for kubernetes
      --kubecontext string                  The Kubernetes context to use, will use the default if unset
      --mtls-provider string                Unsupported legacy provider selector; use --tls-provider on a token-authenticated installation
      --reinstall[=true|false]              Specify to force reinstallation of Radius
      --rotate-ca[=true|false]              Replace both Radius-owned CAs (aggregation only with external TLS); currently blocked pending authenticated consumer observation
      --set stringArray                     Set values on the command line (can specify multiple or separate values with commas: key1=val1,key2=val2)
      --set-file stringArray                Set values from files on the command line (can specify multiple or separate files with commas: key1=filename1,key2=filename2)
      --skip-contour-install[=true|false]   Install Contour ingress controller (enabled by default)
      --timeout duration                    Specify how long to wait for the Radius control plane to become ready (for example 15m, 1h) (default 10m0s)
      --tls-provider string                 Internal encryption provider: radius (default) or external (operator protects every connection, including storage and queues)
```

### Options inherited from parent commands

```
      --config string   config file (default "$HOME/.rad/config.yaml")
  -o, --output string   output format (supported formats are json, table) (default "table")
```

### SEE ALSO

* [rad install]({{< ref rad_install.md >}})	 - Installs Radius for a given platform

