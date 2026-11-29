#!/bin/zsh
# Battlefield 2 Complete Collection - Easy Setup for Mac (installer and in-place updater)
# https://github.com/dev2go265/bf2-easy-setup
#
# Run it once to install. Run it again any time to update in place:
#   1. it updates its own scripts from GitHub (git pull, or a download if git is not installed)
#   2. it checks the installed game against manifest/manifest.tsv (size + SHA-256 per file): the game
#      must be 1:1 the known-good game, so every listed file must match its hash exactly, and files that
#      are not part of the known-good game are moved out of the game folder
#   3. missing or changed files are restored from the payload; files that already match are left alone
#   4. it installs AIX 2.0 (co-op bots) the same way, sets the LAN co-op defaults and the launchers
# The game always lives in ONE place (~/Games/BF2-PrefixCX); a second copy is never made.
# Replaced and extra files are moved (not deleted) to ~/Games/BF2 Easy Setup removed files/.
# No CD key is stored in this project; setup asks each person for their own (optional).
#
# Options: --verify-only     only report, change nothing
#          --no-self-update  skip step 1
#          --payload DIR     use this Payload folder (default: Payload next to this script, then the last one used)
#          --quick-check     fast check for the play launcher (sizes, dates, extra files); exit 0 = clean, 3 = needs a full check
#          --play-update     run from the play launcher: no questions, no first install, does not wait for a key at the end
#          --no-aix          do not run the AIX 2.0 installers in this run

set -u
setopt extendedglob
zmodload -F zsh/stat b:zstat 2>/dev/null   # only zstat; keep the normal stat command
SCRIPT="${0:A}"
ROOT="${SCRIPT:h:h}"
REPO="dev2go265/bf2-easy-setup"; BRANCH="main"
MANIFEST="$ROOT/manifest/manifest.tsv"
ENGINE="$HOME/Applications/WineCX-24.0.7"
PREFIX="$HOME/Games/BF2-PrefixCX"
GAMEDIR="$PREFIX/drive_c/Program Files (x86)/EA Games/Battlefield 2"
PROFILES="$PREFIX/drive_c/users/crossover/Documents/Battlefield 2/Profiles"
HUBEXE="$PREFIX/drive_c/Program Files (x86)/BF2Hub Client/bf2hub.exe"
APP="$HOME/Library/Application Support/BF2 Easy Setup"   # local copy of these scripts + state, used by the play launchers
APPS="$APP/scripts"
STATE="$APP/state"
VERIFIED="$APP/verified.tsv"
REMOVED_ROOT="$HOME/Games/BF2 Easy Setup removed files"
LOG="${TMPDIR:-/tmp}/BF2-EasySetup.log"
VERIFY_ONLY=0; SELF_UPDATE=1; QUICK=0; PLAY=0; NOAIX=0; PAYLOAD_ARG=""
ARGS=("$@")
while (( $# )); do
  case "$1" in
    --verify-only) VERIFY_ONLY=1;; --no-self-update) SELF_UPDATE=0;;
    --quick-check) QUICK=1; SELF_UPDATE=0;; --play-update) PLAY=1;; --no-aix) NOAIX=1;;
    --payload) shift; PAYLOAD_ARG="${1:-}";;
  esac
  shift
done

say()  { (( QUICK )) && return; print -P "%B==>%b $*"; print -r -- "$(date +%H:%M:%S)  $*" >> "$LOG"; }
note() { (( QUICK )) && return; print -r -- "    $*"; print -r -- "$(date +%H:%M:%S)      $*" >> "$LOG"; }
fail() { print -P "%F{red}PROBLEM:%f $*"; print -r -- "FAILED: $*" >> "$LOG"; print "Log: $LOG"; (( ! PLAY )) && [ -t 0 ] && { print "Press any key to close."; read -k1; }; exit 1; }
copyclone() { cp -cR "$1" "$2" 2>/dev/null || ditto "$1" "$2"; }   # instant APFS clone when possible
state_get() { [[ -f "$STATE" ]] && sed -n "s/^$1=//p" "$STATE" | tail -1; }
root_commit() {
  if [[ -d "$ROOT/.git" ]] && xcode-select -p >/dev/null 2>&1; then git -C "$ROOT" rev-parse HEAD 2>/dev/null
  elif [[ -f "$ROOT/.commit" ]]; then cat "$ROOT/.commit"; fi
}

if (( ! QUICK )); then
  print "Battlefield 2 Complete Collection - Easy Setup for Mac (install and update)"
  print -r -- "-----------------------------------------------------------------------------"
  say "Started from $ROOT (version $(cat "$ROOT/manifest/VERSION" 2>/dev/null), commit $(root_commit | cut -c1-7))"
fi

# ------------------------------------------------------------ 1. self-update
if (( SELF_UPDATE )); then
  before=$(shasum -a 256 "$SCRIPT" | cut -d' ' -f1)
  if [[ -d "$ROOT/.git" ]] && xcode-select -p >/dev/null 2>&1; then
    say "Updating the installer scripts with git pull..."
    git -C "$ROOT" pull --ff-only 2>&1 | sed 's/^/    git: /' || true
  else
    say "Downloading the latest installer scripts from GitHub..."
    tmp=$(mktemp -d)
    sha=$(curl -fsS -m 15 -H 'Accept: application/vnd.github.sha' "https://api.github.com/repos/$REPO/commits/$BRANCH" 2>/dev/null)
    [[ "$sha" == [0-9a-f](#c40) ]] || sha=""
    if curl -fsSL -m 300 -o "$tmp/update.zip" "https://codeload.github.com/$REPO/zip/${sha:-refs/heads/$BRANCH}" \
       && ditto -x -k "$tmp/update.zip" "$tmp/x"; then
      src=$(print -l "$tmp"/x/*(/) | head -1)
      if rsync -a --exclude '/Payload' --exclude '/.git' "$src/" "$ROOT/"; then
        if [[ -n "$sha" ]]; then print -r -- "$sha" > "$ROOT/.commit"; else rm -f "$ROOT/.commit"; fi
        note "Scripts and manifest are up to date (commit ${sha:0:7})."
      fi
    else
      note "Could not download updates; continuing with the scripts already here."
    fi
    rm -rf -- "$tmp"
  fi
  after=$(shasum -a 256 "$SCRIPT" | cut -d' ' -f1)
  if [[ "$before" != "$after" ]]; then
    say "The installer itself was updated; restarting it with the new version."
    exec /bin/zsh "$SCRIPT" --no-self-update "${ARGS[@]}"
  fi
fi

[ -f "$MANIFEST" ] || fail "The manifest is missing ($MANIFEST). Download the project again from https://github.com/$REPO"

# Payload: --payload, else Payload next to the scripts, else the one recorded at the last successful run
if [[ -n "$PAYLOAD_ARG" ]]; then PAYLOAD="${PAYLOAD_ARG:A}"
elif [[ -d "$ROOT/Payload" ]]; then PAYLOAD="$ROOT/Payload"
else PAYLOAD="$(state_get payload)"; [[ -n "$PAYLOAD" ]] || PAYLOAD="$ROOT/Payload"; fi

# ------------------------------------------------------------ manifest
# Rows: component <TAB> source <TAB> size <TAB> sha256 <TAB> path.  Component "allow" rows list files the game
# itself writes while running (path is a pattern); they are not part of the known-good game and are left alone.
typeset -gA ACC SIZES SRC PRIM MANAGED REALP
typeset -ga ORDER BAD ALLOW
ALLOW=()
MANAGED=()
while IFS=$'\t' read -r comp src size sha p; do
  [[ -z "$comp" || "$comp" == \#* ]] && continue
  if [[ "$comp" == allow ]]; then ALLOW+=("${p:l}"); else MANAGED[${p:l}]=$comp; REALP[${p:l}]=$p; fi
done < "$MANIFEST"
AIX_PUBLISHED=0; grep -q $'^aix2\t' "$MANIFEST" && AIX_PUBLISHED=1
MANIFEST_SUM=$(shasum -a 256 "$MANIFEST" | cut -d' ' -f1)

check_component() {
  local want=$1 dir=$2 comp src size sha p n=0 ok=0 f len h
  ACC=(); SIZES=(); SRC=(); PRIM=(); ORDER=(); BAD=()
  while IFS=$'\t' read -r comp src size sha p; do
    [[ -z "$comp" || "$comp" == \#* || "$comp" != "$want" ]] && continue
    [[ -z "${ACC[$p]-}" ]] && ORDER+=("$p")
    ACC[$p]+=" ${sha:l}"; SIZES[$p]+=" $size "
    [[ -z "${SRC[$p]-}" ]] && { SRC[$p]=$src; PRIM[$p]=${sha:l}; }
  done < "$MANIFEST"
  for p in "${ORDER[@]}"; do
    (( n++ )); f="$dir/$p"
    if [[ ! -f "$f" ]]; then BAD+=("$p"); continue; fi
    len=$(stat -f %z "$f"); h=""
    [[ "${SIZES[$p]}" == *" $len "* ]] && h=$(shasum -a 256 "$f" | cut -d' ' -f1)
    if [[ -n "$h" && "${ACC[$p]}" == *" $h"* ]]; then (( ok++ )); else BAD+=("$p"); fi
  done
  say "$want: $n files checked, $ok match the known-good game, ${#BAD} missing or changed"
  local shown=0; for p in "${BAD[@]}"; do (( shown++ < 15 )) && note "$( [[ -f "$dir/$p" ]] && print changed || print missing ): $p"; done
  (( ${#BAD} > 15 )) && note "... and $(( ${#BAD} - 15 )) more"
}

# Files in the game folder that are not part of the known-good game (and not runtime files the game writes).
typeset -ga EXTRAS
find_extras() {
  local rel lrel pat skip
  EXTRAS=()
  [[ -d "$GAMEDIR" ]] || return
  while IFS= read -r -d '' rel; do
    rel=${rel#./}; lrel=${rel:l}
    [[ -n "${MANAGED[$lrel]-}" ]] && continue
    [[ "${lrel:t}" == .ds_store || "${lrel:t}" == ._* ]] && continue
    (( ! AIX_PUBLISHED )) && [[ "$lrel" == mods/aix2/* ]] && continue
    skip=0; for pat in "${ALLOW[@]}"; do [[ "$lrel" == ${~pat} ]] && { skip=1; break; }; done
    (( skip )) || EXTRAS+=("$rel")
  done < <(cd "$GAMEDIR" && find . -type f -print0)
}

# Moves a file out of the game folder into the removed-files folder (keeps its relative path). Never deletes.
REMOVED=""
move_out() {
  local rel=$1
  [[ -n "$REMOVED" ]] || REMOVED="$REMOVED_ROOT/$(date +%Y-%m-%d_%H%M%S)"
  mkdir -p "${${:-$REMOVED/$rel}:h}" && mv -f "$GAMEDIR/$rel" "$REMOVED/$rel"
}

# restore_from <folder> <install dir> <prefix to strip>  -> restores BAD files whose payload copy has the right hash
# Changed files are moved out first (kept). If more than 50 files changed at once they are simply overwritten,
# so the removed-files folder never turns into a second copy of the game.
restore_from() {
  local folder=$1 dir=$2 strip=$3 p rel s left=() nchanged=0 keep=1
  for p in "${BAD[@]}"; do [[ -e "$dir/$p" ]] && (( nchanged++ )); done
  (( nchanged > 50 )) && { keep=0; note "$nchanged changed files: overwriting them with the known-good files (not keeping the old ones)."; }
  for p in "${BAD[@]}"; do
    rel=${p#$strip}; s="$folder/$rel"
    if [[ -f "$s" && "$(shasum -a 256 "$s" | cut -d' ' -f1)" == "${PRIM[$p]}" ]]; then
      (( keep )) && [[ -e "$dir/$p" ]] && move_out "$p"
      mkdir -p "${${:-$dir/$p}:h}" && cp -f "$s" "$dir/$p" && note "restored $p"
    else left+=("$p"); fi
  done
  BAD=("${left[@]}")
}

# Records size and modification time of every checked file, so the play launcher can see changes in a second.
write_verified() {
  local lp f
  mkdir -p "$APP"
  {
    print -r -- "# manifest $MANIFEST_SUM"
    for lp in ${(k)MANAGED}; do
      [[ ${MANAGED[$lp]} == aix2 && ! -d "$GAMEDIR/mods/aix2" ]] && continue
      f="$GAMEDIR/${REALP[$lp]}"; zstat -H st -- "$f" 2>/dev/null || continue
      print -r -- "${REALP[$lp]}"$'\t'"${st[size]}"$'\t'"${st[mtime]}"
    done
  } > "$VERIFIED.tmp" && mv -f "$VERIFIED.tmp" "$VERIFIED"
}

# ------------------------------------------------------------ quick check (play launcher)
if (( QUICK )); then
  [[ -d "$GAMEDIR" ]] || { print "Battlefield 2 is not installed."; exit 4; }
  [[ -f "$VERIFIED" ]] || { print "The game has not been fully checked on this Mac yet."; exit 3; }
  [[ "$(head -1 "$VERIFIED")" == "# manifest $MANIFEST_SUM" ]] || { print "The file list changed since the last full check."; exit 3; }
  changed=0; typeset -A seen
  while IFS=$'\t' read -r lp s m; do
    [[ "$lp" == \#* ]] && continue
    seen[${lp:l}]=1
    if ! zstat -H st -- "$GAMEDIR/$lp" 2>/dev/null || [[ "${st[size]}" != "$s" || "${st[mtime]}" != "$m" ]]; then (( changed++ )); fi
  done < "$VERIFIED"
  for lp in ${(k)MANAGED}; do [[ -n "${seen[$lp]-}" ]] || (( changed++ )); done
  find_extras
  if (( changed || ${#EXTRAS} )); then
    print "Found $changed game file(s) that are missing or were changed, and ${#EXTRAS} file(s) that are not part of the known-good game."
    exit 3
  fi
  exit 0
fi

export DYLD_FALLBACK_LIBRARY_PATH="$ENGINE/deps" WINEPREFIX="$PREFIX" WINEDEBUG=-all MVK_CONFIG_LOG_LEVEL=0
export WINEDLLOVERRIDES="mscoree,mshtml=,winemenubuilder.exe=d"
WINE="$ENGINE/bin/wine"

# ------------------------------------------------------------ 2. first install (only if there is no install yet)
# The install is identified by its Wine prefix, never by individual game files, so a damaged or
# partly deleted game is repaired in place instead of being installed a second time.
if [[ ! -f "$PREFIX/system.reg" ]]; then
  (( VERIFY_ONLY )) && fail "Battlefield 2 is not installed yet. Run the installer without --verify-only to install it."
  (( PLAY )) && fail "Battlefield 2 is not installed on this Mac yet. Run 'Install Battlefield 2.command' from the Easy Setup folder."
  [[ -d "$PAYLOAD/game" && -f "$PAYLOAD/game/BF2.exe" ]] || fail "The game payload is missing: put the ready game folder at Payload/game (see README) and run this again."
  free_gb=$(df -g "$HOME" | awk 'NR==2{print $4}'); (( free_gb >= 8 )) || fail "Not enough free space: about 8 GB is needed (game and AIX 2.0), ${free_gb} GB is free."
  if [[ $(uname -m) == arm64 ]] && ! arch -x86_64 /usr/bin/true 2>/dev/null; then
    say "Installing Apple's Rosetta 2 (free, needed once; macOS may ask for your password)..."
    softwareupdate --install-rosetta --agree-to-license || fail "Rosetta 2 could not be installed."
  fi
  xattr -dr com.apple.quarantine "$ROOT" 2>/dev/null
  if [[ ! -x "$ENGINE/bin/wine" ]]; then
    [[ -f "$PAYLOAD/WineCX-24.0.7.tgz" ]] || fail "The Wine engine payload is missing: Payload/WineCX-24.0.7.tgz"
    say "Installing the Wine engine..."
    mkdir -p "$HOME/Applications" && tar -xzf "$PAYLOAD/WineCX-24.0.7.tgz" -C "$HOME/Applications" || fail "Could not unpack the Wine engine."
    xattr -dr com.apple.quarantine "$ENGINE" 2>/dev/null
  fi
  "$WINE" --version >/dev/null 2>&1 || fail "The Wine engine does not start on this Mac (needs macOS 13 or newer)."
  say "Creating the game's Windows drive (takes a minute)..."
  mkdir -p "${PREFIX:h}" || fail "Could not create ${PREFIX:h}."
  "$WINE" wineboot -i >/dev/null 2>&1; "$ENGINE/bin/wineserver" -w
  [[ -d "$PREFIX/drive_c/users/crossover" ]] || fail "Wine could not create its folder in $PREFIX."
  for l in "$PREFIX/drive_c/users/crossover"/*(N@); do rm "$l" && mkdir "$l"; done   # keep game data out of your Mac folders
  [[ -e "$GAMEDIR" ]] && fail "Refusing to copy the game over an existing folder: $GAMEDIR"
  say "Copying Battlefield 2 (about 3 GB)..."
  mkdir -p "${GAMEDIR:h}" && copyclone "$PAYLOAD/game" "$GAMEDIR" || fail "Could not copy the game files."
  rm -f "$GAMEDIR/PATCH.ERR"
  print ""
  print "Type YOUR OWN Battlefield 2 CD key (letters and numbers, dashes optional)."
  print "Single player and LAN work without it; press Enter to skip."
  key=""; read "key?CD key: "
  key=${${key//[^A-Za-z0-9]/}:u}
  if [[ -n "$key" && ${#key} -ne 20 ]]; then print "That is not 20 characters; skipping the key."; key=""; fi
  default_name=$(id -F 2>/dev/null | awk '{print $1}'); [[ -n "$default_name" ]] || default_name=$USER
  pname=""; read "pname?Player name for the game [$default_name]: "; pname=${pname:-$default_name}; pname=${pname//[^A-Za-z0-9_ -]/}
  say "Writing game settings..."
  K='HKLM\SOFTWARE\Electronic Arts\EA Games\Battlefield 2'
  r() { "$WINE" reg add "$@" /f >/dev/null 2>&1 || fail "Could not write a Wine registry setting."; }
  r "$K" /v InstallDir /t REG_SZ /d 'C:\Program Files (x86)\EA Games\Battlefield 2' /reg:32
  r "$K" /v Language /t REG_SZ /d English /reg:32
  r "$K" /v Locale /t REG_SZ /d en_US /reg:32
  r "$K" /v Version /t REG_SZ /d 1.50 /reg:32
  [[ -n "$key" ]] && r "$K\\ergc" /ve /t REG_SZ /d "$key" /reg:32
  key=""
  r 'HKCU\Software\Wine\Mac Driver' /v RetinaMode /t REG_SZ /d y
  r 'HKCU\Software\Wine\Explorer' /v Desktop /t REG_SZ /d Default
  "$ENGINE/bin/wineserver" -w
  mkdir -p "$PROFILES" && cp -R "$ROOT/mac/profile/"* "$PROFILES/" || fail "Could not create the game profile."
  perl -pi -e "s/__PLAYERNAME__/$pname/g" "$PROFILES/0001/Profile.con"
  say "First install finished."
else
  say "Using the existing install: $PREFIX"
  [[ -x "$ENGINE/bin/wine" ]] || { [[ -f "$PAYLOAD/WineCX-24.0.7.tgz" ]] && (( ! VERIFY_ONLY )) && say "Reinstalling the missing Wine engine..." && tar -xzf "$PAYLOAD/WineCX-24.0.7.tgz" -C "$HOME/Applications"; }
  if [[ ! -d "$GAMEDIR" ]] && (( ! VERIFY_ONLY )); then
    [[ -d "$PAYLOAD/game" ]] || fail "The whole game folder is missing and the payload folder is not available: $PAYLOAD/game"
    say "The game folder is missing from the install; putting it back in the same place..."
    mkdir -p "${GAMEDIR:h}" && copyclone "$PAYLOAD/game" "$GAMEDIR" && rm -f "$GAMEDIR/PATCH.ERR"
  fi
fi

# ------------------------------------------------------------ 3. check and repair game files in place
check_component bf2 "$GAMEDIR"
if (( ${#BAD} )) && (( ! VERIFY_ONLY )); then
  [[ -d "$PAYLOAD/game" ]] || fail "${#BAD} game files need restoring but the payload is not available: $PAYLOAD/game (plug in the drive with the Easy Setup folder, or run its installer)."
  say "Restoring missing or changed game files from the known-good game ($PAYLOAD/game)..."
  restore_from "$PAYLOAD/game" "$GAMEDIR" ""
  (( ${#BAD} )) && fail "${#BAD} files could not be restored because the payload copy is missing or different. First one: ${BAD[1]}"
  check_component bf2 "$GAMEDIR"
fi
BF2BAD=${#BAD}

# BF2Hub (online play) is not used: this setup is LAN only, and BF2Hub patches BF2.exe, which would make
# the game differ from the known-good game. If its client is installed and patches the game again, the
# next check restores the known-good files (and moves BF2Hub's two DLLs out of the game folder).
[[ -f "$HUBEXE" ]] && note "BF2Hub client is installed in the prefix but not used (LAN only); the game files are kept 1:1 with the known-good game."

# ------------------------------------------------------------ 4. AIX 2.0 co-op bot mod (mods/aix2)
# Payload, either form:
#   Payload/aix2/   a copy of the known-good mods/aix2 folder (fast, and the only form that also carries the 1.5 hotfix)
#   Payload/AIX_2.0_CORE_MOD.exe + Payload/AIX_2.0_CORE_MAPS.exe   the two official installers (core mod first, then maps)
AIXDIR="$GAMEDIR/mods/aix2"
AIXCORE=$(print -l "$PAYLOAD"/(#i)aix_2.0_core_mod.exe(N) | head -1)
AIXMAPS=$(print -l "$PAYLOAD"/(#i)aix_2.0_core_maps.exe(N) | head -1)
# ModDB's published MD5 hashes of the official installers; anything else is never run.
AIXCORE_MD5=d6ccbdd5996bf7eb1967e738c48e58d1 AIXMAPS_MD5=505c285ae24de5778eb310f43cd47e64
run_aix_installers() {
  [[ -n "$AIXCORE" && -n "$AIXMAPS" ]] || return 1
  (( PLAY || NOAIX )) && return 1
  say "Checking the AIX 2.0 installers against ModDB's published MD5 hashes..."
  [[ "$(md5 -q "$AIXCORE")" == $AIXCORE_MD5 ]] || { note "$AIXCORE is not the official file (MD5 differs); not running it."; return 1; }
  [[ "$(md5 -q "$AIXMAPS")" == $AIXMAPS_MD5 ]] || { note "$AIXMAPS is not the official file (MD5 differs); not running it."; return 1; }
  say "Running the official AIX 2.0 installers under Wine (core mod, then maps)."
  print "    Each one opens a setup window: click through it and keep the Battlefield 2 folder it suggests"
  print "    (C:\\Program Files (x86)\\EA Games\\Battlefield 2)."
  ( cd "${AIXCORE:h}" && "$WINE" "$AIXCORE" >/dev/null 2>&1 ); "$ENGINE/bin/wineserver" -w
  ( cd "${AIXMAPS:h}" && "$WINE" "$AIXMAPS" >/dev/null 2>&1 ); "$ENGINE/bin/wineserver" -w
  [[ -d "$AIXDIR" ]]
}
if (( AIX_PUBLISHED )); then
  check_component aix2 "$GAMEDIR"
  if (( ${#BAD} )) && (( ! VERIFY_ONLY )); then
    [[ -d "$PAYLOAD/aix2" ]] && { say "Restoring AIX 2.0 files from $PAYLOAD/aix2..."; restore_from "$PAYLOAD/aix2" "$GAMEDIR" "mods/aix2/"; }
    if (( ${#BAD} )) && run_aix_installers; then check_component aix2 "$GAMEDIR"; fi
    (( ${#BAD} )) && fail "AIX 2.0: ${#BAD} files are missing or changed and could not be restored (first: ${BAD[1]}). Put the AIX 2.0 payload (Payload/aix2) in place and run this again."
    check_component aix2 "$GAMEDIR"
  fi
elif [[ -d "$PAYLOAD/aix2" || -n "$AIXCORE" ]]; then
  note "AIX 2.0 is in the payload but its file list is not published in the manifest yet (see README)."
  if [[ ! -d "$AIXDIR" ]] && (( ! VERIFY_ONLY )); then
    if [[ -d "$PAYLOAD/aix2" ]]; then mkdir -p "$GAMEDIR/mods" && copyclone "$PAYLOAD/aix2" "$AIXDIR" && note "Copied AIX 2.0 from Payload/aix2."
    else run_aix_installers || note "AIX 2.0 is not installed."; fi
  fi
fi
AIXBAD=0; (( AIX_PUBLISHED )) && AIXBAD=${#BAD}

# ------------------------------------------------------------ 5. 1:1: move out files that are not part of the known-good game
find_extras
if (( ${#EXTRAS} )); then
  if (( VERIFY_ONLY )); then
    say "${#EXTRAS} file(s) in the game folder are not part of the known-good game (not moved: --verify-only):"
    for e in "${EXTRAS[@]:0:15}"; do note "extra: $e"; done
  else
    say "Moving ${#EXTRAS} file(s) that are not part of the known-good game out of the game folder:"
    for e in "${EXTRAS[@]}"; do move_out "$e" && note "moved out: $e"; done
    find_extras
  fi
fi
[[ -n "$REMOVED" ]] && say "Replaced and extra files were moved (not deleted) to: $REMOVED"

# ------------------------------------------------------------ 6. LAN co-op defaults (bots fill both teams when you host)
COOP="$ROOT/lan/coop-defaults.con"
if [[ -f "$COOP" ]] && (( ! VERIFY_ONLY )); then
  n=0
  for f in "$PROFILES"/*/ServerSettings.con(N); do
    perl -e 'my ($d,$f)=@ARGV; my (%v,@k);
      open D,"<",$d or die; while(<D>){ s/\r?\n$//; next if /^rem\b/i || !/^(\S+)\s+(.*)$/; $v{$1}=$2; push @k,$1 } close D;
      open F,"<",$f or die; my @l=<F>; close F; my %s; my $old=join("",@l);
      for (@l){ if (/^(\S+)\s/ && exists $v{$1}) { $_="$1 $v{$1}\r\n"; $s{$1}=1 } }
      for my $k (@k){ push @l,"$k $v{$k}\r\n" unless $s{$k} }
      my $new=join("",@l); if ($new ne $old) { open F,">",$f or die; print F $new; close F }' "$COOP" "$f" && (( n++ ))
  done
  say "LAN co-op defaults applied to $n game profile(s): $(grep -h -o -E 'setMaxPlayers [0-9]+|setCoopBotCount [0-9]+' "$COOP" | tr '\n' ' ')"
fi

# ------------------------------------------------------------ 7. 1:1 result, local updater copy, launchers
TOTAL=${#MANAGED}; (( AIX_PUBLISHED )) || TOTAL=$(grep -c $'^bf2\t' "$MANIFEST")
print ""
if (( BF2BAD == 0 && AIXBAD == 0 && ${#EXTRAS} == 0 )); then
  say "1:1 CHECK PASSED: all $TOTAL files match the known-good game (SHA-256), no extra files."
  OK=1
else
  print -P "%F{red}1:1 CHECK FAILED:%f $BF2BAD game file(s) and $AIXBAD AIX file(s) differ, ${#EXTRAS} extra file(s)."
  OK=0
fi

if (( ! VERIFY_ONLY )) && (( OK )); then
  write_verified
  if [[ "$ROOT" != "$APPS" ]]; then
    mkdir -p "$APPS" && rsync -a --exclude '/Payload' --exclude '/.git' "$ROOT/" "$APPS/" && root_commit > "$APPS/.commit"
  fi
  pl="$(state_get payload)"; [[ -d "$PAYLOAD" && "$PAYLOAD" != "$APPS"/* ]] && pl="$PAYLOAD"
  { print "commit=$(cd "$APPS" 2>/dev/null && cat .commit 2>/dev/null)"; print "version=$(cat "$APPS/manifest/VERSION" 2>/dev/null)"
    print "payload=$pl"; print "verified=$(date '+%Y-%m-%d %H:%M:%S')"; } > "$STATE.tmp" && mv -f "$STATE.tmp" "$STATE"
  mkdir -p "$HOME/Games"
  for l in "Play Battlefield 2.command" "Play Battlefield 2 AIX Co-op.command"; do
    [[ "$l" == *AIX* && ! -d "$AIXDIR" ]] && continue
    if ! cmp -s "$APPS/mac/$l" "$HOME/Games/$l"; then
      cp "$APPS/mac/$l" "$HOME/Games/.$l.tmp" && chmod +x "$HOME/Games/.$l.tmp" && mv -f "$HOME/Games/.$l.tmp" "$HOME/Games/$l" && say "Launcher ready: ~/Games/$l"
    fi
  done
fi

(( OK )) || fail "The game is not 1:1 with the known-good game yet. See the lines above; run this again after fixing the payload."
(( PLAY )) || {
  print "To play: Finder > Home > Games > double-click 'Play Battlefield 2 AIX Co-op.command' (or 'Play Battlefield 2.command')."
  print "Both check GitHub for updates every time you start them. Run this installer again any time; it never makes a second copy."
}
print "Log: $LOG"
exit 0
