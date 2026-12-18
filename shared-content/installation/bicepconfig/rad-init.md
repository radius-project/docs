1. [Install the Radius 0.63 CLI and its Bicep compiler]({{< ref "/installation/cli" >}}).

1. Create a new directory for your app and navigate into it:

    ```bash
    mkdir first-app
    cd first-app
    ```

1. Initialize Radius. Select `Yes` when asked to set up the application in the current directory.

    ```bash
    rad init
    ```

Radius 0.63 creates a `bicepconfig.json` with the public Radius extension from GHCR and OCI enabled. `rad init` does not overwrite existing files. When upgrading an existing application, [update its extension references and OCI setting]({{< ref "/installation/dev-workstation#released-radius-063" >}}) and keep your custom extensions.
