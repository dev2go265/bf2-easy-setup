#!/bin/zsh
# Battlefield 2 Complete Collection - Easy Setup for Mac (installer and in-place updater)
# https://github.com/dev2go265/bf2-easy-setup
#
# Run it once to install. Run it again any time to update in place:
#   1. it updates its own scripts from GitHub (git pull, or a download if git is not installed)
#   2. it checks the installed game against manifest/manifest.tsv (size + SHA-256 per file)
#   3. missing or changed files are restored from Payload/game, files new in the manifest are added,
#      files that already match are left alone
#   4. it installs the BF2Hub client (online play) into the game's Wine prefix if it is missing
# The game always lives in ONE place (~/Games/BF2-PrefixCX); a second copy is never made.
# No CD key is stored in this project; setup asks each person for their own (optional).
#
# Options: --verify-only     only report, change nothing
#          --no-self-update  skip step 1

set -u
setopt extendedglob
SCRIPT="${0:A}"
ROOT="${SCRIPT:h:h}"
REPO="dev2go265/bf2-easy-setup"; BRANCH="main"
PAYLOAD="$ROOT/Payload"
MANIFEST="$ROOT/manifest/manifest.tsv"
ENGINE="$HOME/Applications/WineCX-24.0.7"
PREFIX="$HOME/Games/BF2-PrefixCX"
GAMEDIR="$PREFIX/drive_c/Program Files (x86)/EA Games/Battlefield 2"
PROFILES="$PREFIX/drive_c/users/crossover/Documents/Battlefield 2/Profiles"
HUBEXE="$PREFIX/drive_c/Program Files (x86)/BF2Hub Client/bf2hub.exe"
LAUNCHER="$HOME/Games/Play Battlefield 2.command"
LOG="${TMPDIR:-/tmp}/BF2-EasySetup.log"
VERIFY_ONLY=0; SELF_UPDATE=1
for a in "$@"; do case "$a" in --verify-only) VERIFY_ONLY=1;; --no-self-update) SELF_UPDATE=0;; esac; done

say()  { print -P "%B==>%b $*"; print -r -- "$(date +%H:%M:%S)  $*" >> "$LOG"; }
note() { print -r -- "    $*"; print -r -- "$(date +%H:%M:%S)      $*" >> "$LOG"; }
fail() { print -P "%F{red}PROBLEM:%f $*"; print -r -- "FAILED: $*" >> "$LOG"; print "Log: $LOG"; [ -t 0 ] && { print "Press any key to close."; read -k1; }; exit 1; }
copyclone() { cp -cR "$1" "$2" 2>/dev/null || ditto "$1" "$2"; }   # instant APFS clone when possible

print "Battlefield 2 Complete Collection - Easy Setup for Mac (install and update)"
print "-----------------------------------------------------------------------------"
say "Started from $ROOT (manifest version $(cat "$ROOT/manifest/VERSION" 2>/dev/null))"

# ------------------------------------------------------------ 1. self-update
if (( SELF_UPDATE )); then
  before=$(shasum -a 256 "$SCRIPT" | cut -d' ' -f1)
  if [ -d "$ROOT/.git" ] && xcode-select -p >/dev/null 2>&1; then
    say "Updating the installer scripts with git pull..."
    git -C "$ROOT" pull --ff-only 2>&1 | sed 's/^/    git: /' || true
  else
    say "Downloading the latest installer scripts from GitHub..."
    tmp=$(mktemp -d)
    if curl -fsSL -o "$tmp/update.zip" "https://codeload.github.com/$REPO/zip/refs/heads/$BRANCH" \
       && ditto -x -k "$tmp/update.zip" "$tmp/x"; then
      src=$(print -l "$tmp"/x/*(/) | head -1)
      rsync -a --exclude 'Payload/' "$src/" "$ROOT/" && note "Scripts and manifest are up to date."
    else
      note "Could not download updates; continuing with the scripts already here."
    fi
    rm -rf -- "$tmp"
  fi
  after=$(shasum -a 256 "$SCRIPT" | cut -d' ' -f1)
  if [[ "$before" != "$after" ]]; then
    say "The installer itself was updated; restarting it with the new version."
    exec /bin/zsh "$SCRIPT" --no-self-update "$@"
  fi
fi

[ -f "$MANIFEST" ] || fail "The manifest is missing ($MANIFEST). Download the project again from https://github.com/$REPO"

# ------------------------------------------------------------ manifest check
# check_component <component> <install dir>  -> fills BAD (paths) and PRIM/SRC lookups
typeset -gA ACC SIZES SRC PRIM HUB
typeset -ga ORDER BAD
check_component() {
  local want=$1 dir=$2 comp src size sha p n=0 ok=0 hub=0 f len h
  ACC=(); SIZES=(); SRC=(); PRIM=(); HUB=(); ORDER=(); BAD=()
  while IFS=$'\t' read -r comp src size sha p; do
    [[ -z "$comp" || "$comp" == \#* || "$comp" != "$want" ]] && continue
    [[ -z "${ACC[$p]-}" ]] && ORDER+=("$p")
    ACC[$p]+=" ${sha:l}"; SIZES[$p]+=" $size "
    if [[ "$src" == bf2hub ]]; then HUB[$p]=1
    elif [[ -z "${SRC[$p]-}" ]]; then SRC[$p]=$src; PRIM[$p]=${sha:l}; fi
  done < "$MANIFEST"
  for p in "${ORDER[@]}"; do
    (( n++ )); f="$dir/$p"
    if [[ ! -f "$f" ]]; then BAD+=("$p"); continue; fi
    len=$(stat -f %z "$f"); h=""
    [[ "${SIZES[$p]}" == *" $len "* ]] && h=$(shasum -a 256 "$f" | cut -d' ' -f1)
    if [[ -n "$h" && "${ACC[$p]}" == *" $h"* ]]; then (( ok++ ))
    elif [[ -n "${HUB[$p]-}" && -f "$f.patchlog.bf2hub" ]]; then (( hub++ ))
    else BAD+=("$p"); fi
  done
  say "$want: $n files checked, $ok OK, ${#BAD} missing or changed$( (( hub )) && print -n ", $hub patched by BF2Hub (kept)")"
  local shown=0; for p in "${BAD[@]}"; do (( shown++ < 15 )) && note "$( [[ -f "$dir/$p" ]] && print changed || print missing ): $p"; done
  (( ${#BAD} > 15 )) && note "... and $(( ${#BAD} - 15 )) more"
}
# restore_from <folder> <install dir> <prefix to strip>  -> restores BAD files whose payload copy has the right hash
restore_from() {
  local folder=$1 dir=$2 strip=$3 p rel s left=()
  for p in "${BAD[@]}"; do
    rel=${p#$strip}; s="$folder/$rel"
    if [[ -f "$s" && "$(shasum -a 256 "$s" | cut -d' ' -f1)" == "${PRIM[$p]}" ]]; then
      mkdir -p "${${:-$dir/$p}:h}" && cp -f "$s" "$dir/$p" && note "restored $p"
    else left+=("$p"); fi
  done
  BAD=("${left[@]}")
}

export DYLD_FALLBACK_LIBRARY_PATH="$ENGINE/deps" WINEPREFIX="$PREFIX" WINEDEBUG=-all MVK_CONFIG_LOG_LEVEL=0
export WINEDLLOVERRIDES="mscoree,mshtml=,winemenubuilder.exe=d"
WINE="$ENGINE/bin/wine"

# ------------------------------------------------------------ 2. first install (only if there is no install yet)
# The install is identified by its Wine prefix, never by individual game files, so a damaged or
# partly deleted game is repaired in place instead of being installed a second time.
if [[ ! -f "$PREFIX/system.reg" ]]; then
  (( VERIFY_ONLY )) && fail "Battlefield 2 is not installed yet. Run the installer without --verify-only to install it."
  [[ -d "$PAYLOAD/game" && -f "$PAYLOAD/game/BF2.exe" ]] || fail "The game payload is missing: put the ready game folder at Payload/game (see README) and run this again."
  free_gb=$(df -g "$HOME" | awk 'NR==2{print $4}'); (( free_gb >= 5 )) || fail "Not enough free space: about 5 GB is needed, ${free_gb} GB is free."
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
    [[ -d "$PAYLOAD/game" ]] || fail "The whole game folder is missing and the payload folder Payload/game is not here either."
    say "The game folder is missing from the install; putting it back in the same place..."
    mkdir -p "${GAMEDIR:h}" && copyclone "$PAYLOAD/game" "$GAMEDIR" && rm -f "$GAMEDIR/PATCH.ERR"
  fi
fi

# ------------------------------------------------------------ 3. check and repair game files in place
check_component bf2 "$GAMEDIR"
if (( ${#BAD} )) && (( ! VERIFY_ONLY )); then
  [[ -d "$PAYLOAD/game" ]] || fail "${#BAD} game files need restoring but the payload folder Payload/game is missing. Put it back (see README) and run this again."
  say "Restoring missing or changed game files from Payload/game..."
  restore_from "$PAYLOAD/game" "$GAMEDIR" ""
  (( ${#BAD} )) && fail "${#BAD} files could not be restored because the payload copy is missing or different. First one: ${BAD[1]}"
  check_component bf2 "$GAMEDIR"
fi

# ------------------------------------------------------------ 4. BF2Hub (online play)
HUBSETUP="$PAYLOAD/bf2hub-client-setup.exe"
if [[ -f "$HUBEXE" ]]; then
  say "BF2Hub client is installed in the game prefix (it updates itself)."
elif [[ -f "$HUBSETUP" ]]; then
  if [[ "$(shasum -a 1 "$HUBSETUP" | cut -d' ' -f1)" != 91bb4f5fcc0481f57d72231ccc7d5e8fb676401d ]]; then
    note "The BF2Hub installer in the payload does not match its published checksum; not running it."
  elif (( VERIFY_ONLY )); then
    note "BF2Hub is not installed yet (not done: --verify-only)."
  else
    say "Installing the BF2Hub client into the game prefix..."
    "$WINE" "$HUBSETUP" /S >/dev/null 2>&1
    [[ -f "$HUBEXE" ]] && note "BF2Hub installed." || note "BF2Hub did not install; online play will not work until it does. LAN play still works."
  fi
else
  note "BF2Hub installer not in the payload; skipping online play setup. LAN play still works."
fi
# BF2Hub has to (re)patch BF2.exe when there is no patch log, or when BF2.exe is the stock 1.50 file again
# (for example after this updater restored it).
STOCK=$(awk -F'\t' '$1=="bf2" && $2=="p150" && $5=="BF2.exe"{print $4}' "$MANIFEST")
bf2_is_stock() { [[ "$(shasum -a 256 "$GAMEDIR/BF2.exe" | cut -d' ' -f1)" == "$STOCK" ]]; }
if [[ -f "$HUBEXE" ]] && { [[ ! -f "$GAMEDIR/BF2.exe.patchlog.bf2hub" ]] || bf2_is_stock; }; then
  if (( VERIFY_ONLY )); then
    note "BF2Hub has not patched BF2.exe (not started: --verify-only)."
  else
    say "Starting the BF2Hub client once so it patches the game for online play..."
    rm -f "$GAMEDIR/BF2.exe.patchlog.bf2hub" "$GAMEDIR/BF2_w32ded.exe.patchlog.bf2hub"
    ( cd "${HUBEXE:h}" && "$WINE" "$HUBEXE" >/dev/null 2>&1 & )
    for i in {1..30}; do [[ -f "$GAMEDIR/BF2.exe.patchlog.bf2hub" ]] && ! bf2_is_stock && break; sleep 2; done
    if [[ -f "$GAMEDIR/BF2.exe.patchlog.bf2hub" ]] && ! bf2_is_stock; then note "BF2Hub patched the game."
    else note "BF2Hub has not patched the game yet; it will the next time the BF2Hub client runs."; fi
  fi
fi

# ------------------------------------------------------------ 5. AIX 2.0 co-op bot mod (optional, mods/aix2)
# Payload, either form:
#   Payload/aix2/                                         a copy of mods/aix2 from a machine that has AIX 2.0 (no installer needed)
#   Payload/AIX_2.0_CORE_MOD.exe + Payload/aix_2.0_core_maps.exe   the two official installers (core mod first, then maps)
AIXDIR="$GAMEDIR/mods/aix2"
AIXCORE=$(print -l "$PAYLOAD"/(#i)aix_2.0_core_mod.exe(N) | head -1)
AIXMAPS=$(print -l "$PAYLOAD"/(#i)aix_2.0_core_maps.exe(N) | head -1)
run_aix_installers() {
  [[ -n "$AIXCORE" && -n "$AIXMAPS" ]] || return 1
  say "Running the official AIX 2.0 installers under Wine (core mod, then maps)."
  print "    Each one opens a setup window: click through it and keep the Battlefield 2 folder it suggests"
  print "    (C:\\Program Files (x86)\\EA Games\\Battlefield 2)."
  ( cd "${AIXCORE:h}" && "$WINE" "$AIXCORE" >/dev/null 2>&1 )
  ( cd "${AIXMAPS:h}" && "$WINE" "$AIXMAPS" >/dev/null 2>&1 )
  [[ -d "$AIXDIR" ]]
}
if [[ -d "$PAYLOAD/aix2" || -n "$AIXCORE" || -d "$AIXDIR" ]]; then
  say "Optional component: AIX 2.0 co-op bot mod (mods/aix2)"
  if ! grep -q $'^aix2\t' "$MANIFEST"; then
    note "The AIX 2.0 file list is not published in the manifest yet (see README: publish it once from a clean install)."
    if [[ ! -d "$AIXDIR" ]] && (( ! VERIFY_ONLY )); then
      if [[ -d "$PAYLOAD/aix2" ]]; then
        mkdir -p "$GAMEDIR/mods" && copyclone "$PAYLOAD/aix2" "$AIXDIR" && note "Copied AIX 2.0 from Payload/aix2."
      elif ! run_aix_installers; then
        note "AIX 2.0 is not installed. Put AIX_2.0_CORE_MOD.exe and aix_2.0_core_maps.exe (or a Payload/aix2 folder) in Payload."
      fi
    fi
  else
    check_component aix2 "$GAMEDIR"
    if (( ${#BAD} )) && (( ! VERIFY_ONLY )); then
      restore_from "$PAYLOAD/aix2" "$GAMEDIR" "mods/aix2/"
      if (( ${#BAD} )) && run_aix_installers; then check_component aix2 "$GAMEDIR"; fi
      (( ${#BAD} )) && note "AIX 2.0: ${#BAD} files could not be restored; put the AIX 2.0 payload in Payload and run this again." || note "AIX 2.0 is complete and matches the manifest."
    fi
  fi
fi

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

# ------------------------------------------------------------ 6. launcher
if (( ! VERIFY_ONLY )); then
  mkdir -p "$HOME/Games"
  if ! cmp -s "$ROOT/mac/Play Battlefield 2.command" "$LAUNCHER"; then
    cp "$ROOT/mac/Play Battlefield 2.command" "$LAUNCHER" && chmod +x "$LAUNCHER" && say "Launcher refreshed: $LAUNCHER"
  fi
  AIXLAUNCHER="$HOME/Games/Play Battlefield 2 AIX Co-op.command"
  if [[ -d "$AIXDIR" ]] && ! cmp -s "$ROOT/mac/Play Battlefield 2 AIX Co-op.command" "$AIXLAUNCHER"; then
    cp "$ROOT/mac/Play Battlefield 2 AIX Co-op.command" "$AIXLAUNCHER" && chmod +x "$AIXLAUNCHER" && say "AIX co-op launcher ready: $AIXLAUNCHER"
  fi
fi

print ""
(( ${#BAD} == 0 )) && say "Battlefield 2 is installed and up to date."
print "To play: Finder > Home > Games > double-click 'Play Battlefield 2.command'."
print "Run this installer again any time to update in place; it never makes a second copy of the game."
print "Log: $LOG"
exit 0
