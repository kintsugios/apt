#!/bin/bash
# Tests the way of a release from testing to stable, with small packages, a key
# and a repository of its own. Needs Docker; nothing leaves this computer.
# One container for all steps: update-repository.sh runs in it as in publish.sh.
#
# Usage: tests/suites-test.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
docker run --rm -i -v "${HERE}:/tool:ro" ubuntu:26.04 bash -s <<'END'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -q >/dev/null
apt-get install -y -q --no-install-recommends apt-utils dpkg-dev git gnupg openssh-client ca-certificates python3 >/dev/null
export GNUPGHOME=/tmp/key APT_REMOTE=/remote.git APT_DEPLOY_KEY=
mkdir -m 700 /tmp/key
gpg --batch --quiet --passphrase '' --quick-gen-key test ed25519 sign never 2>/dev/null
APT_SIGNING_KEY=$(gpg --batch --armor --export-secret-keys | base64 -w0)
export APT_SIGNING_KEY
git init -q --bare /remote.git

deb() {  # <directory> <package> <version> [control lines]
  mkdir -p "$1" /tmp/d/DEBIAN
  printf 'Package: %s\nVersion: %s\nArchitecture: all\nMaintainer: Test <test@localhost>\nDescription: test\n%b' "$2" "$3" "${4:-}" >/tmp/d/DEBIAN/control
  dpkg-deb --root-owner-group -b /tmp/d "$1" >/dev/null
}
# What the script installs is there already
mkdir /skip && ln -s /bin/true /skip/apt-get
run() { rm -rf /root/gnupg; env -u GNUPGHOME PATH="/skip:${PATH}" bash /tool/update-repository.sh "$@" >/tmp/log 2>&1; }
ok() { run "$@" || { echo "FAILED: $*"; tail -5 /tmp/log; exit 1; }; }
refused() { local why=$1; shift; if run "$@"; then echo "FAILED: $* should be refused"; exit 1; fi
  grep -q "${why}" /tmp/log || { echo "FAILED: $*, without \"${why}\""; tail -5 /tmp/log; exit 1; }; echo "ok: refused, ${why}"; }
pool() { git -C /remote.git ls-tree -r --name-only gh-pages "pool/$1/" | sed 's#.*/##; s/_all.deb//' | sort | paste -sd' '; }
is() { [ "$2" = "$3" ] || { echo "FAILED: $1"; echo "  is:     $2"; echo "  wanted: $3"; exit 1; }; echo "ok: $1"; }

deb /1 cutefish-a 1; deb /1 cutefish-b 1 'Depends: cutefish-a (>= 1), bash\n'; deb /1 kintsugios-x 1; deb /1 cutefish-installer 1
deb /1 kintsugios-release 27.0.0 'Breaks: cutefish-a (<< 1), cutefish-b (<< 1),\n kintsugios-x (<< 1), openssl (<< 3)\n'
ok testing /1
is "testing has every package but the installer" "$(pool testing)" "cutefish-a_1 cutefish-b_1 kintsugios-release_27.0.0 kintsugios-x_1"
refused "is not in pool/testing" stable 27.0.9
is "stable is still empty" "$(pool stable)" ""
ok stable 27.0.0
is "stable has the release" "$(pool stable)" "cutefish-a_1 cutefish-b_1 kintsugios-release_27.0.0 kintsugios-x_1"

deb /2 cutefish-a 2; deb /2 cutefish-b 2 'Depends: cutefish-a (>= 2)\n'; deb /2 cutefish-new 1
ok testing /2
is "a build reaches testing only" "$(pool stable)" "cutefish-a_1 cutefish-b_1 kintsugios-release_27.0.0 kintsugios-x_1"
deb /3 kintsugios-release 27.0.1 'Breaks: cutefish-a (<< 1), cutefish-b (<< 2), kintsugios-x (<< 1)\n'
ok testing /3
refused "cutefish-b needs cutefish-a (>= 2)" stable 27.0.1
deb /4 kintsugios-release 27.0.2 'Breaks: cutefish-a (<< 2), cutefish-b (<< 2), cutefish-gone (<< 1)\n'
ok testing /4
refused "cutefish-gone 1 is missing" stable 27.0.2
deb /5 kintsugios-release 27.1.0 'Breaks: cutefish-a (<< 2), cutefish-b (<< 2)\n'
ok testing /5
for v in 3 4 5; do deb /6 cutefish-a $v; done
ok testing /6
is "testing keeps what its releases name" "$(pool testing | tr ' ' '\n' | grep cutefish-a_ | paste -sd' ')" "cutefish-a_2 cutefish-a_4 cutefish-a_5"
ok stable 27.1.0
grep -q "only in testing.*cutefish-new" /tmp/log || { echo "FAILED: no hint at cutefish-new"; exit 1; }
is "stable has the next release, without what it dropped" "$(pool stable)" "cutefish-a_1 cutefish-a_2 cutefish-b_1 cutefish-b_2 kintsugios-release_27.0.0 kintsugios-release_27.1.0"
ok stable 27.1.0
refused "27.1.0 is in stable already" stable 27.0.0

# What a computer with the source of stable sees
git clone -q -b gh-pages /remote.git /site
chmod 755 /site
printf 'Types: deb\nURIs: file:/site\nSuites: stable\nComponents: main\nArchitectures: amd64\nSigned-By: /site/kintsugios-archive-keyring.gpg\n' >/etc/apt/sources.list.d/test.sources
apt-get update -q -o APT::Update::Error-Mode=any >/dev/null
apt-get install -y -q cutefish-b=1 cutefish-a=1 kintsugios-release=27.0.0 >/dev/null 2>&1
apt-get install -y -q kintsugios-release >/dev/null 2>&1
is "apt brings the release with its packages" "$(dpkg-query -W -f '${Package}_${Version} ' cutefish-a cutefish-b kintsugios-release)" "cutefish-a_2 cutefish-b_2 kintsugios-release_27.1.0 "
echo "all passed"
END
