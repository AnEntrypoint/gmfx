#!/bin/sh
set -e
cd "$(dirname "$0")/.."
SRC=${1:?the edge.js source tree}
for patch in native/edgejs/patches/*.patch; do
  if (cd "$SRC" && patch -p1 -R --dry-run -s < "$OLDPWD/$patch" > /dev/null 2>&1); then
    echo "already applied: $patch"
  else
    (cd "$SRC" && patch -p1 -s < "$OLDPWD/$patch")
    echo "applied: $patch"
  fi
done
