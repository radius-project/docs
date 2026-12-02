#!/bin/bash

# Copyright 2026 The Radius Authors.
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <release-version>" >&2
  exit 1
fi
VERSION_NUMBER="$1"

# SemVer numeric identifiers cannot have leading zeroes.
NUMBER='(0|[1-9][0-9]*)'
PRERELEASE='(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)'
SEMVER="^${NUMBER}\.${NUMBER}\.${NUMBER}(-${PRERELEASE}(\.${PRERELEASE})*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$"
if [[ ! "${VERSION_NUMBER}" =~ ${SEMVER} ]]; then
  echo "Error: Invalid release version: ${VERSION_NUMBER}" >&2
  exit 1
fi
TAG="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
if [[ -n "${BASH_REMATCH[4]}" ]]; then
  TAG="${VERSION_NUMBER}"
fi
if [[ ! "${TAG}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]]; then
  echo "Error: Release version cannot be represented as an OCI tag: ${VERSION_NUMBER}" >&2
  exit 1
fi

UPDATED="$(mktemp)"
trap 'rm -f "${UPDATED}"' EXIT

# Keep the JSONC formatting/comments while verifying that only the intended
# extension values changed. Invalid input must not overwrite the original file.
jq --raw-input --slurp --join-output --arg tag "${TAG}" '
  def config: gsub("(?m)^[\t ]*//[^\n]*"; "") | fromjson;
  {text: ., config: config}
  | if (.config | type) != "object" then error("Bicep configuration must be an object")
    elif (.config.extensions | type) != "object" then error("Bicep extensions must be an object")
    else . end
  | reduce ["radius", "aws"][] as $name (.;
      .config.extensions[$name] as $reference
      | "br:ghcr.io/radius-project/bicep-types-\($name)" as $repository
      | "(?::[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}|@sha256:[a-f0-9]{64})$" as $suffix
      | if ($reference | type) != "string" then
          error("Expected a canonical production reference for the \($name) extension")
        elif ($reference | test("^br:biceptypes\\.azurecr\\.io/\($name)" + $suffix)) then .
        elif ($reference | test("^br:ghcr\\.io/radius-project/bicep-types-\($name)" + $suffix) | not) then
          error("Expected a canonical production reference for the \($name) extension")
        elif (.config.experimentalFeaturesEnabled | type) != "object" then
          error("Production GHCR extensions require ociEnabled: true")
        elif .config.experimentalFeaturesEnabled.ociEnabled != true then
          error("Production GHCR extensions require ociEnabled: true")
        elif $reference == ($repository + ":edge") then
          .config.extensions[$name] = ($repository + ":" + $tag)
          | .text |= (split("\n") | map(
              if test("^[\t ]*//") then .
              else gsub("\"br:ghcr\\.io/radius-project/bicep-types-\($name):edge\"";
                "\"\($repository):\($tag)\"")
              end
            ) | join("\n"))
        else . end
    )
  | if (.text | config) != .config then
      error("Could not update only the intended production extension references")
    else .text end
' bicepconfig.json > "${UPDATED}"

cat "${UPDATED}" > bicepconfig.json
