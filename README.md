# Battlefield 2 Easy Setup

One installer for Battlefield 2 Complete Collection (v1.5.3153-802.0) on Windows and on Mac,
built for a small group playing **LAN co-op with bots filling both teams** (AIX 2.0 mod).
Run it once to install. After that, just play: the play shortcut checks for updates every time.

This repository holds only scripts, the file manifest, settings and docs. It never contains the
game, the patches, the mod or any CD key. You bring your own copy (the "payload", see below).

## The rule: every machine is 1:1 with the known-good game

`manifest/manifest.tsv` lists every file of the known-good game (the reference game folder on the
drive) and, once published, every AIX 2.0 file, each with its size and SHA-256 hash. On every machine:

- every listed file must be present with exactly that hash; missing or changed files are restored from
  the known-good copy,
- files in the game folder that are not part of the known-good game are moved out of it,
- nothing is deleted: replaced and extra files are moved to a "BF2 Easy Setup removed files" folder
  (Mac: `~/Games`, Windows: Public Documents),
- the game is always repaired in place. **A second copy of the game is never made.** Nothing restarts your computer.

The only files left alone are the few the game writes itself while running (listed as `allow` rows in the
manifest, for example `mods/bf2/Settings/Usersettings.con`).

## Playing: the shortcut checks GitHub every time

Start the game with the Easy Setup shortcut (Windows desktop) or launcher (Mac `~/Games`). Every start:

1. **Checks GitHub for a newer Easy Setup version.** If there is one, the window shows
   **UPDATE FOUND**, applies it (new scripts, file list, LAN settings, and any game or AIX files that
   changed), shows **UPDATE APPLIED**, then starts the game. On Windows the update asks for permission
   and runs in a second window. With no internet it says so and plays the version you have.
2. **Quick 1:1 check** of the game (sizes, dates and extra files, under a second). If anything changed it
   shows **CHECKING**, compares every file's hash with the known-good game and repairs it.
3. **Starts the game** at your screen's resolution.

There is no silent updating: whatever happens is shown in the window before the game starts.

| Shortcut | What it starts |
|---|---|
| Battlefield 2 AIX Co-op | Battlefield 2 with the AIX 2.0 co-op bot mod (the normal way to play) |
| Battlefield 2 | Plain Battlefield 2 |

## Install

### Windows (Windows 10 or 11)

1. Put the payload files in a `Payload` folder next to `Install Battlefield 2.cmd` (see the list below).
2. Double-click `Install Battlefield 2.cmd` and allow it to run as administrator.
3. On the first run it mounts the DVD image itself (you never see an "insert disc" message), runs EA's
   installer (type **your own** CD key there), then the official 1.41 and 1.50 patches. Any file that does
   not match the known-good game afterwards is copied from the known-good game folder on the drive. It also
   allows Battlefield 2 through Windows Firewall on private networks so you can host LAN games.
4. If an EA window offers to restart, choose "No, I will restart later". Nothing here needs a restart.
5. The play shortcuts are on the desktop. The scripts they use are kept in `C:\ProgramData\BF2 Easy Setup`,
   so they work without the drive (the drive is only needed when files must be restored).

### Mac (macOS 13 or newer, Apple Silicon or Intel)

1. Put the payload in a `Payload` folder next to `Install Battlefield 2.command` (see the list below).
2. Double-click `Install Battlefield 2.command`. If macOS blocks it, right-click it, choose Open, then Open.
3. Answer two questions: your CD key (optional, press Enter to skip) and a player name.
4. The launchers are in `~/Games`. The scripts they use are kept in
   `~/Library/Application Support/BF2 Easy Setup`, so they work without the drive.

## LAN co-op with bots (the default way to play)

1. Everyone starts **Battlefield 2 AIX Co-op**. The update check makes sure everyone has the same files.
2. The host (pick the fastest machine, the host runs all the bots): MULTIPLAYER, CREATE LOCAL,
   game mode **Co-op**, pick a map, start.
3. Everyone else: MULTIPLAYER, JOIN LOCAL, pick the host's game ("BF2 LAN Co-op").

Bots fill both teams. The defaults in `lan/coop-defaults.con` are 64 max players and 48 co-op bots,
split evenly, medium difficulty. Change a value there and push: every machine picks it up the next
time someone starts the game. Stock Battlefield 2 co-op maps only have 16-player layouts; AIX 2.0 adds
the bigger ones.

Mac and Windows play together on the same LAN. The Mac firewall must allow incoming connections for the
game if it is turned on (System Settings, Network, Firewall).

## Payload (not in git, you supply it once)

Windows, in `Payload/`:

| File | Size (bytes) | Notes |
|---|---|---|
| `Battlefield2_DVD.iso` | 4901634048 | Battlefield 2 Complete Collection DVD image |
| `BF2_Patch_1.50.exe` | 2067515943 | Official 1.50 patch |
| `game/` (optional) | | The known-good game folder. If it is not here, the Mac package's `Payload/game` next to the Windows package on the same drive is used |

Mac, in `Payload/`:

| Item | Notes |
|---|---|
| `game/` | The known-good Battlefield 2 v1.50 game folder (base game + 1.41 + 1.50) |
| `WineCX-24.0.7.tgz` | Free open-source CrossOver Wine 24.0.7 engine (Sikarugir build) plus its libraries |

AIX 2.0, both platforms, in `Payload/`:

| Item | MD5 (ModDB) | Notes |
|---|---|---|
| `AIX_2.0_CORE_MOD.exe` | `d6ccbdd5996bf7eb1967e738c48e58d1` | Official installer, 761758582 bytes |
| `AIX_2.0_CORE_MAPS.exe` | `505c285ae24de5778eb310f43cd47e64` | Official installer, 1281543693 bytes |
| `aix2/` | | The known-good AIX 2.0 files, made by `tools/publish-aix.sh`. With this folder no installer is needed |

The installers only run AIX installers whose MD5 matches ModDB's published hash. If a needed payload
file is missing, they say exactly which one and stop, instead of failing in a strange way.

## AIX 2.0 (co-op bot mod)

AIX 2.0 (Allied Intent Xtended) installs under `mods/aix2` and is part of the known-good game once its
file list is published, so every machine ends up with an identical AIX install.

1. Get the two official installers from https://www.moddb.com/mods/allied-intent-xtended/downloads
   (in a web browser; ModDB blocks scripted downloads). Check their MD5 against the table above.
2. Put both in `Payload` and run the installer once on one machine. It runs them in order (core mod, then
   maps); click through and keep the Battlefield 2 folder they suggest. On the Mac they run in the game's
   Wine prefix.
3. **Publish AIX once**, from that machine:

   ```
   tools/publish-aix.sh --push "<Mac package>/Payload" "<Windows package>/Payload"
   ```

   This adds the AIX files to the manifest, puts the known-good AIX files in each payload's `aix2` folder
   and pushes. Every other machine gets AIX the next time someone starts the game (with the drive plugged
   in), without running the AIX installers.

## BF2Hub

Not used. This setup is LAN only. The BF2Hub client patches `BF2.exe`, which would make the game differ
from the known-good game, so the installer does not install it and puts the known-good `BF2.exe` back if
BF2Hub changed it. If the BF2Hub client is already installed, leave it closed.

## Troubleshooting

- **Black screen when the game starts:** set the resolution in the game under Options, Video. The
  shortcut sets it to your screen size at 60 Hz on every start.
- **Crash while "Verifying client data":** delete `Documents\Battlefield 2\mods\bf2\cache` (and
  `mods\aix2\cache`) and start the game again.
- **"This server only allows players with unmodified content":** someone's files differ from the host's.
  Everyone starts the game once with the shortcut; the 1:1 check puts the known-good files back.
- **Cannot see the host's game in JOIN LOCAL:** make sure everyone is on the same network and the host
  allowed the game through its firewall.
- **The update says a payload file is missing:** plug in the drive with the Easy Setup folders and start
  the game again.
- **Check without changing anything:** Windows `Install Battlefield 2.cmd -VerifyOnly`,
  Mac `Install Battlefield 2.command --verify-only`.

## What is tested

See the latest commit message and `TESTING.md`.

## Layout

```
Install Battlefield 2.cmd                Windows entry point (installer)
Install Battlefield 2.command            Mac entry point (installer)
windows/Install-BF2.ps1                  Windows installer, updater and 1:1 check
windows/Play-BF2.ps1                     Windows play launcher (update check, quick check, start)
mac/install.sh                           Mac installer, updater and 1:1 check
mac/play.sh                              Mac play launcher (update check, quick check, start)
mac/Play Battlefield 2.command           Mac launcher, copied to ~/Games
mac/Play Battlefield 2 AIX Co-op.command Mac launcher for AIX 2.0, copied to ~/Games
mac/profile/                             Default game profile for new Mac installs
lan/coop-defaults.con                    LAN co-op host settings applied on every machine
manifest/manifest.tsv                    The known-good game: file list with sizes and SHA-256 hashes
manifest/VERSION                         Manifest version
tools/make-manifest.sh                   Builds manifest rows from a reference folder
tools/publish-aix.sh                     Publishes AIX 2.0 as part of the known-good game
```

Not affiliated with EA, DICE, the AIX team or BF2Hub. You need your own legitimate copy of Battlefield 2.
