#!/bin/bash
# Adds packages to the package source in the release "apt" of a repository at
# GitHub and signs it: for packages over the 100 MB that the branch of
# publish.sh can hold. Every file of the source is a file of that release.
#
# Usage: release-source.sh <repository> <directory with .deb files>
#   APT_SIGNING_KEY  secret GPG key, armored, as base64 in one line (base64 -w0)
#   DEPLOY_KEY       SSH key that may write to the repository, the same way
#   DRY_RUN          optional: a directory, which gets the files instead of GitHub
#
# The key cannot write a release. So the files go to the branch "incoming", the
# packages in parts, and the workflow release-incoming.yml of that repository with
# the token of its run, makes the release of them and deletes the branch.
# Works from a CI job that only reaches the Docker daemon of its host.
set -euo pipefail

REPOSITORY=$1
PACKAGES=$(realpath "$2")
HERE=$(cd "$(dirname "$0")" && pwd)
[[ "${REPOSITORY}" =~ ^kintsugios/[a-z-]+$ ]] || { echo >&2 "Unknown repository: ${REPOSITORY}"; exit 1; }
: "${APT_SIGNING_KEY:?}"
[ -n "${DRY_RUN:-}" ] || : "${DEPLOY_KEY:?}"
export APT_SIGNING_KEY DEPLOY_KEY=${DEPLOY_KEY:-}
(cd "${PACKAGES}" && sha256sum -c --quiet SHA256SUMS)

NAME="kintsugios-release-${GITHUB_RUN_ID:-local}-$$"
trap 'docker rm -f "${NAME}" >/dev/null 2>&1 || true' EXIT
# The names of the variables only: the keys are not in the process list
docker create --name "${NAME}" -e APT_SIGNING_KEY -e DEPLOY_KEY -e DRY_RUN="${DRY_RUN:+1}" \
  ubuntu:26.04 bash /tool/update-release.sh "${REPOSITORY}" >/dev/null
docker cp -q "${HERE}/." "${NAME}:/tool"
docker cp -q "${PACKAGES}/." "${NAME}:/packages"
docker start -a "${NAME}"
[ -z "${DRY_RUN:-}" ] || docker cp -q "${NAME}:/source/." "${DRY_RUN}"
