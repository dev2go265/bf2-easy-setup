#!/bin/zsh
# Battlefield 2 Easy Setup for Mac: play launcher.
# Started by ~/Games/Play Battlefield 2.command and ~/Games/Play Battlefield 2 AIX Co-op.command.
#
# Every start:
#   1. asks GitHub for the newest Easy Setup version; if there is one, it says so on screen and applies it
#      (scripts, file list, LAN settings) with the installer before the game starts
#   2. quick 1:1 check of the game (sizes, dates, extra files); if anything changed, it says so and repairs it
#   3. starts the game, filling the main screen
# Options: --aix      start with the AIX 2.0 co-op bot mod
#          --checked  skip step 1 (used right after an update)
#
# Fullscreen: BF2 runs inside a Wine virtual desktop sized to the main screen's real pixel size, and the
# profile resolution is set to the same size at 60 Hz. (Plain Wine fullscreen crashes: BF2 needs an 800x600
# mode macOS does not offer. Do not add +szx/+szy: with those BF2 asks for 85 Hz and fails.)
# Everything is inside main(), so the whole file is read before an update can replace it.

main() {
  setopt localoptions extendedglob
  local REPO="dev2go265/bf2-easy-setup" BRANCH="main"
  local APP="$HOME/Library/Application Support/BF2 Easy Setup"
  local S="$APP/scripts"
  local AIX=0 CHECKED=0 a
  for a in "$@"; do case "$a" in --aix) AIX=1;; --checked) CHECKED=1;; esac; done
  local ENGINE="$HOME/Applications/WineCX-24.0.7"
  export DYLD_FALLBACK_LIBRARY_PATH="$ENGINE/deps" WINEPREFIX="$HOME/Games/BF2-PrefixCX" WINEDEBUG=-all MVK_CONFIG_LOG_LEVEL=0
  export WINEDLLOVERRIDES="mscoree,mshtml="
  local WINE="$ENGINE/bin/wine"
  local GAME="$WINEPREFIX/drive_c/Program Files (x86)/EA Games/Battlefield 2"
  local PROFILES="$WINEPREFIX/drive_c/users/crossover/Documents/Battlefield 2/Profiles"
  local title="Battlefield 2"; (( AIX )) && title="Battlefield 2 AIX Co-op"
  stop() { print -P "%F{red}$1%f"; print "Press any key to close."; read -k1; exit 1; }

  local localsha="$(cat "$S/.commit" 2>/dev/null)" ver="$(cat "$S/manifest/VERSION" 2>/dev/null)"
  print -P "%B$title%b  (Easy Setup version ${ver:-unknown}, ${localsha:0:7})"
  print -r -- "------------------------------------------------------------"

  # ---- 1. update check
  if (( ! CHECKED )); then
    print "Checking GitHub for updates..."
    local remote
    remote=$(curl -fsS -m 10 -H 'Accept: application/vnd.github.sha' "https://api.github.com/repos/$REPO/commits/$BRANCH" 2>/dev/null)
    if [[ "$remote" != [0-9a-f](#c40) ]]; then
      print -P "%F{yellow}Could not reach GitHub (no internet?). Playing the version you have.%f"
    elif [[ "$remote" == "$localsha" ]]; then
      print -P "%F{green}Up to date.%f"
    else
      print ""
      print -P "%K{yellow}%F{black} UPDATE FOUND %f%k  Easy Setup ${localsha:0:7} -> ${remote:0:7}"
      print -P "%BApplying the update now, before the game starts. Please wait...%b"
      print ""
      if /bin/zsh "$S/mac/install.sh" --play-update; then
        print ""
        print -P "%K{green}%F{black} UPDATE APPLIED %f%k  Now on Easy Setup version $(cat "$S/manifest/VERSION" 2>/dev/null) ($(cut -c1-7 "$S/.commit" 2>/dev/null))."
      else
        print ""
        print -P "%F{red}The update could not be finished (see above). LAN games need everyone on the same files.%f"
        print "Press P to play anyway, or any other key to stop."
        read -k1 a; print ""; [[ "$a" == [pP] ]] || exit 1
      fi
      sleep 2
      exec /bin/zsh "$S/mac/play.sh" --checked "$@"      # restart with the (possibly new) launcher
    fi
  fi

  # ---- 2. quick 1:1 check
  [[ -x "$WINE" ]] || stop "The Wine engine is missing ($ENGINE). Run 'Install Battlefield 2.command' from the Easy Setup folder."
  [[ -f "$GAME/BF2.exe" || -d "$GAME" ]] || stop "Battlefield 2 is not installed. Run 'Install Battlefield 2.command' from the Easy Setup folder."
  local qc rc
  qc=$(/bin/zsh "$S/mac/install.sh" --quick-check 2>&1); rc=$?
  if (( rc == 3 )); then
    print ""
    print -P "%K{yellow}%F{black} CHECKING %f%k  $qc"
    print -P "%BChecking every file against the known-good game and repairing it. Please wait...%b"
    print ""
    if ! /bin/zsh "$S/mac/install.sh" --play-update --no-self-update; then
      print -P "%F{red}The game could not be repaired (see above).%f"
      print "Press P to play anyway, or any other key to stop."
      read -k1 a; print ""; [[ "$a" == [pP] ]] || exit 1
    fi
  elif (( rc != 0 )); then
    stop "$qc"
  else
    print -P "%F{green}Game files: 1:1 with the known-good game.%f"
  fi

  # ---- 3. start the game
  [[ -n "${BF2_ES_TEST_NOLAUNCH-}" ]] && { print "(test mode: not starting the game)"; return 0; }
  if (( AIX )) && [[ ! -d "$GAME/mods/aix2" ]]; then
    stop "AIX 2.0 is not installed (mods/aix2 missing). Run 'Install Battlefield 2.command' with the AIX payload."
  fi
  local SIZE
  SIZE=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); var s=$.NSScreen.screens.objectAtIndex(0); var f=s.frame; var k=s.backingScaleFactor; Math.round(f.size.width*k)+"x"+Math.round(f.size.height*k)' 2>/dev/null)
  [[ "$SIZE" == <->x<-> ]] || SIZE=2560x1600
  print "Screen: $SIZE"
  "$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /t REG_SZ /d Default /f >/dev/null 2>&1
  "$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v Default /t REG_SZ /d "$SIZE" /f >/dev/null 2>&1
  "$WINE" reg add 'HKCU\Software\Wine\Mac Driver' /v RetinaMode /t REG_SZ /d y /f >/dev/null 2>&1
  local v
  for v in "$PROFILES"/*/Video.con(N); do
    perl -pi -e "s/setResolution \\d+x\\d+\\@\\d+Hz/setResolution ${SIZE}\\@60Hz/" "$v"
  done
  cd "$GAME" || stop "Cannot open $GAME"
  if (( AIX )); then "$WINE" BF2.exe +modPath mods/aix2 +menu 1 +fullscreen 1 >/dev/null 2>&1 &
  else "$WINE" BF2.exe +menu 1 +fullscreen 1 >/dev/null 2>&1 &
  fi
  disown
  print ""
  print "$title is starting. Click on the game once if the menu bar is still showing."
  (( AIX )) && print "LAN co-op: host with MULTIPLAYER > CREATE LOCAL (game mode Co-op); others use JOIN LOCAL."
  print "You can close this window."
}
main "$@"
exit
