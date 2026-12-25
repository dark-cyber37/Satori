-- updater.lua - Seamless GitHub Releases auto-updater with configurable check cadence

local C = require("ctx")
local mp, utils, st, cfg = C.mp, C.utils, C.st, C.cfg

local UP = {}
C.UP = UP

local REPO = "dark-cyber37/Satori"
local API_URL = "https://api.github.com/repos/" .. REPO .. "/releases/latest"

UP.state = "idle"      -- idle | checking | up_to_date | available | updating | updated | error
UP.latest = nil        -- { tag, url, zip_url }
UP.err = nil

local function parse_ver(s)
    if type(s) ~= "string" then return 0, 0, 0 end
    local a, b, c = s:match("v?(%d+)%.(%d+)%.?(%d*)")
    return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
end

function UP.is_newer(remote, local_v)
    local ra, rb, rc = parse_ver(remote)
    local la, lb, lc = parse_ver(local_v)
    if ra ~= la then return ra > la end
    if rb ~= lb then return rb > lb end
    return rc > lc
end

function UP.should_auto_check()
    local mode = st.update_freq or "daily"
    if mode == "off" then return false end
    local now = os.time()
    local last = st.update_checked_at or 0
    if mode == "daily" then return (now - last) >= 86400 end
    if mode == "weekly" then return (now - last) >= 604800 end
    local n = tonumber(mode)
    if n and n > 0 then
        return ((st.launch_count or 1) % n) == 0
    end
    return false
end

function UP.check(manual)
    if UP.state == "checking" or UP.state == "updating" then return end
    UP.state = "checking"
    UP.err = nil
    if manual then C.toast("Checking for updates...", 1.5) end

    local ps = string.format(
        "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; " ..
        "$r = Invoke-RestMethod -Uri '%s' -Headers @{'User-Agent'='Satori-Updater'} -TimeoutSec 6; " ..
        "$zip = ($r.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1).browser_download_url; " ..
        "Write-Output (@{tag=$r.tag_name; url=$r.html_url; zip=$zip} | ConvertTo-Json -Compress)",
        API_URL)

    mp.command_native_async({
        name = "subprocess", playback_only = false, capture_stdout = true, capture_stderr = true,
        args = { "powershell", "-NoProfile", "-Command", ps },
    }, function(ok, res)
        st.update_checked_at = os.time()
        C.save_state()
        local out = (ok and type(res) == "table" and res.status == 0) and (res.stdout or "") or ""
        local data = utils.parse_json((out:gsub("^%s+", ""):gsub("%s+$", "")))
        if type(data) ~= "table" or not data.tag then
            UP.state = manual and "error" or "idle"
            UP.err = "Could not reach GitHub"
            if manual then C.toast("Update check failed (offline?)", 2.0) end
            return
        end
        if UP.is_newer(data.tag, cfg.VERSION) then
            UP.latest = { tag = data.tag, url = data.url or ("https://github.com/" .. REPO .. "/releases/latest"), zip_url = data.zip }
            UP.state = "available"
            if manual then C.toast("Update available: " .. data.tag, 2.5) end
        else
            UP.latest = nil
            UP.state = "up_to_date"
            if manual then C.toast("Satori " .. cfg.VERSION .. " is up to date", 1.8) end
        end
    end)
end

function UP.open_notes()
    local url = (UP.latest and UP.latest.url) or ("https://github.com/" .. REPO .. "/releases")
    mp.command_native_async({
        name = "subprocess", playback_only = false,
        args = { "powershell", "-NoProfile", "-Command", "Start-Process '" .. url:gsub("'", "''") .. "'" },
    }, function() end)
end

function UP.install_now()
    if UP.state == "updating" then return end
    local lat = UP.latest
    if not lat or not lat.zip_url or lat.zip_url == "" then
        UP.open_notes()
        return
    end
    UP.state = "updating"
    UP.err = nil
    C.toast("Downloading Satori " .. lat.tag .. "...", 3.0)

    local zip_url = lat.zip_url:gsub("'", "''")
    local ps = string.format(
        "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; " ..
        "$tmp = Join-Path $env:TEMP ('satori-upd-' + [guid]::NewGuid()); " ..
        "New-Item -ItemType Directory -Force $tmp | Out-Null; " ..
        "try { " ..
        "  $z = Join-Path $tmp 'satori.zip'; " ..
        "  Invoke-WebRequest -Uri '%s' -OutFile $z -Headers @{'User-Agent'='Satori-Updater'} -TimeoutSec 30; " ..
        "  $ex = Join-Path $tmp 'ex'; " ..
        "  Add-Type -AssemblyName System.IO.Compression.FileSystem; " ..
        "  [System.IO.Compression.ZipFile]::ExtractToDirectory($z, $ex); " ..
        "  $inst = Get-ChildItem $ex -Recurse -Filter 'install.ps1' | Select-Object -First 1; " ..
        "  if (-not $inst) { throw 'install.ps1 not found in release archive' }; " ..
        "  & powershell -NoProfile -ExecutionPolicy Bypass -File $inst.FullName -Quiet; " ..
        "  if ($LASTEXITCODE -ne 0) { throw ('installer exited with code ' + $LASTEXITCODE) }; " ..
        "  Write-Output 'SATORI_UPDATE_OK' " ..
        "} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }",
        zip_url)

    mp.command_native_async({
        name = "subprocess", playback_only = false, capture_stdout = true, capture_stderr = true,
        args = { "powershell", "-NoProfile", "-Command", ps },
    }, function(ok, res)
        local out = (ok and type(res) == "table") and (res.stdout or "") or ""
        if ok and type(res) == "table" and res.status == 0 and out:find("SATORI_UPDATE_OK", 1, true) then
            UP.state = "updated"
            C.toast("Updated to " .. lat.tag .. "! Restart mpv to apply.", 4.0)
        else
            UP.state = "error"
            UP.err = "Update failed - try manual download"
            C.toast("Update failed (open Release notes to download manually)", 3.0)
        end
    end)
end

function UP.startup_check()
    st.launch_count = (st.launch_count or 0) + 1
    C.save_state()
    if UP.should_auto_check() then
        mp.add_timeout(3.0, function() UP.check(false) end)
    end
end

return UP
