#!/bin/bash
# Builds the packages of a repository that has tools/build-deb.sh, in a
# container. Works from a CI job that only reaches the Docker daemon of its host.
#
# Usage: build-package.sh <checkout> <directory for the .deb files>
set -euo pipefail

SOURCE=$(realpath "$1")
OUT=$2
NAME="kintsugios-package-${GITHUB_RUN_ID:-local}-$$"
trap 'docker rm -f "${NAME}" >/dev/null 2>&1 || true' EXIT
docker create --name "${NAME}" -e DEBIAN_FRONTEND=noninteractive ubuntu:26.04 bash -euc '
  apt-get update -q >/dev/null
  apt-get install -y -q --no-install-recommends debhelper gettext curl ca-certificates xz-utils gtk-update-icon-cache >/dev/null
  mkdir -p /out && /source/tools/build-deb.sh /out' >/dev/null
docker cp -q "${SOURCE}/." "${NAME}:/source"
docker start -a "${NAME}"
rm -rf "${OUT}" && docker cp -q "${NAME}:/out" "${OUT}"
