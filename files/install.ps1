# Satori - installer
# Run through Install.bat. Installs mpv if it is missing (winget), then the config.
param(
    [switch]$Elevated,
    [switch]$Quiet,
    [string]$TargetCfg,
    [string]$DesktopDir,
    [string]$ProgramsDir
)

$ErrorActionPreference = 'Stop'

# Any error: show it plainly and keep the window open (the admin window has no pause after it)
trap {
    Write-Host ''
    Write-Host "  Something went wrong: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "  At line $($_.InvocationInfo.ScriptLineNumber): $($_.InvocationInfo.Line.Trim())" -ForegroundColor DarkGray
    Write-Host '  Nothing else was changed after this point. Please report it at github.com/dark-cyber37/Satori/issues' -ForegroundColor Gray
    if ($Elevated) { Write-Host ''; Read-Host '  Press Enter to close' | Out-Null }
    exit 1
}

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$src  = Join-Path $here 'config'

function Say($text, $color = 'Gray') { Write-Host "  $text" -ForegroundColor $color }

. (Join-Path $here 'common.ps1')   # Find-Mpv

function Test-Writable($dir) {
    try {
        New-Item -ItemType Directory -Force $dir | Out-Null
        $t = Join-Path $dir ('.write-test-' + [guid]::NewGuid())
        Set-Content -Path $t -Value 'x'
        Remove-Item $t -Force
        return $true
    } catch { return $false }
}

Write-Host ''
Say 'Satori - installer' 'Cyan'
Write-Host ''

# ---------- mpv must be closed (skipped in -Quiet in-app updates) ----------
if (-not $Quiet) {
    while (Get-Process mpv -ErrorAction SilentlyContinue) {
        Say 'mpv is open. Close every mpv window, then press Enter (or type S and Enter to continue anyway).' 'Yellow'
        if ((Read-Host '  ') -match '^[sS]') { break }
    }
}

# ---------- 1. mpv ----------
$mpv = Find-Mpv
if ($mpv) {
    Say "[1/4] mpv found: $mpv" 'Green'
} else {
    Say '[1/4] mpv not found - installing it with winget...' 'Yellow'
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Say 'winget is not available on this PC.' 'Red'
        Say 'Install mpv from https://mpv.io/installation/ and run Install.bat again.' 'Red'
        Start-Process 'https://mpv.io/installation/'
        exit 1
    }
    winget install --id shinchiro.mpv --exact --accept-source-agreements --accept-package-agreements
    $wgExit = $LASTEXITCODE
    $mpv = Find-Mpv
    if ($mpv) {
        Say "mpv installed: $mpv" 'Green'
    } elseif ($wgExit -ne 0) {
        Say "winget exited with code $wgExit and mpv could not be installed." 'Red'
        Say 'Install mpv from https://mpv.io/installation/ and run Install.bat again.' 'Red'
        exit 1
    } else {
        Say 'mpv was installed but not located yet; the config is installed anyway.' 'Yellow'
    }
}

# Satori uses newer mpv options (vo=gpu-next and others); old builds may fail on them
if ($mpv) {
    try {
        $exe = [IO.Path]::ChangeExtension($mpv, '.com')    # console twin of mpv.exe, prints reliably
        if (-not (Test-Path $exe)) { $exe = $mpv }
        $ver = (& $exe --version | Select-Object -First 1) -as [string]
        if ($ver -match 'mpv v?(\d+)\.(\d+)') {
            $vMaj = [int]$Matches[1]; $vMin = [int]$Matches[2]
            if ($vMaj -eq 0 -and $vMin -lt 38) {
                Say "      This mpv is version 0.$vMin, older than 0.38. Some Satori features may not work." 'Yellow'
                Say '      Update it with:  winget upgrade shinchiro.mpv   (or from https://mpv.io/installation/)' 'Yellow'
            }
        }
    } catch { }   # version unknown: install anyway
}

# ---------- 2. where the config goes ----------
$desktop = if ($DesktopDir)  { $DesktopDir }  else { [Environment]::GetFolderPath('Desktop') }
$programs = if ($ProgramsDir) { $ProgramsDir } else { [Environment]::GetFolderPath('Programs') }
if ($TargetCfg) {
    $cfg = $TargetCfg
} else {
    $cfg = Join-Path $env:APPDATA 'mpv'
    if ($mpv) {
        $pc = Join-Path (Split-Path $mpv) 'portable_config'
        if (Test-Path $pc) {
            Say "This mpv uses a portable_config folder, so the config goes there: $pc" 'Yellow'
            $cfg = $pc
        }
    }
}
if (-not (Test-Writable $cfg)) {
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $admin) {
        Say 'That folder needs administrator rights - asking Windows for permission...' 'Yellow'
        $argList = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-File', "`"$PSCommandPath`"", '-Elevated',
            '-TargetCfg', "`"$cfg`"",
            '-DesktopDir', "`"$desktop`"",
            '-ProgramsDir', "`"$programs`""
        )
        if ($Quiet) { $argList += '-Quiet' }
        Start-Process powershell -Verb RunAs -ArgumentList $argList
        exit 0
    }
    Say "Cannot write to $cfg" 'Red'
    exit 1
}
Say "[2/4] Config folder: $cfg" 'Green'

# ---------- 3. back up what is there, then install ----------
$old = @(Get-ChildItem $cfg -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -in @('mpv.conf', 'input.conf', 'scripts', 'script-opts', 'shaders') })
$hasSatori = (Test-Path (Join-Path $cfg 'scripts\pill-osc\main.lua')) -or (Test-Path (Join-Path $cfg 'scripts\pill-osc.lua'))
if ($hasSatori) {
    # Satori is already here: update it in place. Backing it up would make Uninstall
    # "restore" Satori instead of the config the user had before the first install.
    Say '[3/4] Satori is already installed - updating it (your earlier backup, if any, is kept)' 'Green'
} elseif ($old.Count -gt 0) {
    $bk = "$cfg-backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    New-Item -ItemType Directory -Force $bk | Out-Null
    foreach ($item in $old) { Move-Item $item.FullName $bk -Force }   # old scripts could clash, so they move out
    Say "[3/4] Your previous config was moved to: $bk" 'Green'
} else {
    Say '[3/4] No previous config to back up' 'Green'
}

Copy-Item (Join-Path $src 'mpv.conf'), (Join-Path $src 'input.conf') $cfg -Force
$legacyOsc = Join-Path $cfg 'scripts\pill-osc.lua'
if (Test-Path $legacyOsc) { Remove-Item $legacyOsc -Force }   # replaced by scripts\pill-osc\
foreach ($d in @('scripts', 'script-opts', 'shaders')) {
    $dst = Join-Path $cfg $d
    New-Item -ItemType Directory -Force $dst | Out-Null
    Copy-Item (Join-Path $src "$d\*") $dst -Recurse -Force
}
$state = Join-Path $cfg 'pill-osc-state.json'
if (-not (Test-Path $state)) { Copy-Item (Join-Path $src 'pill-osc-state.json') $state }

# ---------- 4. shortcuts ----------
if ($mpv) {
    $ws = New-Object -ComObject WScript.Shell
    foreach ($lnk in @(
            (Join-Path $desktop 'mpv.lnk'),
            (Join-Path $programs 'mpv.lnk'))) {
        $s = $ws.CreateShortcut($lnk)
        $s.TargetPath = $mpv
        $s.Arguments = '--player-operation-mode=pseudo-gui'
        $s.WorkingDirectory = Split-Path $mpv
        $s.IconLocation = "$mpv,0"
        $s.Save()
    }
    Say '[4/4] Shortcuts added to the Desktop and Start menu' 'Green'
} else {
    Say '[4/4] Shortcuts skipped (mpv not located)' 'Yellow'
}

Write-Host ''
Say 'Done! Open mpv and drop a video on it.' 'Cyan'
Say 'Tip: right-click for the menu, press ? for all shortcuts.' 'Cyan'
Say 'To open videos with mpv by default: right-click a video > Open with > Choose another app > mpv.' 'Gray'
Write-Host ''
if ($Elevated -and -not $Quiet) { Read-Host '  Press Enter to close' | Out-Null }
