#!/bin/bash
# Copies one branch to https://github.com/kintsugios with a rewritten history:
# what is private in our own repositories is replaced, see rewrite-history.py, and
# .gitea is left out of every commit. Commits that only change .gitea are missing there.
#
# Usage: mirror.sh <checkout with the whole history> <branch> <repository>
#   MIRROR_KEY    SSH key that may write to the repository, as base64 in one line
#   MIRROR_RULES  what is replaced by what, the same way
# In one line because Gitea masks a secret in the log only then.
#   MIRROR_REMOTE  optional: another repository, for tests
#   MIRROR_REPLACE  optional: true replaces a history that differs, for changed rules
set -euo pipefail

SOURCE=$1
BRANCH=$2
REMOTE=${MIRROR_REMOTE:-git@github.com:kintsugios/$3.git}
HERE=$(cd "$(dirname "$0")" && pwd)
: "${MIRROR_RULES:?}"
MIRROR_RULES=$(base64 -d <<<"${MIRROR_RULES}")
export MIRROR_RULES

umask 077
dir=$(mktemp -d)
trap 'rm -rf "${dir}"' EXIT
base64 -d <<<"${MIRROR_KEY:-}" >"${dir}/key"
echo 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' >"${dir}/hosts"
export GIT_SSH_COMMAND="ssh -i ${dir}/key -o IdentitiesOnly=yes -o UserKnownHostsFile=${dir}/hosts"

git init -q --bare "${dir}/copy"
git -C "${SOURCE}" fast-export --reencode=no "refs/heads/${BRANCH}" -- . ":(exclude).gitea" \
  | python3 "${HERE}/rewrite-history.py" \
  | git -C "${dir}/copy" fast-import --quiet
if [ -n "$(git -C "${dir}/copy" log --format=%h "refs/heads/${BRANCH}" -- .gitea)" ]; then
  echo >&2 ".gitea would get out, nothing is pushed"
  exit 1
fi
force=()
if [ "${MIRROR_REPLACE:-}" = true ]; then force=(--force); fi
git -C "${dir}/copy" push "${force[@]}" "${REMOTE}" "refs/heads/${BRANCH}:refs/heads/${BRANCH}"
