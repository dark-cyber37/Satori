# Satori - shared by install.ps1 and uninstall.ps1: finding mpv.exe

# Package managers put stand-ins on PATH (Scoop shims, Chocolatey bin, WinGet links).
# Those break the portable_config check and open a console window from the shortcut,
# so look for the real mpv.exe.
function Resolve-RealMpv($p) {
    $it = Get-Item $p -ErrorAction SilentlyContinue
    if ($it -and $it.LinkType -and $it.Target) {
        $t = @($it.Target)[0]
        if ($t -and -not [IO.Path]::IsPathRooted($t)) {
            $t = [IO.Path]::GetFullPath((Join-Path (Split-Path $p) $t))
        }
        if ($t -and (Test-Path $t)) { return $t }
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
