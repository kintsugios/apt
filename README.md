# apt

The apt repository of KintsugiOS: <https://kintsugios.github.io/apt>, for amd64.

| Suite | For |
|---|---|
| `testing` | every finished build |
| `stable` | nothing yet |

## Add it

```sh
sudo curl -fsSLo /usr/share/keyrings/kintsugios-archive-keyring.gpg https://kintsugios.github.io/apt/kintsugios-archive-keyring.gpg
sudo tee /etc/apt/sources.list.d/kintsugios.sources <<END
Types: deb
URIs: https://kintsugios.github.io/apt
Suites: testing
Components: main
Architectures: amd64
Signed-By: /usr/share/keyrings/kintsugios-archive-keyring.gpg
END
sudo apt update
```

The packages are for KintsugiOS 27 (Linux Mint 27, Ubuntu 26.04). Fingerprint of the key:
`4456FDE2BC236857A12FF9403453F83349DC3D79`

## How it works

[`publish.sh`](publish.sh) adds the packages of a directory, keeps the two newest versions of each,
signs the lists and replaces the branch `gh-pages`, which GitHub Pages serves. The builds of the
package repositories call it. A package whose version is there already is skipped, so a change needs a
new version. `WITHDRAWN` in [`update-repository.sh`](update-repository.sh) takes a version back.

The repositories here are copies. [`mirror.sh`](mirror.sh) makes them from the ones we work in and replaces
what is private there, so their commits have names of their own.

## License

BSD-3-Clause. The packages have licenses of their own, in `/usr/share/doc/<package>/copyright`.
