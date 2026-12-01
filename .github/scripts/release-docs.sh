#!/bin/bash

# ------------------------------------------------------------
# Copyright 2023 The Radius Authors.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# ------------------------------------------------------------

set -euo pipefail

# --dry-run applies and checks the release configuration in this checkout, then
# stops before any GitHub API call. Release candidate validation uses it.
DRY_RUN=false
if [[ "${1:-}" == --dry-run ]]; then
  DRY_RUN=true
  shift
fi

# A misplaced flag must not turn a preview into a publication.
if [[ $# -gt 1 ]]; then
  echo "Error: Unexpected arguments. Usage: release-docs.sh [--dry-run] <version>"
  exit 1
fi

VERSION_NUMBER="${1:-}" # (e.g. 0.1.0)

if [[ -z "${VERSION_NUMBER}" ]]; then
  echo "Error: VERSION_NUMBER is not set."
  exit 1
fi

# Match validate_semver.py so a dry run accepts only versions a release accepts.
NUMBER='(0|[1-9][0-9]*)'
IDENTIFIER='(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)'
SEMVER="^${NUMBER}\.${NUMBER}\.${NUMBER}(-${IDENTIFIER}(\.${IDENTIFIER})*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$"
if [[ ! "${VERSION_NUMBER}" =~ ${SEMVER} ]]; then
  printf 'Error: %q is not a valid semantic version.\n' "${VERSION_NUMBER}"
  exit 1
fi

if [[ "${DRY_RUN}" == false ]] && [[ -z "${GITHUB_REPOSITORY:-}" || -z "${GH_TOKEN:-}" ||
  -z "${BOT_NAME:-}" || -z "${BOT_EMAIL:-}" ]]; then
  echo "Error: GITHUB_REPOSITORY, GH_TOKEN, BOT_NAME, and BOT_EMAIL must be set."
  exit 1
fi

# VERSION is the version number prefixed by 'v' (e.g. v0.1.0)
VERSION="v${VERSION_NUMBER}"

# CHANNEL is the major and minor version of the VERSION_NUMBER (e.g. 0.1)
CHANNEL="$(echo "${VERSION_NUMBER}" | cut -d '.' -f 1,2)"

# CHANNEL_VERSION is the version with the 'v' prefix (e.g. v0.1)
CHANNEL_VERSION="v${CHANNEL}"

echo "Version number: ${VERSION_NUMBER}"
echo "Version: ${VERSION}"
echo "Channel: ${CHANNEL}"
echo "Channel version: ${CHANNEL_VERSION}"

if [[ "${DRY_RUN}" == true ]]; then
  echo "Checking the release configuration without publishing (dry run)..."
else
  echo "Creating release branch for ${GITHUB_REPOSITORY}..."
fi

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Error: Release publication requires a clean docs checkout."
  exit 1
fi
BASE_SHA="$(git rev-parse HEAD)"

# Replacements below are whitespace-, quote-, and comment-tolerant so they keep
# working even after `config.toml` is reformatted.
#  - `[[:space:]]*` around `=` tolerates any spacing (none, single, multiple).
#  - `["\x27]` matches both double and single quotes.
#  - Optional trailing `(#.*)?` allows an inline TOML comment on the line.
#  - Each replacement re-emits the canonical taplo format: `key = "value"`.

# Use the stable channel for standalone builds too. Pages supplies its own base URL.
sed -E -i 's|^[[:space:]]*baseURL[[:space:]]*=[[:space:]]*["\x27](https://[^"\x27]+)/edge/["\x27][[:space:]]*(#.*)?$|baseURL = "\1/latest/"|' config.toml
sed -E -i "s|^[[:space:]]*version_menu[[:space:]]*=[[:space:]]*[\"\x27]edge[\"\x27][[:space:]]*(#.*)?$|version_menu = \"latest (${CHANNEL})\"|;
  s|^[[:space:]]*name[[:space:]]*=[[:space:]]*[\"\x27]latest[\"\x27][[:space:]]*(#.*)?$|name = \"latest (${CHANNEL})\"|" config.toml

# In config.toml, change version to CHANNEL_VERSION instead of edge
sed -E -i "s|^[[:space:]]*version[[:space:]]*=[[:space:]]*[\"\x27]edge[\"\x27][[:space:]]*(#.*)?$|version = \"${CHANNEL_VERSION}\"|" config.toml

# In config.toml, change github_branch to CHANNEL_VERSION instead of edge
sed -E -i "s|^[[:space:]]*github_branch[[:space:]]*=[[:space:]]*[\"\x27]edge[\"\x27][[:space:]]*(#.*)?$|github_branch = \"${CHANNEL_VERSION}\"|" config.toml

# In config.toml, change chart_version (Helm chart) to VERSION_NUMBER
sed -E -i "s|^[[:space:]]*chart_version[[:space:]]*=[[:space:]]*[\"\x27][^\"\x27]+[\"\x27][[:space:]]*(#.*)?$|chart_version = \"${VERSION_NUMBER}\"|" config.toml

# Verify all expected replacements happened; fail fast if config.toml drifted.
for pair in \
  "version_menu|version_menu = \"latest (${CHANNEL})\"" \
  "release menu entry|name = \"latest (${CHANNEL})\"" \
  "version-edge|version = \"${CHANNEL_VERSION}\"" \
  "github_branch|github_branch = \"${CHANNEL_VERSION}\"" \
  "chart_version|chart_version = \"${VERSION_NUMBER}\""; do
  label="${pair%%|*}"
  expected="${pair#*|}"
  if ! grep -Fxq "${expected}" config.toml; then
    echo "Error: expected line for '${label}' not found in config.toml: ${expected}"
    exit 1
  fi
done
if ! grep -Eq '^baseURL = "https://[^"]+/latest/"$' config.toml; then
  echo "Error: expected a /latest/ baseURL in config.toml."
  exit 1
fi

# In config.toml, change the Algolia search indexName to radapp-dev instead of radapp-dev-edge
sed -E -i 's|^[[:space:]]*indexName[[:space:]]*=[[:space:]]*["\x27]radapp-dev-edge["\x27][[:space:]]*(#.*)?$|indexName = "radapp-dev"|' config.toml

if ! grep -Fxq 'indexName = "radapp-dev"' config.toml; then
  echo "Error: expected line for 'indexName' not found in config.toml: indexName = \"radapp-dev\""
  exit 1
fi

bash .github/scripts/set_bicep_extension_tags.sh "${VERSION_NUMBER}"

# Only release configuration belongs in this commit.
git add -- config.toml bicepconfig.json
if git diff --cached --quiet; then
  echo "Error: No changes to commit for ${CHANNEL_VERSION}."
  exit 1
fi

if [[ "${DRY_RUN}" == true ]]; then
  git --no-pager diff --cached
  echo "Dry run: the release configuration for ${VERSION} applies cleanly. No GitHub API calls were made."
  exit 0
fi

# Look up vX.Y before creating anything. A rerun after a lost response must
# reuse the release it already published: a new sibling commit could never
# fast-forward. A failed lookup is not evidence that the branch is absent.
# shellcheck disable=SC2016 # $owner, $name, and $ref are GraphQL variables.
PUBLISHED="$(gh api graphql -f owner="${GITHUB_REPOSITORY%%/*}" -f name="${GITHUB_REPOSITORY#*/}" \
  -f ref="refs/heads/${CHANNEL_VERSION}" -f query='
    query($owner: String!, $name: String!, $ref: String!) {
      repository(owner: $owner, name: $name) {
        ref(qualifiedName: $ref) {
          target {
            ... on Commit { oid tree { oid } parents(first: 2) { nodes { oid } } signature { isValid } }
          }
        }
      }
    }')"
if ! jq --exit-status '.data.repository | type == "object"' <<< "${PUBLISHED}" > /dev/null; then
  echo "Error: Could not look up ${CHANNEL_VERSION} in ${GITHUB_REPOSITORY}."
  exit 1
fi
EXISTS="$(jq --raw-output '.data.repository.ref != null' <<< "${PUBLISHED}")"
if jq --exit-status --arg parent "${BASE_SHA}" --arg tree "$(git write-tree)" '
  .data.repository.ref.target as $tip
  | $tip != null and [$tip.parents.nodes[]?.oid] == [$parent] and
    $tip.tree.oid == $tree and $tip.signature.isValid == true
' <<< "${PUBLISHED}" > /dev/null; then
  echo "Docs for ${VERSION} are already published to ${CHANNEL_VERSION} as verified commit $(jq --raw-output '.data.repository.ref.target.oid' <<< "${PUBLISHED}")."
  exit 0
fi

BLOB_SHA="$(base64 --wrap=0 config.toml |
  jq --raw-input --slurp '{content: ., encoding: "base64"}' |
  gh api --method POST "repos/${GITHUB_REPOSITORY}/git/blobs" --input - --jq '.sha')"
BICEP_BLOB_SHA="$(base64 --wrap=0 bicepconfig.json |
  jq --raw-input --slurp '{content: ., encoding: "base64"}' |
  gh api --method POST "repos/${GITHUB_REPOSITORY}/git/blobs" --input - --jq '.sha')"
TREE_SHA="$(jq --null-input \
  --arg base_tree "$(git rev-parse "${BASE_SHA}^{tree}")" \
  --arg mode "$(git ls-files --stage -- config.toml | awk '{print $1}')" \
  --arg sha "${BLOB_SHA}" \
  --arg bicep_mode "$(git ls-files --stage -- bicepconfig.json | awk '{print $1}')" \
  --arg bicep_sha "${BICEP_BLOB_SHA}" \
  '{base_tree: $base_tree, tree: [
    {path: "config.toml", mode: $mode, type: "blob", sha: $sha},
    {path: "bicepconfig.json", mode: $bicep_mode, type: "blob", sha: $bicep_sha}
  ]}' |
  gh api --method POST "repos/${GITHUB_REPOSITORY}/git/trees" --input - --jq '.sha')"
if [[ "${TREE_SHA}" != "$(git write-tree)" ]]; then
  echo "Error: GitHub tree ${TREE_SHA} does not match the local release configuration."
  exit 1
fi

# As in samples, omit author/committer/signature so GitHub signs for the App.
COMMIT="$(jq --null-input \
  --arg message "$(printf 'Update docs for %s\n\nSigned-off-by: %s <%s>' "${VERSION}" "${BOT_NAME}" "${BOT_EMAIL}")" \
  --arg tree "${TREE_SHA}" --arg parent "${BASE_SHA}" \
  '{message: $message, tree: $tree, parents: [$parent]}' |
  gh api --method POST "repos/${GITHUB_REPOSITORY}/git/commits" --input -)"
COMMIT_SHA="$(jq --raw-output '.sha' <<< "${COMMIT}")"
if [[ ! "${COMMIT_SHA}" =~ ^[0-9a-f]{40}$ ]] ||
  ! jq --exit-status '.verification.verified == true' <<< "${COMMIT}" > /dev/null; then
  echo "Error: GitHub did not verify release commit ${COMMIT_SHA} ($(jq --raw-output '.verification.reason' <<< "${COMMIT}")). GH_TOKEN must be a GitHub App installation token."
  exit 1
fi

# Any other existing tip must be an ancestor; GitHub rejects anything else.
if [[ "${EXISTS}" == true ]]; then
  gh api --method PATCH "repos/${GITHUB_REPOSITORY}/git/refs/heads/${CHANNEL_VERSION}" \
    -f sha="${COMMIT_SHA}" -F force=false --silent
else
  gh api --method POST "repos/${GITHUB_REPOSITORY}/git/refs" \
    -f ref="refs/heads/${CHANNEL_VERSION}" -f sha="${COMMIT_SHA}" --silent
fi
echo "Published verified docs commit ${COMMIT_SHA} to ${CHANNEL_VERSION}."
