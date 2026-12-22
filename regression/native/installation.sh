#!/bin/sh
# installation.sh <Lama.install> <prefix>: installs Lama into <prefix> as dune install does: copies
# there the files that <Lama.install> lists, with their paths under the prefix (bin/lamac,
# share/Lama/x64/...). It takes them from the installation that dune makes in the build for a test
# that depends on (package Lama): the lamac in PATH is its bin/lamac.
# The archive goes through a file, not a pipe: the tar of macOS stops reading at the end of the
# archive, before the padding that the writing tar adds, which then fails with "Write error" when
# the reader is gone first
lamac=$(command -v lamac) || { echo "installation.sh: no lamac in PATH" >&2; exit 1; }
mkdir -p "$2" &&
  sed -n 's|^ *"_build/install/default/\([^"]*\)".*|\1|p' "$1" |
  (cd "${lamac%/bin/lamac}" && tar -chf - -T -) > "$2.tar" &&
  tar -xf "$2.tar" -C "$2" &&
  rm -f "$2.tar"
