#!/bin/bash
# Runs inside the container of publish.sh.
# Usage: update-repository.sh testing <directory with .deb files>
#        update-repository.sh stable <version of the release>
set -euo pipefail

SUITE=$1
case "${SUITE}" in
  testing) PACKAGES=$2 ;;
  stable) RELEASE=$2 ;;
  *) echo >&2 "Unknown suite: ${SUITE}"; exit 1 ;;
esac
KEEP=2          # versions of each package
KEEP_INDEXES=6  # old package lists, for clients with an older InRelease from the cache
# Only for the ISO, never for an installed system
EXCLUDE=(cutefish-installer)
# Published once and taken back: "<package>_<version>"
WITHDRAWN=(kintsugios-accounts_0.6.0 t2-dsp_0.1.0-1kintsugios4)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q >/dev/null
apt-get install -y -q --no-install-recommends apt-utils dpkg-dev git gnupg openssh-client ca-certificates python3 >/dev/null

umask 077
export GNUPGHOME=/root/gnupg
mkdir -p "${GNUPGHOME}"
base64 -d <<<"${APT_SIGNING_KEY}" | gpg --batch --quiet --import
FINGERPRINT=$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" {print $10; exit}')
base64 -d <<<"${APT_DEPLOY_KEY}" >/root/deploy_key
echo 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' >/root/known_hosts
export GIT_SSH_COMMAND="ssh -i /root/deploy_key -o IdentitiesOnly=yes -o UserKnownHostsFile=/root/known_hosts"
unset APT_SIGNING_KEY APT_DEPLOY_KEY
umask 022
git config --global --add safe.directory '*'
git config --global user.name KintsugiOS
git config --global user.email build@localhost

update() {  # in the working tree
  local pool="pool/${SUITE}" dist="dists/${SUITE}" lists="dists/${SUITE}/main/binary-amd64"
  mkdir -p "${pool}" "${lists}/by-hash/SHA256"
  # Called on their own, not in a condition: there bash would go on after an error
  "fill_${SUITE}"
  write_lists
}

fill_stable() {  # the packages of a release, as they are in testing
  local file name version before files
  for file in "${pool}"/kintsugios-release_*.deb; do
    [ -e "${file}" ] || continue
    before=$(dpkg-deb -f "${file}" Version)
    if dpkg --compare-versions "${before}" gt "${RELEASE}"; then echo >&2 "${before} is in stable already"; exit 1; fi
  done
  files=$(python3 /tool/release-packages.py copy pool/testing "${RELEASE}")
  while read -r file; do
    name=$(dpkg-deb -f "${file}" Package)
    version=$(dpkg-deb -f "${file}" Version)
    [[ " ${EXCLUDE[*]} " != *" ${name} "* ]] || { echo >&2 "${name} is only for the ISO"; exit 1; }
    if [ -e "${pool}/$(basename "${file}")" ]; then continue; fi
    cp "${file}" "${pool}/"
    echo "new in stable: ${name} ${version}"
  done <<<"${files}"
  # What the release no longer names
  for file in "${pool}"/*.deb; do
    name=$(dpkg-deb -f "${file}" Package)
    grep -q "/${name}_[^/]*$" <<<"${files}" || { rm "${file}"; echo "no longer in the release: $(basename "${file}")"; }
  done
  take_back
  : >/tmp/needed
  keep_newest
}

fill_testing() {
  local file name version
  for file in "${PACKAGES}"/*.deb; do
    name=$(dpkg-deb -f "${file}" Package)
    version=$(dpkg-deb -f "${file}" Version)
    [[ " ${EXCLUDE[*]} " != *" ${name} "* ]] || { echo "left out: ${name}"; continue; }
    [[ " ${WITHDRAWN[*]} " != *" ${name}_${version} "* ]] || { echo "withdrawn: ${name} ${version}"; continue; }
    if [ -e "${pool}/$(basename "${file}")" ]; then echo "already there: ${name} ${version}"; continue; fi
    install -m 644 "${file}" "${pool}/"
    echo "new: ${name} ${version}"
  done

  take_back
  # A release may go to stable when testing has newer packages already
  python3 /tool/release-packages.py needed "${pool}" >/tmp/needed
  keep_newest
}

take_back() {
  local file name
  for name in "${WITHDRAWN[@]}"; do
    for file in "${pool}/${name}"_*.deb; do
      [ -e "${file}" ] || continue
      rm "${file}"
      rm -f "${lists}/by-hash/recent"  # the old lists still name it
      echo "withdrawn: ${name}"
    done
  done
}

keep_newest() {  # of each package the newest versions, and those in /tmp/needed
  local file name old
  for name in $(for file in "${pool}"/*.deb; do dpkg-deb -f "${file}" Package; done | sort -u); do
    while read -r old; do
      if grep -qxF "${old}" /tmp/needed; then continue; fi
      rm "${old}"
      echo "removed: $(basename "${old}")"
    done < <(for file in "${pool}/${name}"_*.deb; do echo "$(dpkg-deb -f "${file}" Version) ${file}"; done \
      | sort_versions | tail -n +$((KEEP + 1)) | cut -d' ' -f2)
  done
}

write_lists() {
  local file
  apt-ftparchive packages "${pool}" >"${lists}/Packages"
  gzip -9nk -f "${lists}/Packages"
  # Lists under the name of their checksum: GitHub's cache may serve an old
  # InRelease with new lists for some minutes
  for file in "${lists}/Packages" "${lists}/Packages.gz"; do
    cp "${file}" "${lists}/by-hash/SHA256/$(sha256sum "${file}" | cut -d' ' -f1)"
  done
  { sha256sum "${lists}/Packages" "${lists}/Packages.gz" | cut -d' ' -f1; cat "${lists}/by-hash/recent" 2>/dev/null || true; } \
    | awk '!seen[$0]++' | head -n $((KEEP_INDEXES * 2)) >/tmp/recent
  mv /tmp/recent "${lists}/by-hash/recent"
  for file in "${lists}/by-hash/SHA256"/*; do
    grep -qx "$(basename "${file}")" "${lists}/by-hash/recent" || rm "${file}"
  done

  rm -f "${dist}/InRelease" "${dist}/Release" "${dist}/Release.gpg"
  apt-ftparchive -o APT::FTPArchive::Release::Origin=KintsugiOS -o APT::FTPArchive::Release::Label=KintsugiOS \
    -o APT::FTPArchive::Release::Suite="${SUITE}" -o APT::FTPArchive::Release::Codename="${SUITE}" \
    -o APT::FTPArchive::Release::Architectures=amd64 -o APT::FTPArchive::Release::Components=main \
    -o APT::FTPArchive::Release::Acquire-By-Hash=yes release "${dist}" >/tmp/Release
  mv /tmp/Release "${dist}/Release"
  gpg --batch --yes --local-user "${FINGERPRINT}" --digest-algo SHA512 --clearsign -o "${dist}/InRelease" "${dist}/Release"

  gpg --batch --yes --export "${FINGERPRINT}" >kintsugios-archive-keyring.gpg
  cp /tool/index.html .
  touch .nojekyll
}

sort_versions() {  # lines "<version> <file>", the newest first
  local -a lines=()
  local line i
  while read -r line; do
    for ((i = 0; i < ${#lines[@]}; i++)); do
      if dpkg --compare-versions "${line%% *}" gt "${lines[i]%% *}"; then break; fi
    done
    lines=("${lines[@]:0:i}" "${line}" "${lines[@]:i}")
  done
  printf '%s\n' "${lines[@]}"
}

# Another job may publish at the same time: then start again from its state
for attempt in 1 2 3 4 5; do
  rm -rf /work && git init -q -b gh-pages /work && cd /work
  git remote add origin "${APT_REMOTE}"
  lease=
  if git ls-remote --exit-code origin refs/heads/gh-pages >/dev/null; then
    git fetch -q --depth 1 origin gh-pages
    lease=$(git rev-parse FETCH_HEAD)
    git checkout -q FETCH_HEAD -- .
  elif [ $? != 2 ]; then
    echo >&2 "The repository can't be reached"; exit 1
  fi
  update
  git add -A
  git commit -q -m "Packages of $(date -u '+%Y-%m-%d %H:%M') UTC"
  if git push -q --force-with-lease="gh-pages:${lease}" origin gh-pages; then
    echo "published in ${SUITE}, signed by ${FINGERPRINT}"
    exit 0
  fi
  echo >&2 "Someone else published meanwhile, once more (${attempt})"
  sleep $((attempt * 5))
done
exit 1
