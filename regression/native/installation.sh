#!/bin/sh
# installation.sh <Lama.install> <dir> <prefix>: installs Lama into <prefix> as dune install does:
# copies there the files that <Lama.install> lists, as they are in <dir> (where dune has them,
# _build/install/default), with their paths under the prefix (bin/lamac, share/Lama/x64/...)
mkdir -p "$3" &&
  sed -n 's|^ *"_build/install/default/\([^"]*\)".*|\1|p' "$1" | (cd "$2" && tar -chf - -T -) |
  tar -xf - -C "$3"
