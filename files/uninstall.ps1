# Satori - uninstaller
# Removes the files the installer added and brings back the newest backup, if any.
# mpv itself stays installed (remove it with: winget uninstall shinchiro.mpv).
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
function Say($text, $color = 'Gray') { Write-Host "  $text" -ForegroundColor $color }

# Move a folder's contents into another, file by file. Move-Item cannot move a folder
# onto one that already exists (e.g. scripts\ still holding the user's own scripts).
function Merge-Into($from, $to) {
    New-Item -ItemType Directory -Force $to | Out-Null
    foreach ($i in Get-ChildItem $from -Force) {
        $t = Join-Path $to $i.Name
        if ($i.PSIsContainer) { Merge-Into $i.FullName $t }
        else { Move-Item $i.FullName $t -Force }
    }
}

$cfg = Join-Path $env:APPDATA 'mpv'
$cmd = Get-Command mpv.exe -ErrorAction SilentlyContinue
$cands = @()
if ($cmd) { $cands += $cmd.Source }
$cands += @("$env:ProgramFiles\mpv\mpv.exe", "C:\mpv\mpv.exe")
$wg = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
if (Test-Path $wg) {
    Get-ChildItem $wg -Directory -Filter 'shinchiro.mpv*' -ErrorAction SilentlyContinue |
        ForEach-Object { $cands += (Join-Path $_.FullName 'mpv.exe') }
}
foreach ($c in $cands) {
    if ($c -and (Test-Path $c)) {
        $pc = Join-Path (Split-Path $c) 'portable_config'
        if (Test-Path (Join-Path $pc 'scripts\pill-osc.lua')) { $cfg = $pc }
        break
    }
}

Write-Host ''
Say 'Satori - uninstaller' 'Cyan'
Say "Config folder: $cfg"
Write-Host ''

# ---------- mpv must be closed ----------
while (Get-Process mpv -ErrorAction SilentlyContinue) {
    Say 'mpv is open. Close every mpv window, then press Enter (or type S and Enter to continue anyway).' 'Yellow'
    if ((Read-Host '  ') -match '^[sS]') { break }
}

$files = @(
    'mpv.conf', 'input.conf', 'pill-osc-state.json',
    'scripts\pill-osc.lua', 'scripts\enhance-toggles.lua', 'scripts\thumbfast.lua',
    'script-opts\thumbfast.conf',
    'shaders\FSRCNNX_x2_16-0-4-1.glsl', 'shaders\FSRCNNX_x2_8-0-4-1.glsl',
    'shaders\ArtCNN_C4F32_DS.glsl', 'shaders\ArtCNN_C4F16_DS.glsl', 'shaders\KrigBilateral.glsl'
)
try {
    foreach ($f in $files) {
        $p = Join-Path $cfg $f
        if (Test-Path $p) { Remove-Item $p -Force }
    }
    foreach ($d in @('scripts', 'script-opts', 'shaders')) {
        $p = Join-Path $cfg $d
        if ((Test-Path $p) -and -not (Get-ChildItem $p -Force)) { Remove-Item $p -Force }
    }
} catch {
    if (-not $Elevated) {
        Say 'Administrator rights needed - asking Windows for permission...' 'Yellow'
        Start-Process powershell -Verb RunAs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-File', "`"$PSCommandPath`"", '-Elevated')
        exit 0
    }
    throw
}
Say 'Removed Satori files' 'Green'

$bk = Get-ChildItem (Split-Path $cfg) -Directory -Filter ((Split-Path $cfg -Leaf) + '-backup-*') -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1
if ($bk) {
    Merge-Into $bk.FullName $cfg
    Remove-Item $bk.FullName -Force -Recurse
    Say "Restored your previous config from $($bk.Name)" 'Green'
}

foreach ($lnk in @(
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'mpv.lnk'),
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'mpv.lnk'))) {
    if (Test-Path $lnk) { Remove-Item $lnk -Force }
}
Say 'Removed the mpv shortcuts' 'Green'
Write-Host ''
Say 'Done. mpv itself is still installed (winget uninstall shinchiro.mpv to remove it).' 'Cyan'
Write-Host ''
if ($Elevated) { Read-Host '  Press Enter to close' | Out-Null }
