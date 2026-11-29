# What is tested

Status on 2026-11-28. Mac tests ran on an Apple Silicon Mac (macOS 26) in throwaway home folders,
with the payload from the drive.

## Tested and working (Mac)

- **Fresh install** from the GitHub download (no git): 580 of 580 files match the known-good game,
  no extra files, "1:1 CHECK PASSED".
- **Known-good reference:** the drive's `Payload/game` matches the manifest exactly (580 files, SHA-256).
- **Play launcher, update found:** with a newer commit on GitHub, the launcher showed
  `UPDATE FOUND 7482950 -> 08e20da`, applied it in place, showed `UPDATE APPLIED`, re-checked the
  game and continued. Repeated for `08e20da -> 6c0f5ab`, then the game started (intro and menu rendered).
- **Play launcher, up to date:** shows "Up to date." and starts.
- **No internet:** shows "Could not reach GitHub (no internet?). Playing the version you have."
- **Quick 1:1 check** (about 0.1 s): caught a same-size edit, a deleted DLL and an extra file; ignored
  the game's own `Usersettings.con`. The launcher showed `CHECKING`, restored both files from the
  known-good game, moved the extra file out, kept the edited file, and passed the 1:1 check.
- **Drive unplugged:** a repair that needs the payload stops with a clear message and asks before playing.
- **LAN co-op server with bots:** the stock 1.50 dedicated server in co-op mode under Wine ran
  15 AI bots on Gulf of Oman (16-player co-op layout), and answered the LAN query on the Mac's LAN
  address (`gpm_coop`, bots on, v1.5.3153-802.0), which is what JOIN LOCAL on another machine uses.
- **AIX 2.0 installers:** both official files obtained and verified against ModDB's published size and MD5.

## Not tested yet

- **Anything on Windows.** PowerShell is not available on the test Mac, so `Install-BF2.ps1` and
  `Play-BF2.ps1` have only been reviewed, not run.
- **AIX 2.0 installed and running.** The installers have not been run yet, so the AIX file list is not
  published and no AIX co-op match has been played.
- **A client joining the co-op server.** The client logged in automatically but needs one click
  (MULTIPLAYER, JOIN LOCAL) to join; that click was not made.
- **A LAN game between a Mac and a Windows PC.**
- **The AIX 2.0 server hotfix for BF2 1.5** (`aix2_hotfix_2.0c_serversideonly.zip`) is not included yet.
