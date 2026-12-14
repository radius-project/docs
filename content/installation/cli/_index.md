---
type: docs
title: "How to install the Radius CLI"
linkTitle: "Radius CLI"
description: "Learn how to install the Radius CLI and customize the installation directory"
weight: 100
aliases:
  - /guides/installation/cli/
  - /guides/installation/rad-cli/
  - /guides/installation/rad-cli/overview/
  - /guides/installation/rad-cli/howto-rad-cli/
---

The Radius command-line interface (`rad`) is the primary way to interact with Radius from your local machine. It is used to install the Radius control plane, create and manage Environments and Resource Groups, and deploy and manage Applications.

Radius uses the [Bicep](https://github.com/Azure/bicep) CLI to compile Application and resource definitions into deployable JSON.

Visit the [reference documentation]({{< ref "/reference/cli" >}}) to learn more about the Radius CLI and its commands.

## Bicep compatibility for GHCR

[Radius 0.63](https://github.com/radius-project/radius/releases/tag/v0.63.0) restores the public Radius and AWS Bicep extensions from GitHub Container Registry (GHCR). No Azure or GitHub login is required. Use the `0.63` tags for this release and `edge` only for development builds.

After installing the 0.63 CLI, download the Bicep compiler it uses and check the `BICEP` column for `0.46.1`:

```bash
rad bicep download
rad version
```

Installing a standalone Bicep CLI does not change the compiler used by `rad`. When upgrading an application, [update its `bicepconfig.json` for 0.63]({{< ref "/installation/dev-workstation#released-radius-063" >}}): `rad init` does not overwrite existing files.

Applications that remain on 0.62 should keep their [Azure Container Registry (ACR) references]({{< ref "/installation/dev-workstation#released-radius-062" >}}).

## Install the Radius CLI

The Radius CLI is distributed as a single binary that can be installed on Linux, macOS, and Windows.

{{< read file="/shared-content/installation/rad-cli/install-rad-cli.md" >}}

### Optionally specify the installation directory

{{< tabs "Linux and macOS" "Windows" >}}

{{% codetab %}}
By default it installs the Radius CLI to a user-writable location:

- When run as a normal user: `$HOME/.local/bin/rad`
- When run as `root`: `/usr/local/bin/rad`

To install to a different path, set the `INSTALL_DIR` environment variable before running the script:

```bash
# Install to your home directory
export INSTALL_DIR=~/.local/bin
```

If the install directory is not on your `PATH`, the script prints the command to add it.
{{% /codetab %}}

{{% codetab %}}
By default, the installation script installs the Radius CLI to `%LOCALAPPDATA%\radius\rad.exe`.

To install to a different path, set the `INSTALL_DIR` environment variable before running the script:

```powershell
# Install to a custom directory
$env:INSTALL_DIR = "$HOME\bin"
```

If you installed the CLI with WinGet, the install location is managed by WinGet and added to your `PATH` automatically; the `INSTALL_DIR` variable does not apply.
{{% /codetab %}}

{{< /tabs >}}

Verify the installation by running `rad version`.

## Next steps

Once the Radius CLI has been installed, install the Radius control plane.

{{< button text="Next step: How to install the Radius control plane" page="installation/control-plane" >}}
