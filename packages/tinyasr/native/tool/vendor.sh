#!/bin/sh
# Copies the library's sources into native/third_party/tinyasr, unchanged, from
# the commit named below. Run it from the package directory after a change to
# the commit; with --check it changes nothing and fails when the copy is not
# that commit.
#
# The sources are in this package and not a cargo git dependency, because the
# repository keeps over a gigabyte of model files and cargo clones all of it.
# The fetch here takes the blobs of the named folders and nothing else.
set -eu

REPOSITORY=https://github.com/itsezlife/tinyasr
# Branch `patched`: upstream's tip and our fixes, a commit each.
COMMIT=f6030619c5021d4b528ad9b0da6291f7274e62f3

copy=$PWD/native/third_party/tinyasr
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git -c init.defaultBranch=main init -q "$work/git"
cd "$work/git"
# The copy is byte for byte, on a Windows checkout too.
git config core.autocrlf false
git remote add origin "$REPOSITORY"
git config remote.origin.promisor true
git config remote.origin.partialclonefilter blob:none
git sparse-checkout set --no-cone /src/ /include/ /Cargo.toml /LICENSE
git fetch -q --depth 1 --filter=blob:none origin "$COMMIT"
git checkout -q FETCH_HEAD
test "$(git rev-parse HEAD)" = "$COMMIT"

mkdir "$work/tinyasr"
cp -R src include Cargo.toml LICENSE "$work/tinyasr/"
printf '%s\n%s\n' "$REPOSITORY" "$COMMIT" > "$work/tinyasr/COMMIT"

if [ "${1:-}" = --check ]; then
  # What cargo leaves there when the library's tests run is no source.
  diff -r -x Cargo.lock -x target "$work/tinyasr" "$copy"
  echo "native/third_party/tinyasr is $COMMIT"
else
  rm -rf "$copy"
  mkdir -p "$(dirname "$copy")"
  cp -R "$work/tinyasr" "$copy"
  echo "copied $COMMIT to native/third_party/tinyasr"
fi
