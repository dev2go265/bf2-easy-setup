#!/bin/zsh
# Publishes AIX 2.0 as part of the known-good game, once, from a clean install made by the official installers.
#   1. every file in the game folder that is not part of the base game (mods/aix2 and anything the AIX installers
#      put elsewhere) becomes an "aix2" row in manifest/manifest.tsv (size + SHA-256)
#   2. the known-good AIX files are copied to <payload>/aix2 for each payload folder given (instant APFS clone on
#      the same drive), so every other machine is restored 1:1 from them without running the installers
#   3. manifest/VERSION is bumped; with --push the change is committed and pushed, and every machine picks it up
#      the next time someone starts the game
# Usage: tools/publish-aix.sh [--push] [--game DIR] PAYLOAD_DIR...
set -eu
setopt extendedglob
HERE="${0:A:h:h}"
M="$HERE/manifest/manifest.tsv"
GAME="$HOME/Games/BF2-PrefixCX/drive_c/Program Files (x86)/EA Games/Battlefield 2"
PUSH=0; PAYLOADS=()
while (( $# )); do case "$1" in --push) PUSH=1;; --game) shift; GAME="$1";; *) PAYLOADS+=("${1:A}");; esac; shift; done
[[ -d "$GAME/mods/aix2" ]] || { print -u2 "AIX 2.0 is not installed in: $GAME"; exit 1; }

typeset -A BASE; typeset -a ALLOW
while IFS=$'\t' read -r c s z h p; do
  [[ -z "$c" || "$c" == \#* ]] && continue
  [[ "$c" == bf2 ]] && BASE[${p:l}]=1
  [[ "$c" == allow ]] && ALLOW+=("${p:l}")
done < "$M"

rows=$(mktemp); n=0
cd "$GAME"
find . -type f ! -name '.DS_Store' ! -name '._*' | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r f; do
  l=${f:l}; [[ -n "${BASE[$l]-}" ]] && continue
  skip=0; for pat in "${ALLOW[@]}"; do [[ "$l" == ${~pat} ]] && skip=1; done; (( skip )) && continue
  printf 'aix2\taix2\t%s\t%s\t%s\n' "$(stat -f %z "$f")" "$(shasum -a 256 "$f" | cut -d' ' -f1)" "$f" >> "$rows"
done
n=$(wc -l < "$rows" | tr -d ' ')
outside=$(grep -v -c $'\tmods/aix2/' "$rows" || true)
print "AIX 2.0: $n files ($outside outside mods/aix2)."
(( n > 0 )) || { print -u2 "No AIX files found."; exit 1; }

# Replace any earlier aix2 rows with the new list.
grep -v $'^aix2\t' "$M" > "$M.new"; cat "$rows" >> "$M.new"; mv "$M.new" "$M"; rm -f "$rows"

# Known-good copies in each payload (paths under mods/aix2 relative to it, anything else relative to the game folder).
for pl in "${PAYLOADS[@]}"; do
  [[ -d "$pl" ]] || { print -u2 "Not a folder: $pl"; continue; }
  [[ -e "$pl/aix2" ]] && { print "Keeping the existing $pl/aix2 (remove it first to replace it)."; continue; }
  mkdir -p "$pl/aix2"
  grep $'^aix2\t' "$M" | cut -f5 | while IFS= read -r p; do
    rel=${p#mods/aix2/}; mkdir -p "${${:-$pl/aix2/$rel}:h}"; cp -c "$GAME/$p" "$pl/aix2/$rel" 2>/dev/null || cp "$GAME/$p" "$pl/aix2/$rel"
  done
  print "Known-good AIX 2.0 copy: $pl/aix2"
done

v="$(date +%Y.%m.%d)"; old="$(cat "$HERE/manifest/VERSION")"; i=1
[[ "$old" == $v.(#b)(<->) ]] && i=$(( match[1] + 1 ))
print "$v.$i" > "$HERE/manifest/VERSION"
print "Manifest version: $v.$i"
if (( PUSH )); then
  git -C "$HERE" add manifest/manifest.tsv manifest/VERSION
  git -C "$HERE" commit -m "Publish the AIX 2.0 file list ($n files) as part of the known-good game"
  git -C "$HERE" push
fi
