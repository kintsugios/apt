#!/bin/bash
# Runs inside the container of release-source.sh. Usage: update-release.sh <repository>
set -euo pipefail
REPOSITORY=$1
export DEBIAN_FRONTEND=noninteractive
apt-get update -q >/dev/null
apt-get install -y -q --no-install-recommends apt-utils dpkg-dev gnupg curl git openssh-client ca-certificates python3 >/dev/null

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
[ -z "${DRY_RUN}" ] || exit 0

umask 077
base64 -d <<<"${DEPLOY_KEY}" >/root/deploy_key
unset DEPLOY_KEY
echo 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' >/root/known_hosts
export GIT_SSH_COMMAND="ssh -i /root/deploy_key -o IdentitiesOnly=yes -o UserKnownHostsFile=/root/known_hosts"
umask 022
# From the main branch, which has the workflow: the key may not add one
git clone -q --depth 1 "https://github.com/${REPOSITORY}" /incoming
cd /incoming
git switch -q -c incoming
mkdir parts
cp /tool/release.py .
cp /source/Packages /source/Packages.gz /source/InRelease .
# A file at GitHub may have 100 MB
for file in /source/*.deb; do split -b 90M -d -a 2 "${file}" "parts/$(basename "${file}").part"; done
git config user.name KintsugiOS
git config user.email build@localhost
git add -A
git commit -q -m "New packages"
git push -q -f "git@github.com:${REPOSITORY}.git" incoming

# Done when apt gets the new list
for _ in $(seq 60); do
  sleep 20
  if curl -fsSL "https://github.com/${REPOSITORY}/releases/download/apt/InRelease" 2>/dev/null | cmp -s - /source/InRelease \
    && curl -fsSL "https://github.com/${REPOSITORY}/releases/download/apt/Packages" 2>/dev/null | cmp -s - /source/Packages; then
    echo "published"
    exit 0
  fi
done
echo >&2 "The release does not have the new list, see the runs at GitHub"
exit 1
