# Battlefield 2 Complete Collection - Easy Setup for Windows (installer and in-place updater)
# https://github.com/dev2go265/bf2-easy-setup
#
# Run it once to install. Run it again any time to update in place:
#   1. it updates its own scripts from GitHub (git pull, or a download if git is not installed)
#   2. it checks the installed game against manifest/manifest.tsv (size + SHA-256 per file): the game must be
#      1:1 the known-good game, so every listed file must match its hash exactly, and files that are not part
#      of the known-good game are moved out of the game folder
#   3. files that are missing or changed are restored from the known-good game folder (Payload\game, or the
#      Mac package's Payload\game next to this folder on the drive), else from EA's installers and patches
#   4. it installs AIX 2.0 (co-op bots) the same way, sets the LAN co-op defaults, the firewall rule and the
#      desktop shortcuts (which check GitHub for updates every time you play)
# It always works on the one existing install (found through the registry) and never makes a second copy of
# the game. It never restarts the PC. No CD key is stored anywhere in this project: EA's own installer asks
# each person for their own key. Replaced and extra files are moved (not deleted) to
# Public Documents\BF2 Easy Setup removed files.
#
# Switches: -VerifyOnly   only report, change nothing
#           -NoSelfUpdate skip step 1
#           -InstallDir   check this folder instead of the registered install (advanced)
#           -Payload      use this Payload folder
#           -QuickCheck   fast check for the play shortcut (sizes, dates, extra files): exit 0 clean, 3 needs a full check
#           -PlayUpdate   run from the play shortcut: no first install, no installers, closes by itself when done

param(
    [switch]$VerifyOnly,
    [switch]$NoSelfUpdate,
    [string]$InstallDir,
    [string]$Payload,
    [switch]$QuickCheck,
    [switch]$PlayUpdate
)

$ErrorActionPreference = 'Stop'
$Repo     = 'dev2go265/bf2-easy-setup'
$Branch   = 'main'
$Root     = Split-Path -Parent $PSScriptRoot
$Manifest = Join-Path (Join-Path $Root 'manifest') 'manifest.tsv'
$OnWindows = ($env:OS -eq 'Windows_NT')
$TempDir  = [IO.Path]::GetTempPath()
$LogFile  = Join-Path $TempDir 'BF2-EasySetup.log'
$RegKey   = 'HKLM:\SOFTWARE\WOW6432Node\Electronic Arts\EA Games\Battlefield 2'
$DefaultDir = 'C:\Program Files (x86)\EA Games\Battlefield 2'
$ProgData = $env:ProgramData; if (-not $ProgData) { $ProgData = $TempDir }
$App      = Join-Path $ProgData 'BF2 Easy Setup'      # local copy of these scripts + state, used by the play shortcuts
$AppS     = Join-Path $App 'scripts'
$StateFile    = Join-Path $App 'state.txt'
$VerifiedFile = Join-Path $App 'verified.tsv'
$ResultFile   = Join-Path $App 'last-result.txt'
$PublicDocs = Join-Path $(if ($env:PUBLIC) { $env:PUBLIC } else { $TempDir }) 'Documents'
$RemovedRoot = Join-Path $PublicDocs 'BF2 Easy Setup removed files'

function Get-State($key) {
    if (-not (Test-Path -LiteralPath $StateFile)) { return $null }
    foreach ($l in Get-Content -LiteralPath $StateFile) { if ($l -like "$key=*") { return $l.Substring($key.Length + 1) } }
    return $null
}
# Payload: -Payload, else Payload next to the scripts, else the one recorded at the last successful run
if (-not $Payload) {
    $Payload = Join-Path $Root 'Payload'
    if (-not (Test-Path -LiteralPath $Payload)) { $p = Get-State 'payload'; if ($p) { $Payload = $p } }
}
$Iso      = Join-Path $Payload 'Battlefield2_DVD.iso'
$Patch150 = Join-Path $Payload 'BF2_Patch_1.50.exe'
# The known-good game folder: Payload\game, or the Mac package's Payload\game next to this folder (same drive).
$MacPayload = Join-Path (Split-Path -Parent (Split-Path -Parent $Payload)) 'Battlefield 2 Easy Setup for Mac\Payload'
function First-Folder($names) { foreach ($n in $names) { if ($n -and (Test-Path -LiteralPath $n -PathType Container)) { return $n } } ; return $null }
$GameFolderPayload = First-Folder @((Join-Path $Payload 'game'), (Join-Path $MacPayload 'game'))
$AixPayload        = First-Folder @((Join-Path $Payload 'aix2'), (Join-Path $MacPayload 'aix2'))

function Log($msg) {
    $line = '{0:HH:mm:ss}  {1}' -f (Get-Date), $msg
    if (-not $QuickCheck) { Write-Host $line }
    try { Add-Content -Path $LogFile -Value $line } catch { }
}
function Step($title) { if (-not $QuickCheck) { Write-Host ''; Write-Host "=== $title ===" -ForegroundColor Cyan }; Log $title }
function Set-Result($text) { try { New-Item -ItemType Directory -Force -Path $App | Out-Null; Set-Content -LiteralPath $ResultFile -Value $text -Encoding ASCII } catch { } }
function Fail($msg) {
    Write-Host ''; Write-Host "PROBLEM: $msg" -ForegroundColor Red
    Log "FAILED: $msg"
    Set-Result "failed: $msg"
    Write-Host "A log is saved at $LogFile"
    if ($OnWindows) { Read-Host 'Press Enter to close' | Out-Null }
    exit 1
}

# ---------------------------------------------------------------- 1. self-update
function Get-RootCommit {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git -and (Test-Path (Join-Path $Root '.git'))) { try { return (& git -C $Root rev-parse HEAD 2>$null) } catch { } }
    $c = Join-Path $Root '.commit'
    if (Test-Path -LiteralPath $c) { return (Get-Content -LiteralPath $c -TotalCount 1).Trim() }
    return ''
}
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
            $sha = ''
            try { $sha = ([string](Invoke-RestMethod -UseBasicParsing -TimeoutSec 15 -Headers @{ Accept = 'application/vnd.github.sha' } -Uri "https://api.github.com/repos/$Repo/commits/$Branch")).Trim() } catch { }
            if ($sha -notmatch '^[0-9a-f]{40}$') { $sha = '' }
            $ref = $(if ($sha) { $sha } else { "refs/heads/$Branch" })
            $zip = Join-Path $TempDir 'bf2-easy-setup.zip'
            $tmp = Join-Path $TempDir 'bf2-easy-setup-update'
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 -Uri "https://codeload.github.com/$Repo/zip/$ref" -OutFile $zip
            if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
            Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
            $src = (Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1).FullName
            Get-ChildItem -LiteralPath $src -Recurse -File | ForEach-Object {
                $rel = $_.FullName.Substring($src.Length).TrimStart('\', '/')
                if ($rel -match '^(Payload|\.git)([\\/]|$)') { return }   # the payload is never touched
                $dst = Join-Path $Root $rel
                New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
                Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
            }
            Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
            $cf = Join-Path $Root '.commit'
            if ($sha) { Set-Content -LiteralPath $cf -Value $sha -Encoding ASCII } else { Remove-Item -LiteralPath $cf -ErrorAction SilentlyContinue }
            Log "Scripts and manifest are up to date (commit $($sha.Substring(0, [Math]::Min(7, $sha.Length))))."
        } catch {
            Log "Could not download updates ($($_.Exception.Message)); continuing with the scripts already here."
        }
    }
    return ((Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash -ne $before)
}

# ---------------------------------------------------------------- manifest
# Rows: component, source, size, sha256, path. Component "allow" rows are patterns for files the game itself
# writes while running; they are not part of the known-good game and are left alone.
function Read-Manifest {
    if (-not (Test-Path -LiteralPath $Manifest)) { Fail "The manifest is missing ($Manifest). Download the project again from https://github.com/$Repo" }
    foreach ($l in Get-Content -LiteralPath $Manifest) {
        if ($l -match '^\s*(#|$)') { continue }
        $c = $l -split "`t"
        if ($c.Count -lt 5) { continue }
        [pscustomobject]@{ Component = $c[0]; Source = $c[1]; Size = [int64]$c[2]; Sha256 = $c[3].ToUpper(); Path = $c[4] }
    }
}

# Checks one component. Returns one object per path: Status ok | missing | changed
function Test-Component($dir, $rows, $component) {
    $groups = $rows | Where-Object { $_.Component -eq $component } | Group-Object Path
    $total = @($groups).Count; $i = 0
    foreach ($g in $groups) {
        $i++
        if ($i % 50 -eq 0) { Write-Progress -Activity "Checking $component files" -Status "$i of $total" -PercentComplete ($i * 100 / $total) }
        $full = Join-Path $dir ($g.Name -replace '/', '\')
        $primary = $g.Group[0]
        $status = 'ok'
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
            $status = 'missing'
        } else {
            $len = (Get-Item -LiteralPath $full).Length
            $hash = $null
            if (@($g.Group.Size) -contains $len) { $hash = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash }
            if (-not ($hash -and (@($g.Group.Sha256) -contains $hash))) { $status = 'changed' }
        }
        [pscustomobject]@{ Path = $g.Name; Source = $primary.Source; Sha256 = $primary.Sha256; Status = $status }
    }
    Write-Progress -Activity "Checking $component files" -Completed
}

function Show-Summary($label, $results) {
    $bad = @($results | Where-Object { $_.Status -in 'missing', 'changed' })
    Log ("{0}: {1} files checked, {2} match the known-good game, {3} missing, {4} changed" -f $label, @($results).Count,
        @($results | Where-Object { $_.Status -eq 'ok' }).Count, @($bad | Where-Object { $_.Status -eq 'missing' }).Count,
        @($bad | Where-Object { $_.Status -eq 'changed' }).Count)
    $bad | Select-Object -First 15 | ForEach-Object { Log "   $($_.Status): $($_.Path)  [from $($_.Source)]" }
    if ($bad.Count -gt 15) { Log "   ... and $($bad.Count - 15) more (see the log)"; $bad | Select-Object -Skip 15 | ForEach-Object { Add-Content $LogFile "   $($_.Status): $($_.Path)" } }
    return $bad
}

# Moves a file out of the game folder into the removed-files folder (keeps its relative path). Never deletes.
$script:Removed = $null
function Move-Out($dir, $rel) {
    if (-not $script:Removed) { $script:Removed = Join-Path $RemovedRoot (Get-Date -Format 'yyyy-MM-dd_HHmmss') }
    $dst = Join-Path $script:Removed ($rel -replace '/', '\')
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
    Move-Item -LiteralPath (Join-Path $dir ($rel -replace '/', '\')) -Destination $dst -Force
}

# Copies files straight from a known-good folder. Changed files are moved out first (kept), unless more than
# 50 changed at once (then they are overwritten, so the removed-files folder never becomes a second game copy).
# Returns the results that could NOT be fixed this way.
function Restore-FromFolder($dir, $bad, $folder, $stripPrefix) {
    if (-not $folder -or -not (Test-Path -LiteralPath $folder)) { return $bad }
    $keep = @($bad | Where-Object { $_.Status -eq 'changed' }).Count -le 50
    $left = @()
    foreach ($b in $bad) {
        $rel = $b.Path
        if ($stripPrefix) { $rel = $rel.Substring($stripPrefix.Length) }
        $src = Join-Path $folder ($rel -replace '/', '\')
        if ((Test-Path -LiteralPath $src) -and ((Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash -eq $b.Sha256)) {
            $dst = Join-Path $dir ($b.Path -replace '/', '\')
            if ($keep -and (Test-Path -LiteralPath $dst)) { Move-Out $dir $b.Path }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
            Copy-Item -LiteralPath $src -Destination $dst -Force
            Log "   restored $($b.Path)"
        } else { $left += $b }
    }
    return $left
}

# Files in the game folder that are not part of the known-good game (and not runtime files the game writes).
function Find-Extras($dir) {
    $managed = @{}
    foreach ($r in $script:Rows) { if ($r.Component -ne 'allow') { $managed[$r.Path.ToLower()] = $true } }
    $allow = @($script:Rows | Where-Object Component -eq 'allow' | ForEach-Object { $_.Path.ToLower() })
    $base = (Resolve-Path -LiteralPath $dir).Path.TrimEnd('\') + '\'
    foreach ($f in Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue) {
        $rel = $f.FullName.Substring($base.Length) -replace '\\', '/'
        $l = $rel.ToLower()
        if ($managed.ContainsKey($l)) { continue }
        if (-not $script:AixPublished -and $l -like 'mods/aix2/*') { continue }
        $skip = $false; foreach ($p in $allow) { if ($l -like $p) { $skip = $true; break } }
        if (-not $skip) { $rel }
    }
}

# Size and modification time of every checked file, so the play shortcut can see changes in a second.
function Get-ManifestSum { return (Get-FileHash -LiteralPath $Manifest -Algorithm SHA256).Hash }
function Write-Verified($dir) {
    New-Item -ItemType Directory -Force -Path $App | Out-Null
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("# manifest $(Get-ManifestSum)")
    foreach ($p in ($script:Rows | Where-Object Component -ne 'allow' | Select-Object -ExpandProperty Path -Unique)) {
        $f = Join-Path $dir ($p -replace '/', '\')
        if (Test-Path -LiteralPath $f -PathType Leaf) { $i = Get-Item -LiteralPath $f; $lines.Add("$p`t$($i.Length)`t$($i.LastWriteTimeUtc.Ticks)") }
    }
    [IO.File]::WriteAllLines($VerifiedFile, $lines)
}
function Invoke-QuickCheck($dir) {
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { Write-Host 'Battlefield 2 is not installed.'; return 4 }
    if (-not (Test-Path -LiteralPath $VerifiedFile)) { Write-Host 'The game has not been fully checked on this PC yet.'; return 3 }
    $v = @(Get-Content -LiteralPath $VerifiedFile)
    if ($v[0] -ne "# manifest $(Get-ManifestSum)") { Write-Host 'The file list changed since the last full check.'; return 3 }
    $changed = 0; $seen = @{}
    foreach ($l in ($v | Select-Object -Skip 1)) {
        $c = $l -split "`t"; $seen[$c[0].ToLower()] = $true
        $f = Join-Path $dir ($c[0] -replace '/', '\')
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { $changed++; continue }
        $i = Get-Item -LiteralPath $f
        if ([string]$i.Length -ne $c[1] -or [string]$i.LastWriteTimeUtc.Ticks -ne $c[2]) { $changed++ }
    }
    foreach ($p in ($script:Rows | Where-Object Component -ne 'allow' | Select-Object -ExpandProperty Path -Unique)) { if (-not $seen[$p.ToLower()]) { $changed++ } }
    $extras = @(Find-Extras $dir)
    if ($changed -or $extras.Count) {
        Write-Host "Found $changed game file(s) that are missing or were changed, and $($extras.Count) file(s) that are not part of the known-good game."
        return 3
    }
    return 0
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

# ---------------------------------------------------------------- AIX 2.0 (co-op bot mod, mods\aix2)
# Payload, either form:
#   Payload\aix2\   a copy of the known-good mods\aix2 folder (fast, and the only form that also carries the 1.5 hotfix)
#   Payload\AIX_2.0_CORE_MOD.exe and Payload\AIX_2.0_CORE_MAPS.exe   the two official installers (core mod first, then maps)
function Run-AIXInstallers($gameDir) {
    $core = Join-Path $Payload 'AIX_2.0_CORE_MOD.exe'
    $maps = Join-Path $Payload 'AIX_2.0_CORE_MAPS.exe'
    if ($PlayUpdate -or -not $OnWindows -or -not ((Test-Path -LiteralPath $core) -and (Test-Path -LiteralPath $maps))) { return $false }
    # ModDB's published MD5 hashes of the official installers; anything else is never run.
    if ((Get-FileHash -LiteralPath $core -Algorithm MD5).Hash -ne 'D6CCBDD5996BF7EB1967E738C48E58D1') { Log "$core is not the official file (MD5 differs); not running it."; return $false }
    if ((Get-FileHash -LiteralPath $maps -Algorithm MD5).Hash -ne '505C285AE24DE5778EB310F43CD47E64') { Log "$maps is not the official file (MD5 differs); not running it."; return $false }
    Write-Host "AIX 2.0 setup opens twice (core mod, then maps). Install both into this Battlefield 2 folder: $gameDir"
    Wait-Installer (Start-Process -FilePath $core -WorkingDirectory $Payload -PassThru) 'the AIX 2.0 core mod installer'
    Wait-Installer (Start-Process -FilePath $maps -WorkingDirectory $Payload -PassThru) 'the AIX 2.0 core maps installer'
    return (Test-Path -LiteralPath (Join-Path $gameDir 'mods\aix2'))
}
function Ensure-AIX($gameDir, $rows) {
    $aixDir = Join-Path $gameDir 'mods\aix2'
    if (-not $script:AixPublished) {
        if ((Test-Path -LiteralPath $aixDir) -or $VerifyOnly) { return 0 }
        Step 'AIX 2.0 co-op bot mod (mods\aix2)'
        Log 'The AIX 2.0 file list is not published in the manifest yet (see README).'
        if ($AixPayload) { Log "Copying AIX 2.0 from $AixPayload ..."; New-Item -ItemType Directory -Force -Path $aixDir | Out-Null; Copy-Item -Path (Join-Path $AixPayload '*') -Destination $aixDir -Recurse -Force }
        elseif (-not (Run-AIXInstallers $gameDir)) { Log 'AIX 2.0 is not installed.' }
        return 0
    }
    Step 'AIX 2.0 co-op bot mod (mods\aix2)'
    $bad = @(Show-Summary 'AIX 2.0' @(Test-Component $gameDir $rows 'aix2'))
    if ($bad.Count -eq 0 -or $VerifyOnly) { return $bad.Count }
    $bad = @(Restore-FromFolder $gameDir $bad $AixPayload 'mods/aix2/')
    if ($bad.Count -gt 0 -and (Run-AIXInstallers $gameDir)) {
        $bad = @(Test-Component $gameDir $rows 'aix2' | Where-Object { $_.Status -in 'missing', 'changed' })
        $bad = @(Restore-FromFolder $gameDir $bad $AixPayload 'mods/aix2/')
    }
    if ($bad.Count -gt 0) { Fail "AIX 2.0: $($bad.Count) files are missing or changed and could not be restored (first: $($bad[0].Path)). Put the AIX 2.0 payload (Payload\aix2) in place and run this again." }
    $bad = @(Show-Summary 'AIX 2.0 after repair' @(Test-Component $gameDir $rows 'aix2'))
    return $bad.Count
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
function Write-Shortcuts($gameDir) {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $play = Join-Path $AppS 'windows\Play-BF2.ps1'
    $desk = [Environment]::GetFolderPath('CommonDesktopDirectory')
    $list = @(@{ Name = 'Battlefield 2'; Extra = ''; Desc = 'Battlefield 2 (checks for Easy Setup updates, then starts the game)' })
    if (Test-Path -LiteralPath (Join-Path $gameDir 'mods\aix2')) {
        $list += @{ Name = 'Battlefield 2 AIX Co-op'; Extra = ' -Aix'; Desc = 'Battlefield 2 with the AIX 2.0 co-op bot mod (checks for updates first)' }
    }
    foreach ($e in $list) {
        $lnk = Join-Path $desk "$($e.Name).lnk"
        $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        $s.TargetPath = $ps
        $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$play`"$($e.Extra)"
        $s.WorkingDirectory = $gameDir
        $s.IconLocation = (Join-Path $gameDir 'BF2.exe') + ',0'
        $s.Description = $e.Desc
        $s.Save()
        Log "Shortcut: $lnk"
    }
}

# ================================================================ main
if (-not $QuickCheck) {
    Write-Host 'Battlefield 2 Complete Collection - Easy Setup (install and update)' -ForegroundColor Green
    $ver = Get-Content -LiteralPath (Join-Path $Root 'manifest\VERSION') -ErrorAction SilentlyContinue
    Log "Easy Setup started from $Root (version $ver, commit $((Get-RootCommit) -replace '^(.{7}).*$', '$1'))"
}

if (-not $NoSelfUpdate -and -not $QuickCheck) {
    Step 'Updating this installer'
    if (Update-Scripts) {
        Log 'The installer itself was updated; restarting it with the new version.'
        $args2 = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-NoSelfUpdate')
        if ($VerifyOnly) { $args2 += '-VerifyOnly' }
        if ($PlayUpdate) { $args2 += '-PlayUpdate' }
        if ($InstallDir) { $args2 += @('-InstallDir', $InstallDir) }
        if ($PSBoundParameters.ContainsKey('Payload')) { $args2 += @('-Payload', $Payload) }
        $exe = (Get-Process -Id $PID).Path
        & $exe @args2
        exit $LASTEXITCODE
    }
}

$rows = @(Read-Manifest)
$script:Rows = $rows
$script:AixPublished = @($rows | Where-Object Component -eq 'aix2').Count -gt 0

# Find the ONE install. Never install a second copy.
$dir = $InstallDir
if (-not $dir) { $dir = Get-RegisteredDir }
if (-not $dir -and $OnWindows -and (Test-Path (Join-Path $DefaultDir 'mods\bf2'))) { $dir = $DefaultDir }

if ($QuickCheck) { $rc = Invoke-QuickCheck $dir; exit $rc }

Log "Manifest lists $(@($rows | Where-Object Component -eq 'bf2' | Select-Object -ExpandProperty Path -Unique).Count) game files$(if ($script:AixPublished) { ' and ' + @($rows | Where-Object Component -eq 'aix2').Count + ' AIX 2.0 files' })."
if ($GameFolderPayload) { Log "Known-good game folder: $GameFolderPayload" }

Step 'Battlefield 2 game files'
if (-not $dir) {
    if ($VerifyOnly -or -not $OnWindows) { Fail 'Battlefield 2 is not installed on this PC yet. Run the installer without -VerifyOnly to install it.' }
    if ($PlayUpdate) { Fail 'Battlefield 2 is not installed on this PC yet. Run "Install Battlefield 2.cmd" from the Easy Setup folder.' }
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
    $bad = @(Restore-FromFolder $dir $bad $GameFolderPayload $null)   # 1:1 copy from the known-good game folder
    if ($bad.Count -gt 0) {
        if (-not $OnWindows -or $PlayUpdate) { Fail "$($bad.Count) game files need the official installers or the known-good game folder (Payload\game). Run ""Install Battlefield 2.cmd"" from the Easy Setup folder on the drive." }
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
    }
    $results = @(Test-Component $dir $rows 'bf2')
    $bad = @(Show-Summary 'Game files after repair' $results)
}
Dismount-Dvd
$gameBad = $bad.Count

# BF2Hub (online play) is not used: this setup is LAN only, and BF2Hub patches BF2.exe, which would make the
# game differ from the known-good game. If its client patches the game again, the next check undoes it.
if ($OnWindows -and (Test-Path -LiteralPath (Join-Path ${env:ProgramFiles(x86)} 'BF2Hub Client\bf2hub.exe'))) {
    Log 'BF2Hub client is installed but not used (LAN only). Do not start it: it changes BF2.exe, and the next check would put the known-good file back.'
}
if ($OnWindows) { Ensure-Firewall $dir }
$aixBad = Ensure-AIX $dir $rows

Step '1:1 check: files that are not part of the known-good game'
$extras = @(Find-Extras $dir)
if ($extras.Count -gt 0) {
    if ($VerifyOnly) {
        Log "$($extras.Count) file(s) are not part of the known-good game (not moved: -VerifyOnly):"
        $extras | Select-Object -First 15 | ForEach-Object { Log "   extra: $_" }
    } else {
        Log "Moving $($extras.Count) file(s) that are not part of the known-good game out of the game folder:"
        foreach ($e in $extras) { Move-Out $dir $e; Log "   moved out: $e" }
        $extras = @(Find-Extras $dir)
    }
} else { Log 'None.' }
if ($script:Removed) { Log "Replaced and extra files were moved (not deleted) to: $($script:Removed)" }

if ($OnWindows) { Apply-CoopDefaults }

$total = @($rows | Where-Object Component -ne 'allow' | Select-Object -ExpandProperty Path -Unique).Count
$ok = ($gameBad -eq 0) -and ($aixBad -eq 0) -and ($extras.Count -eq 0)
Write-Host ''
if ($ok) {
    Write-Host "1:1 CHECK PASSED: all $total files match the known-good game (SHA-256), no extra files." -ForegroundColor Green
    Log '1:1 check passed.'
} else {
    Write-Host "1:1 CHECK FAILED: $gameBad game file(s) and $aixBad AIX file(s) differ, $($extras.Count) extra file(s)." -ForegroundColor Red
}

if ($ok -and -not $VerifyOnly) {
    Write-Verified $dir
    # Keep a local copy of the scripts for the play shortcuts (they work without the drive).
    if ($Root.TrimEnd('\') -ne $AppS.TrimEnd('\')) {
        New-Item -ItemType Directory -Force -Path $AppS | Out-Null
        Get-ChildItem -LiteralPath $Root -Recurse -File -Force | ForEach-Object {
            $rel = $_.FullName.Substring($Root.TrimEnd('\').Length).TrimStart('\')
            if ($rel -match '^(Payload|\.git)([\\/]|$)') { return }
            $dst = Join-Path $AppS $rel
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
            Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
        }
        Set-Content -LiteralPath (Join-Path $AppS '.commit') -Value (Get-RootCommit) -Encoding ASCII
    }
    $pl = Get-State 'payload'
    if ((Test-Path -LiteralPath $Payload) -and -not $Payload.StartsWith($AppS)) { $pl = $Payload }
    $commit = ''; $cf = Join-Path $AppS '.commit'; if (Test-Path -LiteralPath $cf) { $commit = (Get-Content -LiteralPath $cf -TotalCount 1) }
    Set-Content -LiteralPath $StateFile -Encoding ASCII -Value @(
        "commit=$commit", "version=$(Get-Content -LiteralPath (Join-Path $AppS 'manifest\VERSION') -ErrorAction SilentlyContinue)",
        "payload=$pl", "installdir=$dir", "verified=$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    if ($OnWindows) { Step 'Desktop shortcuts'; Write-Shortcuts $dir }
}

if (-not $ok) { Fail 'The game is not 1:1 with the known-good game yet. See the lines above; run this again after fixing the payload.' }
Set-Result 'ok'
Write-Host 'Run this installer again any time to update in place; it never makes a second copy of the game. No restart is needed.'
Write-Host "Log: $LogFile"
if ($OnWindows) {
    if ($PlayUpdate) { Write-Host 'Done. This window closes by itself.'; Start-Sleep -Seconds 4 }
    else { Read-Host 'Press Enter to close' | Out-Null }
}
exit 0
