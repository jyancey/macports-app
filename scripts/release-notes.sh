#!/bin/bash
#
#------------------------------------------------------------------------------
# Checks that a release tag matches the app's version, then prints the
# release notes from the annotated tag's message (the body after the
# subject line, or the subject when there is no body).
#
# Usage:
#  scripts/release-notes.sh <tag>
#------------------------------------------------------------------------------
#
set -euo pipefail
cd "$(dirname "$0")/.."

TAG="${1:?usage: scripts/release-notes.sh <tag>}"
VERSION="${TAG#v}"

# The fallback version in PortsApp.swift is what `swift run` shows, so a
# release whose tag disagrees with it was cut without the version bump.
for key in CFBundleShortVersionString CFBundleVersion; do
    fallback="$(sed -n "/${key}/s/.*?? \"\([^\"]*\)\".*/\1/p" Sources/PortsApp/PortsApp.swift)"
    if [[ "$fallback" != "$VERSION" ]]; then
        echo "error: tag ${TAG} doesn't match ${key} in Sources/PortsApp/PortsApp.swift" >&2
        exit 1
    fi
done

if ! git check-ref-format "refs/tags/${TAG}"; then
    echo "error: ${TAG} is not a valid tag name" >&2
    exit 1
fi

# Check both the local tag and its remote counterpart against the checkout.
tag_object="$(git rev-parse --verify "refs/tags/${TAG}")"
tag_commit="$(git rev-parse --verify "refs/tags/${TAG}^{commit}")"
head_commit="$(git rev-parse --verify 'HEAD^{commit}')"
if [[ "$tag_commit" != "$head_commit" ]]; then
    echo "error: tag ${TAG} does not point to the checked-out commit" >&2
    exit 1
fi
if ! remote_refs="$(git ls-remote --exit-code origin "refs/tags/${TAG}" "refs/tags/${TAG}^{}")"; then
    echo "error: could not read remote tag ${TAG} from origin" >&2
    exit 1
fi
remote_tag="$(printf '%s\n' "$remote_refs" | awk -v ref="refs/tags/${TAG}" '$2 == ref { print $1 }')"
if [[ "$remote_tag" != "$tag_object" ]]; then
    echo "error: remote tag ${TAG} differs from the checked-out tag" >&2
    exit 1
fi
remote_commit="$(printf '%s\n' "$remote_refs" | awk -v ref="refs/tags/${TAG}^{}" '$2 == ref { print $1 }')"
if [[ -z "$remote_commit" ]]; then
    remote_commit="$(printf '%s\n' "$remote_refs" | awk -v ref="refs/tags/${TAG}" '$2 == ref { print $1 }')"
fi
if [[ "$remote_commit" != "$head_commit" ]]; then
    echo "error: remote tag ${TAG} does not point to the checked-out commit" >&2
    exit 1
fi

if [[ "$(git cat-file -t "refs/tags/${TAG}")" != "tag" ]]; then
    echo "Release ${VERSION}"
    exit 0
fi
BODY="$(git for-each-ref "refs/tags/${TAG}" --format='%(contents:body)')"
if [[ -n "${BODY//[[:space:]]/}" ]]; then
    printf '%s\n' "$BODY"
else
    git for-each-ref "refs/tags/${TAG}" --format='%(contents:subject)'
fi
