# Battlefield 2 Easy Setup

One installer for Battlefield 2 Complete Collection (v1.5.3153-802.0) on Windows and on Mac,
built for a small group playing **LAN co-op with bots filling both teams** (AIX 2.0 mod).
Run it once to install. Run it again any time to update in place.

This repository holds only scripts, the file manifest, settings and docs. It never contains the
game, the patches, the mod or any CD key. You bring your own copy (the "payload", see below).

## What running the installer does

Every time you run it:

1. **Updates itself.** It pulls the newest scripts, manifest and settings from this repository
   (`git pull` if git is installed, otherwise it downloads them from GitHub).
2. **Checks your game against the manifest.** `manifest/manifest.tsv` lists every game file
   (and, once published, every AIX 2.0 file) with its size and SHA-256 hash.
3. **Repairs in place.**
   - Files that are missing or changed are restored from the payload.
   - Files that are new in the manifest are added.
   - Files that already match are left alone.
4. **Sets the LAN co-op defaults** from `lan/coop-defaults.con` in every game profile, so whoever
   hosts gets the same bot-filled game.

It always works on the one existing install. **It never makes a second copy of the game.**
It never restarts your computer.

## Install

### Windows (Windows 10 or 11)

1. Put the payload files in a `Payload` folder next to `Install Battlefield 2.cmd` (see the list below).
2. Double-click `Install Battlefield 2.cmd` and allow it to run as administrator.
3. On the first run it mounts the DVD image itself (you never see an "insert disc" message), runs EA's
   installer (type **your own** CD key there), then the official 1.41 and 1.50 patches. It also allows
   Battlefield 2 through Windows Firewall on private networks so you can host LAN games.
4. If an EA window offers to restart, choose "No, I will restart later". Nothing here needs a restart.
5. Desktop shortcuts: "Battlefield 2" and, once AIX 2.0 is installed, "Battlefield 2 AIX Co-op".

### Mac (macOS 13 or newer, Apple Silicon or Intel)

1. Put the payload in a `Payload` folder next to `Install Battlefield 2.command` (see the list below).
2. Double-click `Install Battlefield 2.command`. If macOS blocks it, right-click it, choose Open, then Open.
3. Answer two questions: your CD key (optional, press Enter to skip) and a player name.
4. Launchers in `~/Games`: `Play Battlefield 2.command` and, once AIX 2.0 is installed,
   `Play Battlefield 2 AIX Co-op.command`. The game fills the whole screen.

## Update

Run the same installer again. That is all. It patches your install up to the latest version,
restores broken files, adds new ones and leaves everything else as it is.
Everyone should run it before a LAN session so all machines have identical files.

## LAN co-op with bots (the default way to play)

1. Everyone starts the **AIX Co-op** shortcut or launcher.
2. The host (pick the fastest PC, the host runs all the bots): MULTIPLAYER, CREATE LOCAL,
   game mode **Co-op**, pick a map, start.
3. Everyone else: MULTIPLAYER, JOIN LOCAL, pick the host's game ("BF2 LAN Co-op").

Bots fill both teams. The defaults in `lan/coop-defaults.con` are 64 max players and 48 co-op bots,
split evenly, medium difficulty. Change a value there, commit, and every machine picks it up on its
next installer run. Without AIX 2.0, stock Battlefield 2 co-op maps only have 16-player layouts.

Mac and Windows can play together on the same LAN as long as both ran the same installer version.
The Mac firewall must allow incoming connections for the game if it is turned on
(System Settings, Network, Firewall).

## Payload (not in git, you supply it once)

Windows, in `Payload/`:

| File | Size (bytes) | Notes |
|---|---|---|
| `Battlefield2_DVD.iso` | 4901634048 | Battlefield 2 Complete Collection DVD image |
| `BF2_Patch_1.50.exe` | 2067515943 | Official 1.50 patch |
| `bf2hub-client-setup.exe` | 2192099 | BF2Hub Client 1.8, SHA-1 `91bb4f5fcc0481f57d72231ccc7d5e8fb676401d` (optional) |

Mac, in `Payload/`:

| Item | Notes |
|---|---|
| `game/` | A ready Battlefield 2 v1.50 game folder (base game + 1.41 + 1.50) |
| `WineCX-24.0.7.tgz` | Free open-source CrossOver Wine 24.0.7 engine (Sikarugir build) plus its libraries |
| `bf2hub-client-setup.exe` | Optional, same as on Windows |

AIX 2.0, both platforms, in `Payload/` (optional, see below):

| Item | Notes |
|---|---|
| `AIX_2.0_CORE_MOD.exe` | Official AIX 2.0 core mod installer (about 726 MB) |
| `aix_2.0_core_maps.exe` | Official AIX 2.0 core maps installer (about 1.19 GB) |
| or `aix2/` | A copy of the `mods/aix2` folder from a machine that already has AIX 2.0 |

If a needed payload file is missing, the installer says exactly which one and stops,
instead of failing in a strange way.

## AIX 2.0 (co-op bot mod)

AIX 2.0 (Allied Intent Xtended) installs under `mods/aix2` and is managed by the same manifest,
so every machine ends up with an identical AIX install.

1. In a web browser, open https://www.moddb.com/mods/allied-intent-xtended/downloads and download
   `AIX_2.0_CORE_MOD.exe` and `aix_2.0_core_maps.exe` (ModDB blocks scripted downloads).
2. Put both files in `Payload` and run the installer. It runs them in the right order (core mod, then
   maps); click through and keep the Battlefield 2 folder they suggest. On the Mac they run in the
   game's Wine prefix.
3. **Publish the AIX file list once**, from that first clean install, so every other machine is checked
   and repaired against it:

   ```
   tools/make-manifest.sh aix2 aix2 "/path/to/Battlefield 2/mods/aix2" "mods/aix2/" >> manifest/manifest.tsv
   ```

   Commit and push. From then on the installer verifies AIX on every machine and restores missing or
   changed AIX files from `Payload/aix2` (copy the published `mods/aix2` folder there to skip the
   installers on other machines).

## BF2Hub

The installer also installs the BF2Hub client (bf2hub.com, the free replacement for the closed GameSpy
service) if its installer is in the payload. It is not needed for LAN play and is harmless.
BF2Hub patches `BF2.exe`; the manifest knows the patched version, so updates never undo it.

## Troubleshooting

- **Black screen or crash when the game starts or when joining (Windows):** edit the desktop shortcut and
  remove `+szx` and `+szy` from the end of Target, then set the resolution in the game under Options,
  Video. With those two switches the game can ask the monitor for 85 Hz.
- **Crash while "Verifying client data":** delete `Documents\Battlefield 2\mods\bf2\cache` and run the
  installer again so it restores any damaged files.
- **"This server only allows players with unmodified content":** a game or mod file differs from the
  host's. Everyone runs the installer again; it puts the original files back.
- **Cannot see the host's game in JOIN LOCAL:** make sure everyone is on the same network and the host
  allowed the game through its firewall.
- **Check without changing anything:** Windows `Install Battlefield 2.cmd -VerifyOnly`,
  Mac `Install Battlefield 2.command --verify-only`.

## What is tested

- **Mac:** fresh install, re-run with nothing to do, repair after deleting and damaging game files,
  self-update by git and by download, the AIX folder payload with manifest check and repair (using a
  small placeholder folder), the LAN co-op defaults, and playing a bot match.
- **Not tested yet:** the Windows installer on a real Windows PC, the real AIX 2.0 files, and a LAN game
  between a Mac and a Windows PC. Please report problems as an issue.

## Layout

```
Install Battlefield 2.cmd                Windows entry point
Install Battlefield 2.command            Mac entry point
windows/Install-BF2.ps1                  Windows installer and updater
mac/install.sh                           Mac installer and updater
mac/Play Battlefield 2.command           Mac launcher (sizes the game to the screen)
mac/Play Battlefield 2 AIX Co-op.command Mac launcher for AIX 2.0
mac/profile/                             Default game profile for new Mac installs
lan/coop-defaults.con                    LAN co-op host settings applied on every machine
manifest/manifest.tsv                    File list with sizes and SHA-256 hashes
manifest/VERSION                         Manifest version
tools/make-manifest.sh                   Builds manifest rows from a reference folder
```

Not affiliated with EA, DICE, the AIX team or BF2Hub. You need your own legitimate copy of Battlefield 2.
