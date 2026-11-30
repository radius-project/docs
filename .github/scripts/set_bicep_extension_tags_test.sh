#!/bin/bash

# Copyright 2026 The Radius Authors.
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
TEST_ROOT="$(mktemp -d)"
readonly TEST_ROOT
trap 'rm -rf "${TEST_ROOT}"' EXIT

cat > "${TEST_ROOT}/original.json" <<'EOF'
// Keep comments such as "br:ghcr.io/radius-project/bicep-types-radius:edge".
{
  "experimentalFeaturesEnabled": {"ociEnabled": true, "extensibility": true},
  "extensions": {
    "radius": "br:ghcr.io/radius-project/bicep-types-radius:edge",
    "aws": "br:ghcr.io/radius-project/bicep-types-aws:edge",
    "mycompany": "br:mycompany.azurecr.io/radius-resources:latest",
    "local": "./mycompany-radius-resources.tgz"
  }
}
EOF

run_case() {
  local name="$1" version="$2" expected_tag="$3"
  local root="${TEST_ROOT}/${name}"
  mkdir -p "${root}"
  cp "${TEST_ROOT}/original.json" "${root}/bicepconfig.json"
  case "${name}" in
    pinned-*)
      jq --raw-input --slurp --arg suffix "${expected_tag}" '
        gsub("(?m)^[\t ]*//[^\n]*"; "") | fromjson
        | .extensions.radius = ("br:ghcr.io/radius-project/bicep-types-radius" + $suffix)
        | .extensions.aws = ("br:ghcr.io/radius-project/bicep-types-aws" + $suffix)
      ' "${TEST_ROOT}/original.json" > "${root}/bicepconfig.json"
      ;;
    acr)
      printf '%s' '{"extensions":{"radius":"br:biceptypes.azurecr.io/radius:0.62","aws":"br:biceptypes.azurecr.io/aws:0.62"}}' > "${root}/bicepconfig.json"
      ;;
    mixed)
      sed 's|"br:ghcr.io/radius-project/bicep-types-radius:edge"|"br:biceptypes.azurecr.io/radius:0.62"|' "${TEST_ROOT}/original.json" > "${root}/bicepconfig.json"
      ;;
    missing-oci)
      sed 's/"ociEnabled": true/"ociEnabled": false/' "${TEST_ROOT}/original.json" > "${root}/bicepconfig.json"
      ;;
    malformed) printf '{' > "${root}/bicepconfig.json" ;;
    noncanonical)
      sed 's|br:ghcr.io/radius-project/bicep-types-aws:edge|br:mycompany.azurecr.io/aws:edge|' "${TEST_ROOT}/original.json" > "${root}/bicepconfig.json"
      ;;
    escaped)
      sed 's|br:ghcr|br:\\u0067hcr|g' "${TEST_ROOT}/original.json" > "${root}/bicepconfig.json"
      ;;
  esac
  cp "${root}/bicepconfig.json" "${root}/before.json"
  if [[ "${expected_tag}" == failure ]]; then
    if (cd "${root}" && bash "${SCRIPT_DIR}/set_bicep_extension_tags.sh" "${version}") > "${root}/output" 2>&1; then
      echo "Error: ${name} unexpectedly succeeded" >&2
      return 1
    fi
    test -s "${root}/output"
    cmp "${root}/before.json" "${root}/bicepconfig.json"
  else
    (cd "${root}" && bash "${SCRIPT_DIR}/set_bicep_extension_tags.sh" "${version}")
    if [[ "${name}" == acr || "${name}" == pinned-* ]]; then
      cmp "${root}/before.json" "${root}/bicepconfig.json"
    else
      sed -E "/^[[:space:]]*\/\//!s#(bicep-types-(radius|aws)):edge\"#\1:${expected_tag}\"#g" \
        "${root}/before.json" > "${root}/expected.json"
      cmp "${root}/expected.json" "${root}/bicepconfig.json"
    fi
  fi
  printf 'PASS: %s\n' "${name}"
}

run_case stable 0.62.0 0.62
run_case patch 0.62.2 0.62
run_case build-metadata 0.62.2+build.1 0.62
run_case dotted-rc 0.62.0-rc.1 0.62.0-rc.1
run_case compact-rc 0.62.0-rc1 0.62.0-rc1
run_case mixed 0.62.2-rc.1 0.62.2-rc.1
run_case acr 0.62.2-rc.1 preserved
run_case pinned-latest 0.62.2 :latest
run_case pinned-channel 0.62.2 :0.60
run_case pinned-full-version 0.62.2 :0.60.2
run_case pinned-digest 0.62.2 @sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
run_case missing-oci 0.62.2 failure
run_case malformed 0.62.2 failure
run_case noncanonical 0.62.2 failure
run_case escaped 0.62.2 failure
run_case missing-version "" failure
run_case development-version edge failure
run_case channel-version 0.62 failure
run_case prefixed-version v0.62.0 failure
run_case leading-zero 0.062.0 failure
run_case leading-zero-rc 0.62.0-rc.01 failure
run_case newline-version $'0.62.0\n' failure
run_case rc-build-metadata 0.62.0-rc.1+build.1 failure

echo "Bicep extension tag tests passed (23 cases)."
