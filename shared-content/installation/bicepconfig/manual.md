Create a `bicepconfig.json` in your application's directory. For Radius 0.63, use the public GHCR extensions and enable OCI. Include `aws` only if you use AWS resource types:

```json
{
  "experimentalFeaturesEnabled": {
    "ociEnabled": true
  },
  "extensions": {
    "radius": "br:ghcr.io/radius-project/bicep-types-radius:0.63",
    "aws": "br:ghcr.io/radius-project/bicep-types-aws:0.63"
  }
}
```

If the file already exists, update the relevant settings and keep your custom extensions. Enable OCI in any application or sample configuration that references GHCR.

Use `edge` only for development builds. Applications still on Radius 0.62 should keep their [0.62 ACR configuration]({{< ref "/installation/dev-workstation#released-radius-062" >}}).
