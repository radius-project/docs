#!/bin/bash

# Copyright 2026 The Radius Authors.
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
TEST_ROOT="$(mktemp -d)"
readonly TEST_ROOT
trap 'rm -rf "${TEST_ROOT}"' EXIT

mkdir -p "${TEST_ROOT}/bin"
cat > "${TEST_ROOT}/bin/gh" << 'EOF'
#!/bin/bash
set -euo pipefail

[[ "$1" == api ]] || exit 1
shift
method=GET
endpoint=""
fields=""
input=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --method) method="$2"; shift 2 ;;
        --input) [[ "$2" == - ]]; input=true; shift 2 ;;
        --jq) shift 2 ;;
        --silent) shift ;;
        -f | -F) fields+="$2"$'\n'; shift 2 ;;
        *) [[ -z "${endpoint}" ]]; endpoint="$1"; shift ;;
    esac
done
printf '%s %s\n' "${method}" "${endpoint}" >> "${REQUEST_LOG}"
[[ "${endpoint}" == repos/radius-project/docs/* || "${endpoint}" == graphql ]] || exit 1
payload=""
if [[ "${input}" == true ]]; then payload="$(cat)"; fi
case "${method} ${endpoint}" in
    "POST repos/radius-project/docs/git/blobs")
        if [[ "${SCENARIO}" == blob-error ]]; then
            echo "injected blob failure" >&2; exit 42
        fi
        jq -e '.encoding == "base64"' <<< "${payload}" > /dev/null
        content="$(jq -r .content <<< "${payload}" | base64 --decode)"
        if [[ "${content}" == "$(<bicepconfig.json)" ]]; then
            if [[ "${SCENARIO}" == bicep-blob-error ]]; then
                echo "injected Bicep blob failure" >&2; exit 42
            fi
        else
            [[ "${content}" == "$(<config.toml)" ]]
        fi
        printf '%s' "${payload}" | jq -r .content | base64 --decode | git hash-object -w --stdin
        ;;
    "POST repos/radius-project/docs/git/trees")
        jq -e --arg base "$(git rev-parse 'HEAD^{tree}')" \
            --arg blob "$(git rev-parse :config.toml)" \
            --arg bicep_blob "$(git rev-parse :bicepconfig.json)" '
            .base_tree == $base and
            .tree == [
                {path:"config.toml",mode:"100644",type:"blob",sha:$blob},
                {path:"bicepconfig.json",mode:"100644",type:"blob",sha:$bicep_blob}
            ]
        ' <<< "${payload}" > /dev/null
        if [[ "${SCENARIO}" == wrong-tree ]]; then
            printf '%040d\n' 1
        else
            git write-tree
        fi
        ;;
    "POST repos/radius-project/docs/git/commits")
        if [[ "${SCENARIO}" == commit-error ]]; then
            echo "injected commit failure" >&2; exit 42
        fi
        jq -e --arg parent "$(git rev-parse HEAD)" --arg tree "$(git write-tree)" \
            --arg message "$(printf 'Update docs for v%s\n\nSigned-off-by: %s <%s>' "${TEST_RELEASE_VERSION}" "${BOT_NAME}" "${BOT_EMAIL}")" '
            keys == ["message","parents","tree"] and
            .message == $message and .tree == $tree and .parents == [$parent]
        ' <<< "${payload}" > /dev/null
        verified=true
        reason=valid
        sha=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
        if [[ "${SCENARIO}" == unsigned ]]; then verified=false; reason=unsigned; fi
        if [[ "${SCENARIO}" == invalid-sha ]]; then sha=null; fi
        if [[ "${SCENARIO}" == missing-verification ]]; then
            jq -n --arg sha "${sha}" '{sha:$sha}'
        else
            jq -n --arg sha "${sha}" --arg reason "${reason}" --argjson verified "${verified}" \
                '{sha:$sha,verification:{verified:$verified,reason:$reason}}'
        fi
        ;;
    # gh sends GraphQL as POST; the stub records only the endpoint.
    "GET graphql")
        [[ "${fields}" == *$'owner=radius-project\n'* && "${fields}" == *$'name=docs\n'* ]]
        [[ "${fields}" == *$'ref=refs/heads/v0.63\n'* ]]
        if [[ "${SCENARIO}" == lookup-error ]]; then
            echo "injected branch lookup failure" >&2; exit 42
        fi
        # A published tip matches when its only parent is the checkout and its
        # tree is the staged release configuration.
        parent="$(git rev-parse HEAD)" tree="$(git write-tree)" valid=true
        case "${SCENARIO}" in
            published) ;;
            existing | update-error | published-other-parent) parent="$(printf 'b%.0s' {1..40})" ;;
            published-other-tree) tree="$(printf 'c%.0s' {1..40})" ;;
            published-unverified) valid=false ;;
            lookup-incomplete) printf '{"data":{"repository":null}}\n'; exit 0 ;;
            *) printf '{"data":{"repository":{"ref":null}}}\n'; exit 0 ;;
        esac
        jq -n --arg parent "${parent}" --arg tree "${tree}" --argjson valid "${valid}" '
            {data:{repository:{ref:{target:{
                oid:"dddddddddddddddddddddddddddddddddddddddd", tree:{oid:$tree},
                parents:{nodes:[{oid:$parent}]}, signature:{isValid:$valid}
            }}}}}'
        ;;
    "POST repos/radius-project/docs/git/refs")
        [[ "${fields}" == *$'ref=refs/heads/v0.63\n'* ]]
        [[ "${fields}" == *$'sha=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n'* ]]
        ;;
    "PATCH repos/radius-project/docs/git/refs/heads/v0.63")
        [[ "${fields}" == *$'force=false\n'* ]]
        [[ "${fields}" == *$'sha=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n'* ]]
        if [[ "${SCENARIO}" == update-error || "${SCENARIO}" == published-* ]]; then
            echo "non-fast-forward branch update rejected" >&2; exit 42
        fi
        ;;
    *) echo "Unexpected API request: ${method} ${endpoint}" >&2; exit 1 ;;
esac
EOF
chmod +x "${TEST_ROOT}/bin/gh"

run_case() {
    local scenario="$1"
    local expected="$2"
    local version="${3:-0.63.0}"
    local expected_tag="${4:-0.63}"
    local root="${TEST_ROOT}/${scenario}"
    local repo="${root}/checkout"
    local before status=0 output bot_name=radius-release site_root=https://docs.radapp.io

    mkdir -p "${repo}/.github/scripts"
    cp "${SCRIPT_DIR}/set_bicep_extension_tags.sh" "${repo}/.github/scripts/"
    git -C "${repo}" init -q -b edge
    git -C "${repo}" config user.name "Release fixture"
    git -C "${repo}" config user.email fixture@example.test
    git -C "${repo}" config commit.gpgsign false
    git -C "${repo}" config core.autocrlf false
    cat > "${repo}/config.toml" << 'EOF'
baseURL = "https://docs.radapp.io/edge/"
version_menu = "edge"
name = "latest"
version = "edge"
github_branch = "edge"
chart_version = "0.62.0"
indexName = "radapp-dev-edge"
title = "Unrelated configuration"
EOF
    cat > "${repo}/bicepconfig.json" << 'EOF'
{
  "experimentalFeaturesEnabled": {"ociEnabled": true},
  "extensions": {
    "radius": "br:ghcr.io/radius-project/bicep-types-radius:edge",
    "aws": "br:ghcr.io/radius-project/bicep-types-aws:edge",
    "mycompany": "br:mycompany.azurecr.io/radius-resources:latest",
    "local": "./mycompany-radius-resources.tgz"
  }
}
EOF
    if [[ "${scenario}" == formatted ]]; then
        site_root=https://example.test/project
        cat > "${repo}/config.toml" << 'EOF'
  baseURL='https://example.test/project/edge/' # preserve the host and project path
  version_menu='edge' # current channel
 name='latest' # release label
 version = 'edge' # comment
github_branch= 'edge'
chart_version = '0.62.0' # old chart version
 indexName= 'radapp-dev-edge'
title = "Unrelated configuration"
EOF
    elif [[ "${scenario}" == drift ]]; then
        sed -i '/^chart_version/d' "${repo}/config.toml"
    elif [[ "${scenario}" == no-change ]]; then
        cat > "${repo}/config.toml" << 'EOF'
baseURL = "https://docs.radapp.io/latest/"
version_menu = "latest (0.63)"
name = "latest (0.63)"
version = "v0.63"
github_branch = "v0.63"
chart_version = "0.63.0"
indexName = "radapp-dev"
title = "Unrelated configuration"
EOF
        sed -i 's/:edge"/:0.63"/g' "${repo}/bicepconfig.json"
    elif [[ "${scenario}" == invalid-bicep ]]; then
        sed -i 's/"ociEnabled": true/"ociEnabled": false/' "${repo}/bicepconfig.json"
    elif [[ "${scenario}" == existing-acr ]]; then
        cat > "${repo}/bicepconfig.json" << 'EOF'
{
  "extensions": {
    "radius": "br:biceptypes.azurecr.io/radius:0.62",
    "aws": "br:biceptypes.azurecr.io/aws:0.62",
    "mycompany": "br:mycompany.azurecr.io/radius-resources:latest",
    "local": "./mycompany-radius-resources.tgz"
  }
}
EOF
    fi
    printf 'Existing documentation\n' > "${repo}/README.md"
    git -C "${repo}" add .
    git -C "${repo}" commit -qm fixture
    before="$(git -C "${repo}" rev-parse HEAD)"
    if [[ "${scenario}" == dirty ]]; then
        printf 'Uncommitted user change\n' >> "${repo}/README.md"
    elif [[ "${scenario}" == missing-bot ]]; then
        bot_name=""
    fi
    : > "${root}/requests"
    output="$(
        cd "${repo}"
        PATH="${TEST_ROOT}/bin:${PATH}" GH_TOKEN=fixture-token \
            GITHUB_REPOSITORY=radius-project/docs BOT_NAME="${bot_name}" \
            BOT_EMAIL='294554884+radius-release[bot]@users.noreply.github.com' \
            REQUEST_LOG="${root}/requests" SCENARIO="${scenario}" TEST_RELEASE_VERSION="${version}" \
            bash "${SCRIPT_DIR}/release-docs.sh" "${version}" 2>&1
    )" || status=$?
    if [[ "${expected}" == success ]]; then
        [[ "${status}" == 0 ]] || {
            echo "${output}" >&2
            return 1
        }
        grep -Fq 'Published verified docs commit' <<< "${output}"
        for line in "baseURL = \"${site_root}/latest/\"" 'version_menu = "latest (0.63)"' 'name = "latest (0.63)"' \
            'version = "v0.63"' 'github_branch = "v0.63"' \
            "chart_version = \"${version}\"" 'indexName = "radapp-dev"' \
            'title = "Unrelated configuration"'; do
            grep -Fxq "${line}" "${repo}/config.toml"
        done
        if [[ "${scenario}" == existing-acr ]]; then
            [[ "$(git -C "${repo}" diff --cached --name-only)" == config.toml ]]
            git -C "${repo}" diff --exit-code HEAD -- bicepconfig.json
        else
            jq -e --arg tag "${expected_tag}" '
                .experimentalFeaturesEnabled.ociEnabled == true and
                .extensions.radius == ("br:ghcr.io/radius-project/bicep-types-radius:" + $tag) and
                .extensions.aws == ("br:ghcr.io/radius-project/bicep-types-aws:" + $tag)
            ' "${repo}/bicepconfig.json" > /dev/null
            [[ "$(git -C "${repo}" diff --cached --name-only)" == $'bicepconfig.json\nconfig.toml' ]]
        fi
        jq -e '
            .extensions.mycompany == "br:mycompany.azurecr.io/radius-resources:latest" and
            .extensions.local == "./mycompany-radius-resources.tgz"
        ' "${repo}/bicepconfig.json" > /dev/null
        [[ "$(wc -l < "${root}/requests")" == 6 ]]
        if [[ "${scenario}" == existing ]]; then
            grep -Fxq 'PATCH repos/radius-project/docs/git/refs/heads/v0.63' "${root}/requests"
        else
            grep -Fxq 'POST repos/radius-project/docs/git/refs' "${root}/requests"
        fi
    else
        [[ "${status}" != 0 ]] || {
            echo "${scenario} unexpectedly succeeded" >&2
            return 1
        }
        if grep -Fq 'Published verified docs commit' <<< "${output}"; then
            echo "${scenario} reported a successful publication" >&2
            return 1
        fi
        if [[ "${scenario}" != update-error ]]; then
            if grep -Eq '^(POST|PATCH) repos/radius-project/docs/git/refs' "${root}/requests"; then
                echo "${scenario} published an unverified ref" >&2
                return 1
            fi
        fi
        case "${scenario}" in
        unsigned | missing-verification | invalid-sha)
            grep -Fq 'GitHub did not verify release commit' <<< "${output}"
            if [[ "$(tail -n 1 "${root}/requests")" != 'POST repos/radius-project/docs/git/commits' ]]; then
                echo "${scenario} continued after verification failure" >&2
                return 1
            fi
            ;;
        wrong-tree)
            grep -Fq 'does not match the local release configuration' <<< "${output}"
            if grep -Fq 'POST repos/radius-project/docs/git/commits' "${root}/requests"; then
                echo "${scenario} created a commit from an unexpected tree" >&2
                return 1
            fi
            ;;
        bicep-blob-error)
            grep -Fq 'injected Bicep blob failure' <<< "${output}"
            if grep -Fq 'POST repos/radius-project/docs/git/trees' "${root}/requests"; then
                echo "${scenario} created a tree after Bicep blob failure" >&2
                return 1
            fi
            ;;
        invalid-bicep)
            grep -Fq 'Production GHCR extensions require ociEnabled: true' <<< "${output}"
            [[ ! -s "${root}/requests" ]]
            ;;
        missing-bot | dirty | drift | no-change)
            [[ ! -s "${root}/requests" ]]
            ;;
        esac
    fi
    [[ "$(git -C "${repo}" rev-parse HEAD)" == "${before}" ]]
    [[ "$(git -C "${repo}" branch --show-current)" == edge ]]
    printf 'PASS: %s\n' "${scenario}"
}

# Fixture for the dry-run and published-release cases: an edge checkout with the
# release helpers, so the script can run any of them.
new_checkout() {
    local repo="$1"
    mkdir -p "${repo}/.github/scripts"
    cp "${SCRIPT_DIR}"/*.sh "${repo}/.github/scripts/"
    git -C "${repo}" init -q -b edge
    git -C "${repo}" config user.name "Release fixture"
    git -C "${repo}" config user.email fixture@example.test
    git -C "${repo}" config commit.gpgsign false
    git -C "${repo}" config core.autocrlf false
    cat > "${repo}/config.toml" << 'EOF'
baseURL = "https://docs.radapp.io/edge/"
version_menu = "edge"
name = "latest"
version = "edge"
github_branch = "edge"
chart_version = "0.62.0"
indexName = "radapp-dev-edge"
title = "Unrelated configuration"
EOF
    cat > "${repo}/bicepconfig.json" << 'EOF'
{
  "experimentalFeaturesEnabled": {"ociEnabled": true},
  "extensions": {
    "radius": "br:ghcr.io/radius-project/bicep-types-radius:edge",
    "aws": "br:ghcr.io/radius-project/bicep-types-aws:edge"
  }
}
EOF
    printf 'Existing documentation\n' > "${repo}/README.md"
}

commit_checkout() {
    git -C "$1" add .
    git -C "$1" commit -qm fixture
}

# The dry run must apply the release configuration without credentials or any
# GitHub API call, and leave HEAD and the branch untouched.
run_dry_run_case() {
    local scenario="$1"
    local expected="$2"
    local version="${3-0.63.0-rc.1}"
    local root="${TEST_ROOT}/${scenario}"
    local repo="${root}/checkout"
    local before status=0 output
    local -a args=(--dry-run ${version:+"${version}"})
    local -a credentials=(-u GH_TOKEN -u GITHUB_REPOSITORY -u BOT_NAME -u BOT_EMAIL)

    new_checkout "${repo}"
    if [[ "${scenario}" == dry-run-drift ]]; then
        sed -i '/^chart_version/d' "${repo}/config.toml"
    elif [[ "${scenario}" == dry-run-trailing-flag ]]; then
        # With release credentials present, a misplaced flag must not publish.
        args=("${version}" --dry-run)
        credentials=(GH_TOKEN=fixture-token GITHUB_REPOSITORY=radius-project/docs BOT_NAME=radius-release
            'BOT_EMAIL=294554884+radius-release[bot]@users.noreply.github.com')
    fi
    commit_checkout "${repo}"
    before="$(git -C "${repo}" rev-parse HEAD)"
    if [[ "${scenario}" == dry-run-dirty ]]; then
        printf 'Uncommitted user change\n' >> "${repo}/README.md"
    fi
    : > "${root}/requests"
    output="$(
        cd "${repo}"
        env "${credentials[@]}" \
            PATH="${TEST_ROOT}/bin:${PATH}" REQUEST_LOG="${root}/requests" SCENARIO="${scenario}" \
            bash "${SCRIPT_DIR}/release-docs.sh" "${args[@]}" 2>&1
    )" || status=$?
    if [[ "${expected}" == success ]]; then
        [[ "${status}" == 0 ]] || {
            echo "${output}" >&2
            return 1
        }
        grep -Fq 'No GitHub API calls were made' <<< "${output}"
        for line in 'baseURL = "https://docs.radapp.io/latest/"' 'version_menu = "latest (0.63)"' \
            'name = "latest (0.63)"' 'version = "v0.63"' 'github_branch = "v0.63"' \
            "chart_version = \"${version}\"" 'indexName = "radapp-dev"' \
            'title = "Unrelated configuration"'; do
            grep -Fxq "${line}" "${repo}/config.toml"
        done
        git -C "${repo}" diff --cached --name-only | grep -Fxq config.toml
        # Everything the dry run changed is staged for the site build to use.
        git -C "${repo}" diff --quiet
    else
        [[ "${status}" != 0 ]] || {
            echo "${scenario} unexpectedly succeeded" >&2
            return 1
        }
        if grep -Fq 'Dry run:' <<< "${output}"; then
            echo "${scenario} reported a successful dry run" >&2
            return 1
        fi
        case "${scenario}" in
        dry-run-dirty) grep -Fq 'requires a clean docs checkout' <<< "${output}" ;;
        dry-run-drift) grep -Fq "expected line for 'chart_version'" <<< "${output}" ;;
        dry-run-missing-version) grep -Fq 'VERSION_NUMBER is not set' <<< "${output}" ;;
        dry-run-trailing-flag) grep -Fq 'Unexpected arguments' <<< "${output}" ;;
        dry-run-invalid-version)
            grep -Fq 'is not a valid semantic version' <<< "${output}"
            git -C "${repo}" diff --quiet HEAD
            ;;
        esac
    fi
    [[ ! -s "${root}/requests" ]] || {
        echo "${scenario} called the GitHub API:" >&2
        cat "${root}/requests" >&2
        return 1
    }
    [[ "$(git -C "${repo}" rev-parse HEAD)" == "${before}" ]]
    [[ "$(git -C "${repo}" branch --show-current)" == edge ]]
    printf 'PASS: %s\n' "${scenario}"
}

run_dry_run_case dry-run-rc success
run_dry_run_case dry-run-final success 0.63.0
run_dry_run_case dry-run-dirty failure
run_dry_run_case dry-run-drift failure
run_dry_run_case dry-run-missing-version failure ""
run_dry_run_case dry-run-trailing-flag failure 0.63.0
run_dry_run_case dry-run-invalid-version failure 0.63.foo

echo "Docs release dry-run tests passed (7 cases)."

# A rerun after a lost response finds vX.Y already at this exact release. Only a
# verified tip whose only parent is the checkout and whose tree matches the
# staged release configuration is reused; any other tip goes through the normal,
# fast-forward-only publication, which GitHub rejects.
run_published_case() {
    local scenario="$1"
    local expected="$2"
    local root="${TEST_ROOT}/${scenario}"
    local repo="${root}/checkout"
    local before status=0 output

    new_checkout "${repo}"
    commit_checkout "${repo}"
    before="$(git -C "${repo}" rev-parse HEAD)"
    : > "${root}/requests"
    output="$(
        cd "${repo}"
        PATH="${TEST_ROOT}/bin:${PATH}" GH_TOKEN=fixture-token \
            GITHUB_REPOSITORY=radius-project/docs BOT_NAME=radius-release \
            BOT_EMAIL='294554884+radius-release[bot]@users.noreply.github.com' \
            REQUEST_LOG="${root}/requests" SCENARIO="${scenario}" \
            bash "${SCRIPT_DIR}/release-docs.sh" 0.63.0 2>&1
    )" || status=$?
    if [[ "${expected}" == success ]]; then
        [[ "${status}" == 0 ]] || {
            echo "${output}" >&2
            return 1
        }
        grep -Fq 'already published to v0.63 as verified commit dddddddddddddddddddddddddddddddddddddddd' <<< "${output}"
        # Nothing is created or written: the lookup is the only request.
        [[ "$(<"${root}/requests")" == 'GET graphql' ]] || {
            echo "${scenario} made unexpected requests:" >&2
            cat "${root}/requests" >&2
            return 1
        }
    else
        [[ "${status}" != 0 ]] || {
            echo "${scenario} unexpectedly succeeded" >&2
            return 1
        }
        if grep -Eq 'already published|Published verified docs commit' <<< "${output}"; then
            echo "${scenario} reported a publication" >&2
            return 1
        fi
        if grep -Fxq 'POST repos/radius-project/docs/git/refs' "${root}/requests"; then
            echo "${scenario} tried to create an existing branch" >&2
            return 1
        fi
        case "${scenario}" in
        lookup-incomplete)
            grep -Fq 'Could not look up v0.63' <<< "${output}"
            [[ "$(<"${root}/requests")" == 'GET graphql' ]]
            ;;
        *)
            # The tip was not reused: the script created its own release commit.
            grep -Fxq 'POST repos/radius-project/docs/git/commits' "${root}/requests"
            ;;
        esac
    fi
    [[ "$(git -C "${repo}" rev-parse HEAD)" == "${before}" ]]
    [[ "$(git -C "${repo}" branch --show-current)" == edge ]]
    printf 'PASS: %s\n' "${scenario}"
}

run_published_case published success
run_published_case published-other-parent failure
run_published_case published-other-tree failure
run_published_case published-unverified failure
run_published_case lookup-incomplete failure

echo "Docs release rerun tests passed (5 cases)."

run_case create success
run_case existing success
run_case formatted success
run_case unsigned failure
run_case missing-verification failure
run_case invalid-sha failure
run_case wrong-tree failure
run_case blob-error failure
run_case bicep-blob-error failure
run_case commit-error failure
run_case lookup-error failure
run_case update-error failure
run_case missing-bot failure
run_case dirty failure
run_case drift failure
run_case no-change failure
run_case invalid-bicep failure
run_case existing-acr success
run_case dotted-rc success 0.63.0-rc.1 0.63.0-rc.1
run_case compact-rc success 0.63.0-rc1 0.63.0-rc1

echo "Docs release script tests passed (20 cases)."
