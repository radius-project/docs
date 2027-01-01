---
type: docs
title: "rad application delete CLI reference"
linkTitle: "rad application delete"
slug: rad_application_delete
url: /reference/cli/rad_application_delete/
description: "Details on the rad application delete Radius CLI command"
---
## rad application delete

Delete Radius Application

### Synopsis

Delete the specified Radius Application and its associated resources.

```
rad application delete [flags]
```

### Examples

```

# Delete specified application and bypass confirmation prompt
rad app delete --yes --application my-app

# Delete specified application
rad app delete my-app

# Delete specified application in a specified resource group
rad app delete my-app --group my-group

# Force delete an application with resources stuck in a non-terminal state
rad app delete my-app --force

```

### Options

```
  -a, --application string   The application name
      --force[=true|false]   Force the operation even if the resource is in a non-terminal provisioning state or Radius can't confirm which resources a failed recipe deployment created
  -g, --group string         The resource group name
  -h, --help[=true|false]    help for delete
  -w, --workspace string     The workspace name
  -y, --yes[=true|false]     The confirmation flag
```

### Options inherited from parent commands

```
      --config string   config file (default "$HOME/.rad/config.yaml")
  -o, --output string   output format (supported formats are json, table) (default "table")
```

### SEE ALSO

* [rad application]({{< ref rad_application.md >}})	 - Manage Radius Applications

