# apt

The apt repository of KintsugiOS: <https://kintsugios.github.io/apt>, for amd64.

| Suite | For |
|---|---|
| `stable` | everyone: the releases of KintsugiOS, such as 27.1.0 |
| `testing` | testers: every finished build, package by package |

## Add it

```sh
sudo curl -fsSLo /usr/share/keyrings/kintsugios-archive-keyring.gpg https://kintsugios.github.io/apt/kintsugios-archive-keyring.gpg
sudo tee /etc/apt/sources.list.d/kintsugios.sources <<END
Types: deb
URIs: https://kintsugios.github.io/apt
Suites: stable
Components: main
Architectures: amd64
Signed-By: /usr/share/keyrings/kintsugios-archive-keyring.gpg
END
sudo apt update
```

The packages are for KintsugiOS 27 (Linux Mint 27, Ubuntu 26.04). Fingerprint of the key:
`64B3431613F82691733205684ECA06B8BB82C984`

## How it works

[`publish.sh`](publish.sh) adds the packages of a directory, keeps the two newest versions of each,
signs the lists and replaces the branch `gh-pages`, which GitHub Pages serves. The packages are built on
GitHub, in the repositories they belong to, and arrive in `testing`. Signing happens on a server of ours, so the key never is on
GitHub. A package whose version is there already is skipped, so a change needs a
new version. `WITHDRAWN` in [`update-repository.sh`](update-repository.sh) takes a version back.

A release is the package [kintsugios-release](https://github.com/kintsugios/release), which names every
package in its version. It is published in `testing` like the others and tested there. Then
`publish.sh stable <version>` copies exactly the packages it names to `stable`. It stops if one is missing,
if one depends on a version that the release lacks, or if `stable` has a newer release. `testing` keeps
the packages that its releases name, even when there are newer ones.

Packages over the 100 MB that a file here may have are in a source of their own, in the release `apt` of their
repository: [`release-source.sh`](release-source.sh) adds them there, signed with the same key. So far that is
[craft-apps](https://github.com/kintsugios/craft-apps).

This repository is a copy of the one that server uses. [`mirror.sh`](mirror.sh) makes it and replaces what is
private there, so its commits have names of their own.

## License

BSD-3-Clause. The packages have licenses of their own, in `/usr/share/doc/<package>/copyright`.
