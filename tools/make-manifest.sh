#!/bin/zsh
# Prints manifest rows (tab separated) for every file in a reference folder.
# Usage: tools/make-manifest.sh <component> <source> <reference folder> [path prefix]
# Example, to publish the AIX 2.0 file list from a clean AIX 2.0 install:
#   tools/make-manifest.sh aix2 aix2 "/path/to/Battlefield 2/mods/aix2" "mods/aix2/" >> manifest/manifest.tsv
set -eu
comp=$1 src=$2 ref=${3%/} prefix=${4:-}
[[ -d "$ref" ]] || { print -u2 "No such folder: $ref"; exit 1; }
cd "$ref"
find . -type f ! -name '.DS_Store' ! -name '._*' ! -name 'PATCH.ERR' | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r f; do
  printf '%s\t%s\t%s\t%s\t%s%s\n' "$comp" "$src" "$(stat -f %z "$f")" "$(shasum -a 256 "$f" | cut -d' ' -f1)" "$prefix" "$f"
done
