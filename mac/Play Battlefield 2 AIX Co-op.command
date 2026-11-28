#!/bin/zsh
# Starts Battlefield 2 with the AIX 2.0 co-op bot mod (mods/aix2), filling the main screen.
# Host: MULTIPLAYER > CREATE LOCAL, game mode Co-op. Others on the LAN: MULTIPLAYER > JOIN LOCAL.
# Engine: free open-source CrossOver Wine 24.0.7 build (Sikarugir), in ~/Applications/WineCX-24.0.7
# Game:   ~/Games/BF2-PrefixCX  (C:\Program Files (x86)\EA Games\Battlefield 2)
#
# Fullscreen: BF2 runs inside a Wine virtual desktop sized to the main screen's real
# pixel size, and the profile resolution is set to the same size at 60 Hz. Both are
# re-detected on every start, so a changed display setting is picked up automatically.
# (Plain Wine fullscreen crashes: BF2 needs an 800x600 mode macOS does not offer.
#  Do not add +szx/+szy: with those BF2 asks for 85 Hz and fails.)

ENGINE="$HOME/Applications/WineCX-24.0.7"
export DYLD_FALLBACK_LIBRARY_PATH="$ENGINE/deps"
export WINEPREFIX="$HOME/Games/BF2-PrefixCX"
export WINEDEBUG=-all
export MVK_CONFIG_LOG_LEVEL=0
export WINEDLLOVERRIDES="mscoree,mshtml="
WINE="$ENGINE/bin/wine"
GAME="$WINEPREFIX/drive_c/Program Files (x86)/EA Games/Battlefield 2"
PROFILES="$WINEPREFIX/drive_c/users/crossover/Documents/Battlefield 2/Profiles"

[ -x "$WINE" ] || { echo "Wine engine not found in $ENGINE"; read -k1; exit 1; }
[ -f "$GAME/BF2.exe" ] || { echo "Battlefield 2 not found in $GAME"; read -k1; exit 1; }
[ -d "$GAME/mods/aix2" ] || { echo "AIX 2.0 is not installed (mods/aix2 missing). Run the Easy Setup installer with the AIX payload."; read -k1; exit 1; }

# Main screen size in real pixels (points x Retina scale), e.g. 2880x1800
SIZE=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); var s=$.NSScreen.screens.objectAtIndex(0); var f=s.frame; var k=s.backingScaleFactor; Math.round(f.size.width*k)+"x"+Math.round(f.size.height*k)' 2>/dev/null)
[[ "$SIZE" == <->x<-> ]] || SIZE=2560x1600
echo "Screen: $SIZE"

"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /t REG_SZ /d Default /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v Default /t REG_SZ /d "$SIZE" /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Mac Driver' /v RetinaMode /t REG_SZ /d y /f >/dev/null 2>&1
for v in "$PROFILES"/*/Video.con(N); do
  perl -pi -e "s/setResolution \\d+x\\d+\\@\\d+Hz/setResolution ${SIZE}\\@60Hz/" "$v"
done

cd "$GAME"
"$WINE" BF2.exe +modPath mods/aix2 +menu 1 +fullscreen 1 >/dev/null 2>&1 &
disown
echo "Battlefield 2 is starting. Click on the game once if the menu bar is still showing."
echo "You can close this window."
