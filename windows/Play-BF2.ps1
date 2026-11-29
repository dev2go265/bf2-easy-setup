# Battlefield 2 Easy Setup for Windows: play launcher (the desktop shortcuts run this).
#
# Every start:
#   1. asks GitHub for the newest Easy Setup version; if there is one, it says so on screen and applies it with
#      the installer (Windows asks for permission, because the game folder is in Program Files), then starts
#   2. quick 1:1 check of the game (sizes, dates, extra files); if anything changed, it says so and repairs it
#   3. starts the game at the screen's resolution (60 Hz)
# Switches: -Aix      start with the AIX 2.0 co-op bot mod
#           -Checked  skip step 1 (used right after an update)

param([switch]$Aix, [switch]$Checked)

$Repo = 'dev2go265/bf2-easy-setup'; $Branch = 'main'
$App = Join-Path $env:ProgramData 'BF2 Easy Setup'
$S = Join-Path $App 'scripts'
$Installer = Join-Path $S 'windows\Install-BF2.ps1'
$ResultFile = Join-Path $App 'last-result.txt'
$Ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$Title = $(if ($Aix) { 'Battlefield 2 AIX Co-op' } else { 'Battlefield 2' })
$Host.UI.RawUI.WindowTitle = $Title

function Stop-Here($msg) { Write-Host $msg -ForegroundColor Red; Read-Host 'Press Enter to close' | Out-Null; exit 1 }
function Ask-PlayAnyway {
    $a = Read-Host 'Type P and press Enter to play anyway, or just press Enter to stop'
    if ($a.Trim().ToUpper() -ne 'P') { exit 1 }
}
function Get-State($key) {
    $f = Join-Path $App 'state.txt'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    foreach ($l in Get-Content -LiteralPath $f) { if ($l -like "$key=*") { return $l.Substring($key.Length + 1) } }
    return $null
}
# Runs the installer elevated in its own window and reports whether it finished OK.
function Invoke-Installer($extra) {
    Remove-Item -LiteralPath $ResultFile -ErrorAction SilentlyContinue
    try {
        Start-Process -FilePath $Ps -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Installer`" -PlayUpdate $extra" | Out-Null
    } catch {
        Write-Host 'Windows did not give permission, so nothing was changed.' -ForegroundColor Yellow
        return $false
    }
    $r = $(if (Test-Path -LiteralPath $ResultFile) { (Get-Content -LiteralPath $ResultFile -TotalCount 1) } else { 'failed: no result' })
    if ($r -ne 'ok') { Write-Host "The installer reported: $r" -ForegroundColor Red; return $false }
    return $true
}

if (-not (Test-Path -LiteralPath $Installer)) { Stop-Here 'Easy Setup is not installed on this PC. Run "Install Battlefield 2.cmd" from the Easy Setup folder.' }
$localSha = ''; $cf = Join-Path $S '.commit'; if (Test-Path -LiteralPath $cf) { $localSha = (Get-Content -LiteralPath $cf -TotalCount 1).Trim() }
$ver = Get-Content -LiteralPath (Join-Path $S 'manifest\VERSION') -ErrorAction SilentlyContinue
Write-Host "$Title  (Easy Setup version $ver, $($localSha -replace '^(.{7}).*$', '$1'))" -ForegroundColor Green
Write-Host '------------------------------------------------------------'

# ---- 1. update check
if (-not $Checked) {
    Write-Host 'Checking GitHub for updates...'
    $remote = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $remote = ([string](Invoke-RestMethod -UseBasicParsing -TimeoutSec 10 -Headers @{ Accept = 'application/vnd.github.sha' } -Uri "https://api.github.com/repos/$Repo/commits/$Branch")).Trim()
    } catch { }
    if ($remote -notmatch '^[0-9a-f]{40}$') {
        Write-Host 'Could not reach GitHub (no internet?). Playing the version you have.' -ForegroundColor Yellow
    } elseif ($remote -eq $localSha) {
        Write-Host 'Up to date.' -ForegroundColor Green
    } else {
        Write-Host ''
        Write-Host ' UPDATE FOUND ' -ForegroundColor Black -BackgroundColor Yellow -NoNewline
        Write-Host "  Easy Setup $($localSha -replace '^(.{7}).*$', '$1') -> $($remote.Substring(0, 7))"
        Write-Host 'Applying the update now, before the game starts. Windows will ask for permission;'
        Write-Host 'the update runs in a second window and this window waits for it.'
        Write-Host ''
        if (Invoke-Installer '') {
            $nv = Get-Content -LiteralPath (Join-Path $S 'manifest\VERSION') -ErrorAction SilentlyContinue
            Write-Host ' UPDATE APPLIED ' -ForegroundColor Black -BackgroundColor Green -NoNewline
            Write-Host "  Now on Easy Setup version $nv."
        } else {
            Write-Host 'The update could not be finished. LAN games need everyone on the same files.' -ForegroundColor Red
            Ask-PlayAnyway
        }
        Start-Sleep -Seconds 2
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $S 'windows\Play-BF2.ps1'), '-Checked')
        if ($Aix) { $a += '-Aix' }
        & $Ps @a      # restart with the (possibly new) launcher
        exit $LASTEXITCODE
    }
}

# ---- 2. quick 1:1 check
$qc = & $Ps -NoProfile -ExecutionPolicy Bypass -File $Installer -QuickCheck 2>&1 | Out-String
$rc = $LASTEXITCODE
if ($rc -eq 3) {
    Write-Host ''
    Write-Host ' CHECKING ' -ForegroundColor Black -BackgroundColor Yellow -NoNewline
    Write-Host "  $($qc.Trim())"
    Write-Host 'Checking every file against the known-good game and repairing it (Windows will ask for permission)...'
    if (-not (Invoke-Installer '-NoSelfUpdate')) {
        Write-Host 'The game could not be repaired.' -ForegroundColor Red
        Ask-PlayAnyway
    }
} elseif ($rc -ne 0) {
    Stop-Here $qc.Trim()
} else {
    Write-Host 'Game files: 1:1 with the known-good game.' -ForegroundColor Green
}

# ---- 3. start the game
$game = Get-State 'installdir'
if (-not $game -or -not (Test-Path -LiteralPath (Join-Path $game 'BF2.exe'))) { Stop-Here 'Battlefield 2 was not found. Run "Install Battlefield 2.cmd" from the Easy Setup folder.' }
if ($Aix -and -not (Test-Path -LiteralPath (Join-Path $game 'mods\aix2'))) { Stop-Here 'AIX 2.0 is not installed (mods\aix2 missing). Run "Install Battlefield 2.cmd" with the AIX payload.' }
# Same method as on the Mac: the profile resolution is set to the screen's real size at 60 Hz
# (no +szx/+szy switches: with those BF2 can ask the monitor for 85 Hz and fail).
try {
    $vc = Get-CimInstance Win32_VideoController | Where-Object { $_.CurrentHorizontalResolution -gt 0 } | Select-Object -First 1
    if ($vc) {
        $size = "$($vc.CurrentHorizontalResolution)x$($vc.CurrentVerticalResolution)"
        Write-Host "Screen: $size"
        $profiles = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Battlefield 2\Profiles'
        foreach ($v in Get-ChildItem -Path (Join-Path $profiles '*\Video.con') -ErrorAction SilentlyContinue) {
            $t = [IO.File]::ReadAllText($v.FullName)
            $n = [regex]::Replace($t, 'setResolution \d+x\d+@\d+Hz', "setResolution $size@60Hz")
            if ($n -ne $t) { [IO.File]::WriteAllText($v.FullName, $n) }
        }
    }
} catch { }
$launch = '+menu 1 +fullscreen 1'
if ($Aix) { $launch = "+modPath mods/aix2 $launch" }
Start-Process -FilePath (Join-Path $game 'BF2.exe') -ArgumentList $launch -WorkingDirectory $game
Write-Host ''
Write-Host "$Title is starting."
if ($Aix) { Write-Host 'LAN co-op: host with MULTIPLAYER > CREATE LOCAL (game mode Co-op); others use JOIN LOCAL.' }
Start-Sleep -Seconds 5
