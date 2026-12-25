# Satori - validate scripts/assets and package a release zip
param(
    [string]$Version,
    [switch]$CheckOnly,
    [string]$OutDir = 'release'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

function Fail($msg) {
    Write-Error $msg
    exit 1
}

Write-Host '==> Validating PowerShell scripts...' -ForegroundColor Cyan
$psFiles = @(
    Get-ChildItem (Join-Path $repoRoot 'files') -Filter '*.ps1' -File
    Get-ChildItem (Join-Path $repoRoot 'scripts') -Filter '*.ps1' -File
)
foreach ($f in $psFiles) {
    $errs = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs) | Out-Null
    if ($errs -and $errs.Count -gt 0) {
        $detail = ($errs | ForEach-Object { "line $($_.Extent.StartLineNumber): $($_.Message)" }) -join '; '
        Fail "PowerShell parse error in $($f.Name): $detail"
    }
    Write-Host "  OK  $($f.Name)" -ForegroundColor Green
}

Write-Host '==> Validating required files, shaders, and licenses...' -ForegroundColor Cyan
$required = @(
    'Install.bat', 'Uninstall.bat', 'README.md', 'CHANGELOG.md', 'LICENSE',
    'files\common.ps1', 'files\install.ps1', 'files\uninstall.ps1',
    'files\config\mpv.conf', 'files\config\input.conf', 'files\config\pill-osc-state.json',
    'files\config\script-opts\thumbfast.conf',
    'files\config\scripts\enhance-toggles.lua', 'files\config\scripts\thumbfast.lua',
    'files\config\scripts\pill-osc\main.lua', 'files\config\scripts\pill-osc\ctx.lua',
    'files\config\scripts\pill-osc\draw.lua', 'files\config\scripts\pill-osc\features.lua',
    'files\config\scripts\pill-osc\playlist.lua', 'files\config\scripts\pill-osc\panels.lua',
    'files\config\scripts\pill-osc\settings.lua', 'files\config\scripts\pill-osc\updater.lua',
    'files\config\scripts\pill-osc\shortcuts.lua',
    'files\licenses\ArtCNN-MIT.txt', 'files\licenses\MaterialIcons-Apache-2.0.txt',
    'files\licenses\thumbfast-MPL-2.0.txt', 'files\licenses\LGPL-3.0.txt', 'files\licenses\GPL-3.0.txt'
)
foreach ($rel in $required) {
    $full = Join-Path $repoRoot $rel
    if (-not (Test-Path $full)) { Fail "Missing required file: $rel" }
}
$mpvConf = Get-Content (Join-Path $repoRoot 'files\config\mpv.conf') -Raw
foreach ($m in [regex]::Matches($mpvConf, '~~/shaders/([^\s";]+)')) {
    $sh = Join-Path $repoRoot ("files\config\shaders\" + $m.Groups[1].Value)
    if (-not (Test-Path $sh)) { Fail "Shader referenced in mpv.conf is missing: $($m.Groups[1].Value)" }
}
Write-Host '  OK  All required files, shaders, and licenses present' -ForegroundColor Green

Write-Host '==> Validating Lua scripts...' -ForegroundColor Cyan
$luajit = Get-Command luajit -ErrorAction SilentlyContinue
if ($luajit) {
    $luaFiles = Get-ChildItem (Join-Path $repoRoot 'files\config\scripts') -Recurse -Filter '*.lua' -File
    foreach ($f in $luaFiles) {
        $tmp = [IO.Path]::GetTempFileName()
        try {
            & $luajit.Source -b $f.FullName $tmp
            if ($LASTEXITCODE -ne 0) { Fail "LuaJIT compile check failed for $($f.FullName)" }
        } finally {
            if (Test-Path $tmp) { Remove-Item $tmp -Force }
        }
        Write-Host "  OK  $($f.Name)" -ForegroundColor Green
    }
} else {
    . (Join-Path $repoRoot 'files\common.ps1')
    $mpv = Find-Mpv
    if ($mpv) {
        $exe = [IO.Path]::ChangeExtension($mpv, '.com')
        if (-not (Test-Path $exe)) { $exe = $mpv }
        $s1 = "--script=$(Join-Path $repoRoot 'files\config\scripts\enhance-toggles.lua')"
        $s2 = "--script=$(Join-Path $repoRoot 'files\config\scripts\pill-osc')"
        $out = & $exe --no-config --vo=null --ao=null --idle=no $s1 $s2 --msg-level=all=warn 2>&1
        if ($LASTEXITCODE -ne 0 -or ($out | Measure-Object).Count -gt 0) {
            Fail "mpv script load check failed: $($out -join "`n")"
        }
        Write-Host "  OK  Loaded scripts cleanly in mpv ($exe)" -ForegroundColor Green
    } else {
        Write-Host '  SKIP  Neither luajit nor mpv found on this runner (validated by Linux CI job)' -ForegroundColor Yellow
    }
}

if ($CheckOnly) {
    Write-Host 'All checks passed.' -ForegroundColor Cyan
    exit 0
}

if (-not $Version) {
    Fail 'Provide -Version (e.g. -Version v1.2.0) or pass -CheckOnly.'
}

$tag = if ($Version.StartsWith('v')) { $Version } else { "v$Version" }
$outPath = if ([IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $repoRoot $OutDir }
New-Item -ItemType Directory -Force $outPath | Out-Null
$zipPath = Join-Path $outPath "Satori-$tag.zip"

Write-Host "==> Packaging $zipPath..." -ForegroundColor Cyan
$stage = Join-Path $env:TEMP ('satori-release-' + [guid]::NewGuid())
$root = Join-Path $stage 'Satori'
try {
    New-Item -ItemType Directory -Force $root | Out-Null
    Copy-Item (Join-Path $repoRoot 'CHANGELOG.md'),
              (Join-Path $repoRoot 'Install.bat'),
              (Join-Path $repoRoot 'LICENSE'),
              (Join-Path $repoRoot 'README.md'),
              (Join-Path $repoRoot 'Uninstall.bat') $root
    Copy-Item (Join-Path $repoRoot 'files') $root -Recurse
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
} finally {
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
}

$info = Get-Item $zipPath
Write-Host "Built $($info.FullName) ($([math]::Round($info.Length / 1KB, 1)) KB)" -ForegroundColor Green
