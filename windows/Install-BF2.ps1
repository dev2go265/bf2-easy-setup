# Battlefield 2 Complete Collection - Easy Setup for Windows (installer and in-place updater)
# https://github.com/dev2go265/bf2-easy-setup
#
# Run it once to install. Run it again any time to update in place:
#   1. it updates its own scripts from GitHub (git pull, or a download if git is not installed)
#   2. it checks the installed game against manifest/manifest.tsv (size + SHA-256 per file)
#   3. files that are missing or changed are restored from the payload step that supplies them,
#      files new in the manifest are added, files that already match are left alone
#   4. it makes sure the BF2Hub client (online play) is installed, current and has patched the game
# It always works on the one existing install (found through the registry) and never makes a
# second copy of the game. It never restarts the PC. No CD key is stored anywhere in this project:
# EA's own installer asks each person for their own key.
#
# Switches: -VerifyOnly   only report, change nothing
#           -NoSelfUpdate skip step 1
#           -InstallDir   check this folder instead of the registered install (advanced)

param(
    [switch]$VerifyOnly,
    [switch]$NoSelfUpdate,
    [string]$InstallDir
)

$ErrorActionPreference = 'Stop'
$Repo     = 'dev2go265/bf2-easy-setup'
$Branch   = 'main'
$Root     = Split-Path -Parent $PSScriptRoot
$Payload  = Join-Path $Root 'Payload'
$Manifest = Join-Path (Join-Path $Root 'manifest') 'manifest.tsv'
$OnWindows = ($env:OS -eq 'Windows_NT')
$TempDir  = [IO.Path]::GetTempPath()
$LogFile  = Join-Path $TempDir 'BF2-EasySetup.log'
$RegKey   = 'HKLM:\SOFTWARE\WOW6432Node\Electronic Arts\EA Games\Battlefield 2'
$DefaultDir = 'C:\Program Files (x86)\EA Games\Battlefield 2'

$Iso      = Join-Path $Payload 'Battlefield2_DVD.iso'
$Patch150 = Join-Path $Payload 'BF2_Patch_1.50.exe'
$HubSetup = Join-Path $Payload 'bf2hub-client-setup.exe'
$GameFolderPayload = Join-Path $Payload 'game'   # optional: a ready reference copy of the game folder
$AixPayload        = Join-Path $Payload 'aix2'   # optional: the contents of mods\aix2 from AIX 2.0

function Log($msg) {
    $line = '{0:HH:mm:ss}  {1}' -f (Get-Date), $msg
    Write-Host $line
    try { Add-Content -Path $LogFile -Value $line } catch { }
}
function Step($title) { Write-Host ''; Write-Host "=== $title ===" -ForegroundColor Cyan; Log $title }
function Fail($msg) {
    Write-Host ''; Write-Host "PROBLEM: $msg" -ForegroundColor Red
    Log "FAILED: $msg"
    Write-Host "A log is saved at $LogFile"
    if ($OnWindows) { Read-Host 'Press Enter to close' | Out-Null }
    exit 1
}
function Ask-YesNo($question) {
    while ($true) {
        $a = (Read-Host "$question [Y/N]").Trim().ToUpper()
        if ($a -eq 'Y') { return $true }
        if ($a -eq 'N') { return $false }
    }
}

# ---------------------------------------------------------------- 1. self-update
function Update-Scripts {
    $before = (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git -and (Test-Path (Join-Path $Root '.git'))) {
        Log 'Updating the installer scripts with git pull...'
        $out = & git -C $Root pull --ff-only 2>&1
        $out | ForEach-Object { Log "  git: $_" }
        if ($LASTEXITCODE -ne 0) { Log 'git pull did not succeed; continuing with the scripts already here.' }
    } else {
        Log 'Downloading the latest installer scripts from GitHub...'
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $zip = Join-Path $TempDir 'bf2-easy-setup.zip'
            $tmp = Join-Path $TempDir 'bf2-easy-setup-update'
            Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/$Repo/zip/refs/heads/$Branch" -OutFile $zip
            if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
            Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
            $src = (Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1).FullName
            Get-ChildItem -LiteralPath $src -Recurse -File | ForEach-Object {
                $rel = $_.FullName.Substring($src.Length).TrimStart('\', '/')
                if ($rel -match '^Payload([\\/]|$)') { return }   # the payload is never touched
                $dst = Join-Path $Root $rel
                New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
                Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
            }
            Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
            Log 'Scripts and manifest are up to date.'
        } catch {
            Log "Could not download updates ($($_.Exception.Message)); continuing with the scripts already here."
        }
    }
    return ((Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash -ne $before)
}

# ---------------------------------------------------------------- manifest
function Read-Manifest {
    if (-not (Test-Path -LiteralPath $Manifest)) { Fail "The manifest is missing ($Manifest). Download the project again from https://github.com/$Repo" }
    foreach ($l in Get-Content -LiteralPath $Manifest) {
        if ($l -match '^\s*(#|$)') { continue }
        $c = $l -split "`t"
        if ($c.Count -lt 5) { continue }
        [pscustomobject]@{ Component = $c[0]; Source = $c[1]; Size = [int64]$c[2]; Sha256 = $c[3].ToUpper(); Path = $c[4] }
    }
}

# Checks one component. Returns one object per path: Status ok | missing | changed | bf2hub
function Test-Component($dir, $rows, $component) {
    $groups = $rows | Where-Object { $_.Component -eq $component } | Group-Object Path
    $total = @($groups).Count; $i = 0
    foreach ($g in $groups) {
        $i++
        if ($i % 50 -eq 0) { Write-Progress -Activity "Checking $component files" -Status "$i of $total" -PercentComplete ($i * 100 / $total) }
        $full = Join-Path $dir ($g.Name -replace '/', '\')
        $primary = $g.Group | Where-Object { $_.Source -ne 'bf2hub' } | Select-Object -First 1
        if (-not $primary) { $primary = $g.Group[0] }
        $status = 'ok'
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
            $status = 'missing'
        } else {
            $len = (Get-Item -LiteralPath $full).Length
            $hash = $null
            if (@($g.Group.Size) -contains $len) { $hash = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash }
            if (-not ($hash -and (@($g.Group.Sha256) -contains $hash))) {
                $hubManaged = (@($g.Group.Source) -contains 'bf2hub') -and (Test-Path -LiteralPath "$full.patchlog.bf2hub")
                if ($hubManaged) { $status = 'bf2hub' } else { $status = 'changed' }
            }
        }
        [pscustomobject]@{ Path = $g.Name; Source = $primary.Source; Sha256 = $primary.Sha256; Status = $status }
    }
    Write-Progress -Activity "Checking $component files" -Completed
}

function Show-Summary($label, $results) {
    $bad = @($results | Where-Object { $_.Status -in 'missing', 'changed' })
    $hub = @($results | Where-Object { $_.Status -eq 'bf2hub' })
    Log ("{0}: {1} files checked, {2} OK, {3} missing, {4} changed{5}" -f $label, @($results).Count,
        @($results | Where-Object { $_.Status -eq 'ok' }).Count, @($bad | Where-Object { $_.Status -eq 'missing' }).Count,
        @($bad | Where-Object { $_.Status -eq 'changed' }).Count, $(if ($hub.Count) { ", $($hub.Count) patched by BF2Hub (kept)" } else { '' }))
    $bad | Select-Object -First 15 | ForEach-Object { Log "   $($_.Status): $($_.Path)  [from $($_.Source)]" }
    if ($bad.Count -gt 15) { Log "   ... and $($bad.Count - 15) more (see the log)"; $bad | Select-Object -Skip 15 | ForEach-Object { Add-Content $LogFile "   $($_.Status): $($_.Path)" } }
    return $bad
}

# Copies files straight from a reference folder in the payload when one is present.
# Returns the results that could NOT be fixed this way.
function Restore-FromFolder($dir, $bad, $folder, $stripPrefix) {
    if (-not (Test-Path -LiteralPath $folder)) { return $bad }
    $left = @()
    foreach ($b in $bad) {
        $rel = $b.Path
        if ($stripPrefix) { $rel = $rel.Substring($stripPrefix.Length) }
        $src = Join-Path $folder ($rel -replace '/', '\')
        if ((Test-Path -LiteralPath $src) -and ((Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash -eq $b.Sha256)) {
            $dst = Join-Path $dir ($b.Path -replace '/', '\')
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
            Copy-Item -LiteralPath $src -Destination $dst -Force
            Log "   restored $($b.Path)"
        } else { $left += $b }
    }
    return $left
}

# ---------------------------------------------------------------- Windows helpers
function Get-RegisteredDir {
    if (-not $OnWindows) { return $null }
    # The install is identified by the registry and its folder, never by individual game files, so a
    # damaged or partly deleted game is repaired in place instead of being installed a second time.
    try { $d = (Get-ItemProperty -Path $RegKey -Name InstallDir -ErrorAction Stop).InstallDir } catch { return $null }
    if ($d -and (Test-Path -LiteralPath $d -PathType Container)) { return $d.TrimEnd('\') }
    return $null
}
$script:Dvd = $null
function Mount-Dvd {
    if ($script:Dvd) { return $script:Dvd }
    if (-not (Test-Path -LiteralPath $Iso)) { Fail "The DVD image is missing: $Iso. Put Battlefield2_DVD.iso in the Payload folder and run this again." }
    if ((Get-Item -LiteralPath $Iso).Length -ne 4901634048) { Fail "The DVD image has the wrong size and looks damaged: $Iso" }
    $img = Get-DiskImage -ImagePath $Iso -ErrorAction SilentlyContinue
    if (-not $img -or -not $img.Attached) { $img = Mount-DiskImage -ImagePath $Iso -PassThru }
    $letter = $null
    for ($i = 0; $i -lt 30 -and -not $letter; $i++) {
        Start-Sleep -Milliseconds 500
        $letter = ($img | Get-Volume -ErrorAction SilentlyContinue | Where-Object DriveLetter | Select-Object -First 1).DriveLetter
    }
    if (-not $letter) { Fail 'Windows could not mount the DVD image. Right-click Battlefield2_DVD.iso, choose Mount, then run this again.' }
    $script:Dvd = "${letter}:\"
    Log "DVD image mounted as $($script:Dvd) (no disc needed)"
    return $script:Dvd
}
function Dismount-Dvd {
    if ($script:Dvd) { try { Dismount-DiskImage -ImagePath $Iso | Out-Null; Log 'DVD image unmounted.' } catch { } ; $script:Dvd = $null }
}
# EA's setup.exe hands off to helper processes and exits early, so wait for those too.
function Wait-Installer($proc, $label) {
    Log "Waiting for $label to finish..."
    $proc.WaitForExit()
    $quiet = 0
    while ($quiet -lt 5) {
        Start-Sleep -Seconds 2
        $busy = Get-Process -ErrorAction SilentlyContinue | Where-Object {
            $_.Id -ne $PID -and (
                $_.Name -match '^(IKernel|ISBEW64|IsUninst|setup|_INS\d+|_ISDel|BF2_Patch_1\.50|BF2 Patch 1\.41)$' -or
                ($_.Path -and $_.Path -like "$env:TEMP*" -and $_.Name -notmatch '^(powershell|pwsh|conhost|cmd|git)$')) }
        if ($busy) { $quiet = 0 } else { $quiet++ }
    }
    Log "$label has closed."
}
function Run-Base($dvd, $repair) {
    if ($repair) {
        Write-Host 'EA''s installer opens in maintenance mode. Choose REPAIR (not Remove), keep the same folder.'
    } else {
        Write-Host 'EA''s installer will open now:'
        Write-Host '  - type YOUR OWN Battlefield 2 CD key when asked'
        Write-Host '  - keep the default install folder'
        Write-Host '  - untick PunkBuster and GameSpy Arcade if offered'
    }
    Write-Host '  - if it offers to restart, choose "No, I will restart later"'
    $p = Start-Process -FilePath (Join-Path $dvd 'installers\BF2\setup.exe') -WorkingDirectory (Join-Path $dvd 'installers\BF2') -PassThru
    Wait-Installer $p 'the Battlefield 2 installer'
}
function Run-141($dvd) {
    Write-Host 'Official 1.41 patch: click Next / Finish. Choose "No, restart later" if asked.'
    $p = Start-Process -FilePath (Join-Path $dvd 'installers\BF2 Patch 1.41.exe') -WorkingDirectory (Join-Path $dvd 'installers') -PassThru
    Wait-Installer $p 'the 1.41 patch'
}
function Run-150 {
    if (-not (Test-Path -LiteralPath $Patch150)) { Fail "The 1.50 patch is missing: $Patch150. Put BF2_Patch_1.50.exe in the Payload folder and run this again." }
    if ((Get-Item -LiteralPath $Patch150).Length -ne 2067515943) { Fail "The 1.50 patch has the wrong size and looks damaged: $Patch150" }
    Write-Host 'Official 1.50 patch: click Next / Finish (choose Repair or Reinstall if it asks). Choose "No, restart later" if asked.'
    $p = Start-Process -FilePath $Patch150 -WorkingDirectory $Payload -PassThru
    Wait-Installer $p 'the 1.50 patch'
}

# ---------------------------------------------------------------- BF2Hub
function Get-HubInstall {
    $roots = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $e = Get-ItemProperty $roots -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'BF2Hub*' } | Select-Object -First 1
    $exe = Join-Path ${env:ProgramFiles(x86)} 'BF2Hub Client\bf2hub.exe'
    if ($e -and $e.InstallLocation) { $exe = Join-Path $e.InstallLocation 'bf2hub.exe' }
    if (-not (Test-Path -LiteralPath $exe)) { return $null }
    $v = $e.DisplayVersion
    if (-not $v) { $v = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion }
    [pscustomobject]@{ Exe = $exe; Version = $v }
}
function To-Version($s) { try { return [version](($s -replace '[^0-9.]', '').Trim('.')) } catch { return [version]'0.0' } }
function Ensure-BF2Hub($gameDir) {
    Step 'Online play: BF2Hub client'
    if (-not (Test-Path -LiteralPath $HubSetup)) { Log "BF2Hub installer not in the payload ($HubSetup); skipping. LAN play still works."; return }
    if ((Get-FileHash -LiteralPath $HubSetup -Algorithm SHA1).Hash -ne '91BB4F5FCC0481F57D72231CCC7D5E8FB676401D') { Log 'The BF2Hub installer in the payload does not match its published checksum; not running it.'; return }
    $have = Get-HubInstall
    $payloadVer = (Get-Item -LiteralPath $HubSetup).VersionInfo.ProductVersion
    if ($have) { Log "BF2Hub is installed (version $($have.Version)); payload installer is version $payloadVer." }
    $needInstall = (-not $have) -or ((To-Version $have.Version) -lt (To-Version $payloadVer))
    if ($needInstall) {
        if ($VerifyOnly) { Log 'BF2Hub needs to be installed or updated (not done: -VerifyOnly).'; return }
        Log 'Installing BF2Hub silently...'
        $p = Start-Process -FilePath $HubSetup -ArgumentList '/S' -PassThru
        $p.WaitForExit()
        Log "BF2Hub installer finished (exit code $($p.ExitCode))."
        $have = Get-HubInstall
    } else {
        Log 'BF2Hub is present and current. (The BF2Hub client also updates itself.)'
    }
    # BF2Hub must (re)patch BF2.exe when there is no patch log, or when BF2.exe is the stock 1.50 file
    # again (for example after a repair or after the 1.50 patch ran again).
    $stock = ($script:Rows | Where-Object { $_.Component -eq 'bf2' -and $_.Source -eq 'p150' -and $_.Path -eq 'BF2.exe' } | Select-Object -First 1).Sha256
    $exe = Join-Path $gameDir 'BF2.exe'
    $log = Join-Path $gameDir 'BF2.exe.patchlog.bf2hub'
    $isStock = (Test-Path -LiteralPath $exe) -and ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -eq $stock)
    if ($have -and ((-not (Test-Path -LiteralPath $log)) -or $isStock)) {
        if ($VerifyOnly) { Log 'BF2Hub has not patched BF2.exe (not started: -VerifyOnly).'; return }
        Log 'Starting the BF2Hub client once so it patches the game for online play...'
        Remove-Item -LiteralPath $log, (Join-Path $gameDir 'BF2_w32ded.exe.patchlog.bf2hub') -ErrorAction SilentlyContinue
        Start-Process -FilePath $have.Exe | Out-Null
    }
}

# ---------------------------------------------------------------- AIX 2.0 (optional)
# Payload, either form:
#   Payload\aix2\                     a copy of mods\aix2 from a machine that has AIX 2.0 (no installer needed)
#   Payload\AIX_2.0_CORE_MOD.exe and Payload\aix_2.0_core_maps.exe   the two official installers (core mod first, then maps)
function Run-AIXInstallers($gameDir) {
    $core = Join-Path $Payload 'AIX_2.0_CORE_MOD.exe'
    $maps = Join-Path $Payload 'aix_2.0_core_maps.exe'
    if (-not ((Test-Path -LiteralPath $core) -and (Test-Path -LiteralPath $maps)) -or -not $OnWindows) { return $false }
    Write-Host "AIX 2.0 setup opens twice (core mod, then maps). Install both into this Battlefield 2 folder: $gameDir"
    Wait-Installer (Start-Process -FilePath $core -WorkingDirectory $Payload -PassThru) 'the AIX 2.0 core mod installer'
    Wait-Installer (Start-Process -FilePath $maps -WorkingDirectory $Payload -PassThru) 'the AIX 2.0 core maps installer'
    return (Test-Path -LiteralPath (Join-Path $gameDir 'mods\aix2'))
}
function Ensure-AIX($gameDir, $rows) {
    $aixRows = @($rows | Where-Object Component -eq 'aix2')
    $aixDir = Join-Path $gameDir 'mods\aix2'
    $haveInstallers = Test-Path -LiteralPath (Join-Path $Payload 'AIX_2.0_CORE_MOD.exe')
    $wanted = (Test-Path -LiteralPath $AixPayload) -or $haveInstallers -or (Test-Path -LiteralPath $aixDir)
    if (-not $wanted) { return }
    Step 'Optional component: AIX 2.0 co-op bot mod (mods\aix2)'
    if ($aixRows.Count -eq 0) {
        Log 'The AIX 2.0 file list is not published in the manifest yet (see README: publish it once from a clean install).'
        if (-not (Test-Path -LiteralPath $aixDir) -and -not $VerifyOnly) {
            if (Test-Path -LiteralPath $AixPayload) {
                Log 'Copying AIX 2.0 from Payload\aix2 ...'
                New-Item -ItemType Directory -Force -Path $aixDir | Out-Null
                Copy-Item -Path (Join-Path $AixPayload '*') -Destination $aixDir -Recurse -Force
            } elseif (-not (Run-AIXInstallers $gameDir)) {
                Log 'AIX 2.0 is not installed. Put AIX_2.0_CORE_MOD.exe and aix_2.0_core_maps.exe (or a Payload\aix2 folder) in Payload.'
            }
        }
        return
    }
    $res = @(Test-Component $gameDir $rows 'aix2')
    $bad = @(Show-Summary 'AIX 2.0' $res)
    if ($bad.Count -eq 0 -or $VerifyOnly) { return }
    $bad = @(Restore-FromFolder $gameDir $bad $AixPayload 'mods/aix2/')
    if ($bad.Count -gt 0 -and (Run-AIXInstallers $gameDir)) {
        $bad = @(Test-Component $gameDir $rows 'aix2' | Where-Object { $_.Status -in 'missing', 'changed' })
    }
    if ($bad.Count -gt 0) { Log "AIX 2.0: $($bad.Count) files could not be restored. Put the AIX 2.0 payload in Payload and run this again." }
    else { Log 'AIX 2.0 is complete and matches the manifest.' }
}

# ---------------------------------------------------------------- LAN co-op defaults and firewall
# Merges lan\coop-defaults.con into every game profile so whoever hosts gets the same bot-filled co-op game.
function Apply-CoopDefaults {
    $defs = Join-Path (Join-Path $Root 'lan') 'coop-defaults.con'
    if (-not (Test-Path -LiteralPath $defs) -or $VerifyOnly) { return }
    $values = [ordered]@{}
    foreach ($l in Get-Content -LiteralPath $defs) {
        if ($l -match '^\s*rem\b' -or $l -notmatch '^(\S+)\s+(.*)$') { continue }
        $values[$Matches[1]] = $Matches[2]
    }
    $profilesRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Battlefield 2\Profiles'
    $files = @(Get-ChildItem -Path (Join-Path $profilesRoot '*\ServerSettings.con') -ErrorAction SilentlyContinue)
    Step 'LAN co-op defaults (bots fill both teams when you host)'
    if ($files.Count -eq 0) { Log 'No game profile yet. Start the game once, create your profile, then run this installer again.'; return }
    foreach ($f in $files) {
        $lines = [System.Collections.Generic.List[string]](Get-Content -LiteralPath $f.FullName)
        $seen = @{}
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '^(\S+)\s' -and $values.Contains($Matches[1])) { $lines[$i] = "$($Matches[1]) $($values[$Matches[1]])"; $seen[$Matches[1]] = $true }
        }
        foreach ($k in $values.Keys) { if (-not $seen[$k]) { $lines.Add("$k $($values[$k])") } }
        Set-Content -LiteralPath $f.FullName -Value $lines -Encoding ASCII
    }
    Log "Applied to $($files.Count) profile(s): max players $($values['GameServerSettings.setMaxPlayers']), co-op bots $($values['GameServerSettings.setCoopBotCount'])."
}
function Ensure-Firewall($gameDir) {
    if ($VerifyOnly) { return }
    $exe = Join-Path $gameDir 'BF2.exe'
    try {
        if (-not (Get-NetFirewallRule -DisplayName 'Battlefield 2 (LAN)' -ErrorAction SilentlyContinue)) {
            New-NetFirewallRule -DisplayName 'Battlefield 2 (LAN)' -Direction Inbound -Program $exe -Action Allow -Profile Private, Domain | Out-Null
            Log 'Windows Firewall: allowed Battlefield 2 on private and domain networks (for hosting LAN games).'
        }
    } catch { Log "Could not add the firewall rule ($($_.Exception.Message)). Windows will ask the first time you host; choose Allow." }
}

# ================================================================ main
Write-Host 'Battlefield 2 Complete Collection - Easy Setup (install and update)' -ForegroundColor Green
$ver = Get-Content -LiteralPath (Join-Path $Root 'manifest\VERSION') -ErrorAction SilentlyContinue
Log "Easy Setup started from $Root (manifest version $ver)"

if (-not $NoSelfUpdate) {
    Step 'Updating this installer'
    if (Update-Scripts) {
        Log 'The installer itself was updated; restarting it with the new version.'
        $args2 = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-NoSelfUpdate')
        if ($VerifyOnly) { $args2 += '-VerifyOnly' }
        if ($InstallDir) { $args2 += @('-InstallDir', $InstallDir) }
        $exe = (Get-Process -Id $PID).Path
        & $exe @args2
        exit $LASTEXITCODE
    }
}

$rows = @(Read-Manifest)
$script:Rows = $rows
Log "Manifest lists $(@($rows | Where-Object Component -eq 'bf2' | Select-Object -ExpandProperty Path -Unique).Count) game files."

# Find the ONE install. Never install a second copy.
$dir = $InstallDir
if (-not $dir) { $dir = Get-RegisteredDir }
if (-not $dir -and $OnWindows -and (Test-Path (Join-Path $DefaultDir 'mods\bf2'))) { $dir = $DefaultDir }

Step 'Battlefield 2 game files'
if (-not $dir) {
    if ($VerifyOnly -or -not $OnWindows) { Fail 'Battlefield 2 is not installed on this PC yet. Run the installer without -VerifyOnly to install it.' }
    Log 'Battlefield 2 is not installed yet: doing the first install (base game, 1.41, 1.50).'
    $dvd = Mount-Dvd
    Run-Base $dvd $false
    $dir = Get-RegisteredDir
    if (-not $dir) { Dismount-Dvd; Fail 'Battlefield 2 does not appear to be installed (the installer may have been cancelled). Run this again to retry.' }
    Run-141 $dvd
    Run-150
    Log "Installed in $dir"
} else {
    Log "Using the existing install: $dir"
}

$results = @(Test-Component $dir $rows 'bf2')
$bad = @(Show-Summary 'Game files' $results)
if ($bad.Count -gt 0 -and -not $VerifyOnly) {
    Step 'Restoring missing or changed game files'
    $bad = @(Restore-FromFolder $dir $bad $GameFolderPayload $null)   # fast path when a reference folder exists
    if ($bad.Count -gt 0) {
        if (-not $OnWindows) { Fail "$($bad.Count) files need the official Windows installers to restore them." }
        $needBase = @($bad | Where-Object { $_.Source -in 'base', 'p141' }).Count -gt 0
        if ($needBase) {
            Log 'Some base-game files are missing or damaged: running EA''s repair, then 1.41 and 1.50 again.'
            $dvd = Mount-Dvd
            Run-Base $dvd $true
            Run-141 $dvd
            Run-150
        } else {
            Log 'Only 1.50 files are missing or damaged: running the 1.50 patch again.'
            Run-150
        }
        $results = @(Test-Component $dir $rows 'bf2')
        $bad = @(Show-Summary 'Game files after repair' $results)
        if ($bad.Count -gt 0) { Log 'Some files are still not right. Run this again; if it keeps happening, check the log and the README troubleshooting section.' }
    }
}
Dismount-Dvd

if ($OnWindows) { Ensure-BF2Hub $dir; Ensure-Firewall $dir }
Ensure-AIX $dir $rows
if ($OnWindows) { Apply-CoopDefaults }

if ($OnWindows -and -not $VerifyOnly) {
    Step 'Desktop shortcut'
    $w = 1920; $h = 1080
    try {
        $vc = Get-CimInstance Win32_VideoController | Where-Object { $_.CurrentHorizontalResolution -gt 0 } | Select-Object -First 1
        if ($vc) { $w = [int]$vc.CurrentHorizontalResolution; $h = [int]$vc.CurrentVerticalResolution }
    } catch { }
    $launchArgs = "+menu 1 +fullscreen 1 +szx $w +szy $h"
    $lnk = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Battlefield 2.lnk'
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $s.TargetPath = Join-Path $dir 'BF2.exe'; $s.Arguments = $launchArgs; $s.WorkingDirectory = $dir
    $s.IconLocation = (Join-Path $dir 'BF2.exe') + ',0'; $s.Description = 'Battlefield 2 (1.50, widescreen)'
    $s.Save()
    Log "Shortcut: $lnk -> BF2.exe $launchArgs"
    if (Test-Path -LiteralPath (Join-Path $dir 'mods\aix2')) {
        $lnk2 = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Battlefield 2 AIX Co-op.lnk'
        $s2 = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk2)
        $s2.TargetPath = Join-Path $dir 'BF2.exe'; $s2.Arguments = "+modPath mods/aix2 $launchArgs"; $s2.WorkingDirectory = $dir
        $s2.IconLocation = (Join-Path $dir 'BF2.exe') + ',0'; $s2.Description = 'Battlefield 2 with the AIX 2.0 co-op bot mod'
        $s2.Save()
        Log "Shortcut: $lnk2 -> BF2.exe +modPath mods/aix2 $launchArgs"
    }
}

Write-Host ''
if ($bad.Count -eq 0) { Write-Host 'Battlefield 2 is installed and up to date. No restart is needed.' -ForegroundColor Green }
Write-Host 'Run this installer again any time to update in place; it never makes a second copy of the game.'
Write-Host "Log: $LogFile"
if ($OnWindows) { Read-Host 'Press Enter to close' | Out-Null }
