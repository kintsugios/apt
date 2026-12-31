#!/bin/bash
# Adds packages to KintsugiOS's apt repository and signs it. The repository is
# the branch gh-pages of https://github.com/kintsugios/apt, one single commit
# that each run replaces: old packages don't pile up in the history.
#
# Usage: publish.sh <testing|stable> <directory with .deb files>
#   APT_SIGNING_KEY   secret GPG key, armored, as base64 in one line (base64 -w0)
#   APT_DEPLOY_KEY    SSH key that may write to the repository, the same way
# In one line because Gitea masks a secret in the log only then.
#   APT_REMOTE        optional: another repository, for tests
# Works from a CI job that only reaches the Docker daemon of its host.
set -euo pipefail

SUITE=$1
PACKAGES=$(realpath "$2")
HERE=$(cd "$(dirname "$0")" && pwd)
: "${APT_SIGNING_KEY:?}"
export APT_SIGNING_KEY APT_DEPLOY_KEY=${APT_DEPLOY_KEY:-} APT_REMOTE=${APT_REMOTE:-git@github.com:kintsugios/apt.git}
case "${SUITE}" in testing | stable) ;; *) echo >&2 "Unknown suite: ${SUITE}"; exit 1 ;; esac
[ ! -f "${PACKAGES}/SHA256SUMS" ] || (cd "${PACKAGES}" && sha256sum -c --quiet SHA256SUMS)

NAME="kintsugios-apt-${GITHUB_RUN_ID:-local}-$$"
trap 'docker rm -f "${NAME}" >/dev/null 2>&1 || true' EXIT
# The names of the variables only: the keys are not in the process list
docker create --name "${NAME}" -e APT_SIGNING_KEY -e APT_DEPLOY_KEY -e APT_REMOTE ${APT_TEST_MOUNT:+-v "${APT_TEST_MOUNT}"} \
  ubuntu:26.04 bash /tool/update-repository.sh "${SUITE}" /packages >/dev/null
docker cp -q "${HERE}/." "${NAME}:/tool"
docker cp -q "${PACKAGES}/." "${NAME}:/packages"
docker start -a "${NAME}"
