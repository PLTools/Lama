#!/bin/sh
# installation.sh <Lama.install> <dir>: writes on the standard output an archive of an installation,
# as dune install makes it: the files that <Lama.install> lists, as they are in <dir> (where dune has
# them, _build/install/default), with their paths under the prefix (bin/lamac, share/Lama/x64/...)
sed -n 's|^ *"_build/install/default/\([^"]*\)".*|\1|p' "$1" | (cd "$2" && tar -chf - -T -)
