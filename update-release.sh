#!/bin/bash
# Runs inside the container of release-source.sh. Usage: update-release.sh <repository>
set -euo pipefail
REPOSITORY=$1
export DEBIAN_FRONTEND=noninteractive
apt-get update -q >/dev/null
apt-get install -y -q --no-install-recommends apt-utils dpkg-dev gnupg curl ca-certificates python3 >/dev/null

umask 077
export GNUPGHOME=/root/gnupg
mkdir -p "${GNUPGHOME}"
base64 -d <<<"${APT_SIGNING_KEY}" | gpg --batch --quiet --import
FINGERPRINT=$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" {print $10; exit}')
unset APT_SIGNING_KEY
umask 022

mkdir -p /source
cp /packages/*.deb /source/
cd /source
# The lists of the packages there are, without fetching the packages
python3 /tool/release.py old "${REPOSITORY}" >/tmp/old
apt-ftparchive packages . >/tmp/new
python3 /tool/release.py merge /tmp/old /tmp/new >Packages
gzip -9nk Packages
apt-ftparchive -o APT::FTPArchive::Release::Origin=KintsugiOS -o APT::FTPArchive::Release::Label=KintsugiOS \
  -o APT::FTPArchive::Release::Suite=testing -o APT::FTPArchive::Release::Architectures=amd64 release . >/tmp/Release
# The packages are in Packages, the signed list names the lists only
grep -v '\.deb$' /tmp/Release >Release
gpg --batch --yes --local-user "${FINGERPRINT}" --digest-algo SHA512 --clearsign -o InRelease Release
rm Release
ls -l
[ -n "${DRY_RUN}" ] || python3 /tool/release.py upload "${REPOSITORY}"
