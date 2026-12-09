#!/bin/sh
# version.sh RELEASE ARCHIVE: prints the module Version of the compiler (version.ml, the version that
# lamac -v prints). dune runs it in _build/default/src, with the version of the package (RELEASE, as
# in dune-project) and the file ARCHIVE (archive-commit.txt). The version names
# - in a clone of the git repository of Lama: the branch, the commit and its date;
# - in a source archive made by git archive (a download of the source from GitHub is one): the
#   release, the commit and its date, which git archive writes into ARCHIVE (see .gitattributes);
# - otherwise: the release, and that the commit is unknown.
# The build needs no git: without it, or outside a clone, the version comes from ARCHIVE.

release=$1
archive=$(cat "$2")

# The source tree has to be the top of the repository: an archive unpacked in a directory of another
# repository does not take its commit
if [ "$(git rev-parse --show-prefix 2>/dev/null)" = _build/default/src/ ] &&
  branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null) &&
  commit=$(git rev-parse --short HEAD 2>/dev/null) &&
  date=$(git show --no-patch --no-notes --pretty=%cd HEAD 2>/dev/null); then
  version="$branch, $commit, $date"
else
  case $archive in
  *'$Format:'*) version="$release, unknown commit" ;;
  *) version="$release, $archive" ;;
  esac
fi

# an OCaml string literal
printf 'let version = "Version %s"\n' "$(printf '%s' "$version" | sed 's/[\\"]/\\&/g')"
