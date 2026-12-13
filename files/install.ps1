# Satori - installer
# Run through Install.bat. Installs mpv if it is missing (winget), then the config.
param([switch]$Elevated)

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

# Package managers put stand-ins on PATH (Scoop shims, Chocolatey bin, WinGet links).
# Those break the portable_config check and open a console window from the shortcut,
# so look for the real mpv.exe.
function Resolve-RealMpv($p) {
    $it = Get-Item $p -ErrorAction SilentlyContinue
    if ($it -and $it.LinkType -and $it.Target) {
        $t = @($it.Target)[0]
        if (Test-Path $t) { return $t }
    }
    $shim = [IO.Path]::ChangeExtension($p, '.shim')   # Scoop writes: path = "C:\...\mpv.exe"
    if (Test-Path $shim) {
        $m = Select-String -Path $shim -Pattern '^\s*path\s*=\s*"?([^"]+?)"?\s*$' | Select-Object -First 1
        if ($m -and (Test-Path $m.Matches[0].Groups[1].Value)) { return $m.Matches[0].Groups[1].Value }
    }
    if ($p -match '\\chocolatey\\bin\\') {
        $lib = Join-Path (Split-Path (Split-Path $p)) 'lib'
        $real = Get-ChildItem $lib -Recurse -Filter mpv.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($real) { return $real.FullName }
    }
    return $p   # a stand-in still starts mpv, so it beats nothing
}

function Find-Mpv {
    # Known install folders first: these always hold the real mpv.exe
    $cands = @(
        "$env:ProgramFiles\mpv\mpv.exe",
        "${env:ProgramFiles(x86)}\mpv\mpv.exe",
        "C:\mpv\mpv.exe",
        "$env:LOCALAPPDATA\Programs\mpv\mpv.exe",
        "$env:USERPROFILE\scoop\apps\mpv\current\mpv.exe"
    )
    $wg = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    if (Test-Path $wg) {
        Get-ChildItem $wg -Directory -Filter 'shinchiro.mpv*' -ErrorAction SilentlyContinue |
            ForEach-Object { $cands += (Join-Path $_.FullName 'mpv.exe') }
    }
    foreach ($c in $cands) { if ($c -and (Test-Path $c)) { return $c } }
    # Then whatever is on PATH
    $cmd = Get-Command mpv.exe -ErrorAction SilentlyContinue
    if ($cmd) { return (Resolve-RealMpv $cmd.Source) }
    return $null
}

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

# ---------- mpv must be closed ----------
while (Get-Process mpv -ErrorAction SilentlyContinue) {
    Say 'mpv is open. Close every mpv window, then press Enter (or type S and Enter to continue anyway).' 'Yellow'
    if ((Read-Host '  ') -match '^[sS]') { break }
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
    $mpv = Find-Mpv
    if ($mpv) { Say "mpv installed: $mpv" 'Green' }
    else { Say 'mpv was installed but not located yet; the config is installed anyway.' 'Yellow' }
}

# ---------- 2. where the config goes ----------
$cfg = Join-Path $env:APPDATA 'mpv'
if ($mpv) {
    $pc = Join-Path (Split-Path $mpv) 'portable_config'
    if (Test-Path $pc) {
        Say "This mpv uses a portable_config folder, so the config goes there: $pc" 'Yellow'
        $cfg = $pc
    }
}
if (-not (Test-Writable $cfg)) {
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $admin) {
        Say 'That folder needs administrator rights - asking Windows for permission...' 'Yellow'
        Start-Process powershell -Verb RunAs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-File', "`"$PSCommandPath`"", '-Elevated')
        exit 0
    }
    Say "Cannot write to $cfg" 'Red'
    exit 1
}
Say "[2/4] Config folder: $cfg" 'Green'

# ---------- 3. back up what is there, then install ----------
$old = @(Get-ChildItem $cfg -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -in @('mpv.conf', 'input.conf', 'scripts', 'script-opts') })
if (Test-Path (Join-Path $cfg 'scripts\pill-osc.lua')) {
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
            (Join-Path ([Environment]::GetFolderPath('Desktop')) 'mpv.lnk'),
            (Join-Path ([Environment]::GetFolderPath('Programs')) 'mpv.lnk'))) {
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
if ($Elevated) { Read-Host '  Press Enter to close' | Out-Null }
