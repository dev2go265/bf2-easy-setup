# Battlefield 2 Easy Setup

One installer for Battlefield 2 Complete Collection (v1.5.3153-802.0) on Windows and on Mac.
Run it once to install. Run it again any time to update in place.

This repository holds only scripts, the file manifest and docs. It never contains the game,
the patches or any CD key. You bring your own copy of the game (the "payload", see below).

## What running the installer does

Every time you run it:

1. **Updates itself.** It pulls the newest scripts and manifest from this repository
   (`git pull` if git is installed, otherwise it downloads them from GitHub).
2. **Checks your game against the manifest.** `manifest/manifest.tsv` lists every game file
   with its size and SHA-256 hash.
3. **Repairs in place.**
   - Files that are missing or changed are restored from the payload.
   - Files that are new in the manifest are added.
   - Files that already match are left alone.
4. **Keeps online play working.** It makes sure the BF2Hub client is installed and has patched the game.

It always works on the one existing install. **It never makes a second copy of the game.**
It never restarts your computer.

## Install

### Windows (Windows 10 or 11)

1. Put the payload files in a `Payload` folder next to `Install Battlefield 2.cmd` (see the list below).
2. Double-click `Install Battlefield 2.cmd` and allow it to run as administrator.
3. On the first run it mounts the DVD image itself (you never see an "insert disc" message), runs EA's
   installer (type **your own** CD key there), then the official 1.41 and 1.50 patches, installs
   BF2Hub and puts a widescreen "Battlefield 2" shortcut on the desktop.
4. If an EA window offers to restart, choose "No, I will restart later". Nothing here needs a restart.

### Mac (macOS 13 or newer, Apple Silicon or Intel)

1. Put the payload in a `Payload` folder next to `Install Battlefield 2.command` (see the list below).
2. Double-click `Install Battlefield 2.command`. If macOS blocks it, right-click it, choose Open, then Open.
3. Answer two questions: your CD key (optional, press Enter to skip) and a player name.
4. Play with `~/Games/Play Battlefield 2.command`. The game fills the whole screen.

## Update

Run the same installer again. That is all. It patches your install up to the latest version,
restores broken files, adds new ones and leaves everything else as it is.

## Payload (not in git, you supply it once)

Windows, in `Payload/`:

| File | Size (bytes) | Notes |
|---|---|---|
| `Battlefield2_DVD.iso` | 4901634048 | Battlefield 2 Complete Collection DVD image |
| `BF2_Patch_1.50.exe` | 2067515943 | Official 1.50 patch |
| `bf2hub-client-setup.exe` | 2192099 | BF2Hub Client 1.8 from bf2hub.com, SHA-1 `91bb4f5fcc0481f57d72231ccc7d5e8fb676401d` |

Mac, in `Payload/`:

| Item | Notes |
|---|---|
| `game/` | A ready Battlefield 2 v1.50 game folder (base game + 1.41 + 1.50) |
| `WineCX-24.0.7.tgz` | Free open-source CrossOver Wine 24.0.7 engine (Sikarugir build) plus its libraries |
| `bf2hub-client-setup.exe` | Same BF2Hub installer as on Windows |

If a needed payload file is missing, the installer says exactly which one and stops,
instead of failing in a strange way.

## Online play (BF2Hub) and LAN

The official GameSpy servers closed in 2014. BF2Hub (bf2hub.com) is the free community replacement.
The installer installs the BF2Hub client and lets it patch `BF2.exe`. The manifest knows the
BF2Hub-patched version, so updates never undo it.

Each player needs a free BF2Hub account. Create it in the game (Multiplayer, Manage Accounts,
Create Account) or at bf2hub.com. LAN games work without an account.

## AIX 2.0 (optional co-op bot mod)

AIX 2.0 (Allied Intent Xtended) installs under `mods/aix2` and is managed by the same manifest.

1. Download AIX 2.0 from ModDB in a web browser (ModDB blocks scripted downloads).
2. Install it once, then copy its `mods/aix2` folder to `Payload/aix2` (Windows can also use the
   AIX installer placed in `Payload`).
3. Run the installer. It copies AIX 2.0 into the game and, once the AIX file list is published in
   the manifest, keeps it identical on every machine.

To publish the AIX file list from a clean AIX 2.0 install:

```
tools/make-manifest.sh aix2 aix2 "/path/to/Battlefield 2/mods/aix2" "mods/aix2/" >> manifest/manifest.tsv
```

## Troubleshooting

- **Black screen or crash when the game starts or when joining a server (Windows):** edit the
  desktop shortcut and remove `+szx` and `+szy` from the end of Target, then set the resolution in
  the game under Options, Video. With those two switches the game can ask the monitor for 85 Hz.
- **Crash while "Verifying client data":** delete `Documents\Battlefield 2\mods\bf2\cache` and run
  the installer again so it restores any damaged files.
- **"This server only allows players with unmodified content":** a game file was edited. Run the
  installer again; it puts the original file back.
- **Check without changing anything:** Windows `Install Battlefield 2.cmd -VerifyOnly`,
  Mac `Install Battlefield 2.command --verify-only`.

## What is tested

- **Mac:** fresh install, re-run with nothing to do, and repair after deleting and damaging game files
  were all run and checked. The game was played on the Mac (menu and a bot match).
- **Windows:** the installer has not been run on a real Windows PC yet. Please report problems as an issue.

## Layout

```
Install Battlefield 2.cmd       Windows entry point
Install Battlefield 2.command   Mac entry point
windows/Install-BF2.ps1         Windows installer and updater
mac/install.sh                  Mac installer and updater
mac/Play Battlefield 2.command  Mac launcher (sizes the game to the screen)
mac/profile/                    Default game profile for new Mac installs
manifest/manifest.tsv           File list with sizes and SHA-256 hashes
manifest/VERSION                Manifest version
tools/make-manifest.sh          Builds manifest rows from a reference folder
```

Not affiliated with EA, DICE or BF2Hub. You need your own legitimate copy of Battlefield 2.
