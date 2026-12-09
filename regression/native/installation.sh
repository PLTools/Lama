#!/bin/sh
# installation.sh <Lama.install> <prefix>: installs Lama into <prefix> as dune install does: copies
# there the files that <Lama.install> lists, with their paths under the prefix (bin/lamac,
# share/Lama/x64/...). It takes them from the installation that dune makes in the build for a test
# that depends on (package Lama): the lamac in PATH is its bin/lamac
lamac=$(command -v lamac) || { echo "installation.sh: no lamac in PATH" >&2; exit 1; }
mkdir -p "$2" &&
  sed -n 's|^ *"_build/install/default/\([^"]*\)".*|\1|p' "$1" |
  (cd "${lamac%/bin/lamac}" && tar -chf - -T -) |
  tar -xf - -C "$2"
