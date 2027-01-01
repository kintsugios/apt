#!/bin/bash
# Adds packages to the package source in the release "apt" of a repository at
# GitHub and signs it: for packages over the 100 MB that the branch of
# publish.sh can hold. Every file of the source is a file of that release.
#
# Usage: release-source.sh <repository> <directory with .deb files>
#   APT_SIGNING_KEY  secret GPG key, armored, as base64 in one line (base64 -w0)
#   RELEASE_TOKEN    GitHub token that may write the contents of the repository
#   DRY_RUN          optional: a directory, which gets the files instead of GitHub
# Works from a CI job that only reaches the Docker daemon of its host.
set -euo pipefail

REPOSITORY=$1
PACKAGES=$(realpath "$2")
HERE=$(cd "$(dirname "$0")" && pwd)
[[ "${REPOSITORY}" =~ ^kintsugios/[a-z-]+$ ]] || { echo >&2 "Unknown repository: ${REPOSITORY}"; exit 1; }
: "${APT_SIGNING_KEY:?}"
[ -n "${DRY_RUN:-}" ] || : "${RELEASE_TOKEN:?}"
export APT_SIGNING_KEY RELEASE_TOKEN=${RELEASE_TOKEN:-}
(cd "${PACKAGES}" && sha256sum -c --quiet SHA256SUMS)

NAME="kintsugios-release-${GITHUB_RUN_ID:-local}-$$"
trap 'docker rm -f "${NAME}" >/dev/null 2>&1 || true' EXIT
# The names of the variables only: the keys are not in the process list
docker create --name "${NAME}" -e APT_SIGNING_KEY -e RELEASE_TOKEN -e DRY_RUN="${DRY_RUN:+1}" \
  ubuntu:26.04 bash /tool/update-release.sh "${REPOSITORY}" >/dev/null
docker cp -q "${HERE}/." "${NAME}:/tool"
docker cp -q "${PACKAGES}/." "${NAME}:/packages"
docker start -a "${NAME}"
[ -z "${DRY_RUN:-}" ] || docker cp -q "${NAME}:/source/." "${DRY_RUN}"
