#!/usr/bin/env bash
# A throwaway repository for the test workflow, with a bare origin so the
# action's changed-files mode really fetches a base it lacks.
#
#   test/fixture.sh init ROOT HK_VERSION   create ROOT/origin.git and ROOT/seed
#   test/fixture.sh commit ROOT FILE TEXT  commit FILE in ROOT/seed, push, print the SHA
#   test/fixture.sh clone ROOT DIR SHA     shallow-clone SHA into DIR (depth 1)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)

git_() {
  git -c user.name=hk-action-test -c user.email=hk-action-test@example.invalid \
    -c init.defaultBranch=main -c commit.gpgsign=false "$@"
}

case "${1:-}" in
  init)
    root=$2 version=$3
    mkdir -p "$root"
    git_ init --quiet --bare "$root/origin.git"
    # Let a clone fetch a single commit by SHA, as GitHub allows.
    git -C "$root/origin.git" config uploadpack.allowAnySHA1InWant true
    git_ init --quiet "$root/seed"
    sed "s/@HK_VERSION@/$version/g" "$here/fixture/hk.pkl.in" >"$root/seed/hk.pkl"
    printf 'all good\n' >"$root/seed/clean.txt"
    git_ -C "$root/seed" add hk.pkl clean.txt
    git_ -C "$root/seed" commit --quiet -m "clean"
    git_ -C "$root/seed" remote add origin "$root/origin.git"
    git_ -C "$root/seed" push --quiet origin HEAD:main
    git_ -C "$root/seed" rev-parse HEAD
    ;;
  commit)
    root=$2 file=$3 text=$4
    printf '%s\n' "$text" >"$root/seed/$file"
    git_ -C "$root/seed" add "$file"
    git_ -C "$root/seed" commit --quiet -m "edit $file"
    git_ -C "$root/seed" push --quiet origin HEAD:main
    git_ -C "$root/seed" rev-parse HEAD
    ;;
  clone)
    root=$2 dir=$3 sha=$4
    git_ init --quiet "$dir"
    git_ -C "$dir" remote add origin "$root/origin.git"
    git_ -C "$dir" fetch --quiet --depth=1 origin "$sha"
    git_ -C "$dir" checkout --quiet --detach FETCH_HEAD
    ;;
  *)
    echo "usage: $0 init|commit|clone ..." >&2
    exit 2
    ;;
esac
