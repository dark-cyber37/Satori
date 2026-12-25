-- features.lua - Playback features: themes, night mode, A-B loop, compare, series tracks,
-- enhancements, progress, subtitles, file dialog, sleep timer, bookmarks, quality, UI, window, skip

local C = require("ctx")
local mp, utils, st, T, cfg = C.mp, C.utils, C.st, C.T, C.cfg
local F = C.F

function F.cycle_theme()
    st.theme = st.theme % #cfg.THEMES + 1
    C.apply_theme(st.theme)
    C.save_state()
    C.toast("Theme: " .. T.name, 1.5)
end

function F.cycle_mini()
    local order = { "windowed", "always", "off" }
    for i, m in ipairs(order) do
        if m == st.mini_mode then
            st.mini_mode = order[i % #order + 1]
            break
        end
    end
    C.save_state()
    C.toast("Mini bar: " .. cfg.MINI_LABEL[st.mini_mode], 1.6)
end

------------------------------------------------------------------
-- Night mode, A-B loop, stats, before/after compare, per-series tracks
------------------------------------------------------------------
local NIGHT_FILTERS = {
    off    = "",
    light  = "@satori-night:lavfi=[acompressor=threshold=0.125:ratio=3:attack=20:release=250:makeup=2]",
    strong = "@satori-night:lavfi=[acompressor=threshold=0.063:ratio=6:attack=15:release=200:makeup=4,alimiter=limit=0.95]",
}

function F.apply_night()
    mp.commandv("af", "remove", "@satori-night")
    local flt = NIGHT_FILTERS[st.night]
    if flt and flt ~= "" then mp.commandv("af", "add", flt) end
end

function F.cycle_night()
    local order = { "off", "light", "strong" }
    for i, m in ipairs(order) do
        if m == st.night then
            st.night = order[i % #order + 1]
            break
        end
    end
    F.apply_night()
    C.save_state()
    C.toast("Night mode: " .. cfg.NIGHT_LABEL[st.night], 1.5)
end

function F.ab_state()
    local a = mp.get_property_native("ab-loop-a")
    local b = mp.get_property_native("ab-loop-b")
    return (type(a) == "number") and a or nil, (type(b) == "number") and b or nil
end

function F.ab_cycle()
    local a, b = F.ab_state()
    local pos = mp.get_property_number("time-pos")
    if not pos then return end
    if not a then
        mp.set_property_number("ab-loop-a", pos)
        C.toast("Loop start A: " .. C.fmt_time(pos), 1.6)
    elseif not b then
        if pos <= a + 0.2 then C.toast("Pick B after A", 1.5) return end
        mp.set_property_number("ab-loop-b", pos)
        C.toast("Looping " .. C.fmt_time(a) .. " - " .. C.fmt_time(pos), 1.8)
    else
        mp.set_property("ab-loop-a", "no")
        mp.set_property("ab-loop-b", "no")
        C.toast("Loop cleared", 1.4)
    end
end

function F.toggle_stats()
    st.stats_on = not st.stats_on
    C.save_state()
    C.toast("Stats " .. (st.stats_on and "on" or "off"), 1.2)
end

-- before / after: strip shaders, denoise and deband, then put them back exactly
function F.cmp_apply_original()
    if st.cmp_active then return end
    st.cmp_snap = {
        shaders = mp.get_property_native("glsl-shaders"),
        vf = mp.get_property_native("vf"),
        deband = mp.get_property_bool("deband") == true,
    }
    st.cmp_active = true
    mp.set_property_native("glsl-shaders", {})
    mp.set_property_native("vf", {})
    mp.set_property_bool("deband", false)
end

function F.cmp_restore()
    if not st.cmp_active then return end
    local snap = st.cmp_snap or {}
    st.cmp_active = false
    st.cmp_snap = nil
    mp.set_property_native("glsl-shaders", snap.shaders or {})
    mp.set_property_native("vf", snap.vf or {})
    mp.set_property_bool("deband", snap.deband == true)
end

function F.cmp_toggle_stay()
    if st.cmp_active then
        st.cmp_stay = false
        F.cmp_restore()
        C.toast("Enhanced", 1.0)
    else
        F.cmp_apply_original()
        st.cmp_stay = true
    end
end

function F.cmp_key(e)
    local now = mp.get_time()
    if e.event == "down" then
        if st.cmp_stay then
            st.cmp_stay = false
            F.cmp_restore()
            st.cmp_skip_up = true
        else
            F.cmp_apply_original()
        end
    elseif e.event == "up" then
        if st.cmp_skip_up then st.cmp_skip_up = false return end
        if st.cmp_stay then return end
        if now - st.cmp_last_tap < 0.35 then
            st.cmp_stay = true          -- double tap: stay on the original
            st.cmp_last_tap = -10
        else
            st.cmp_last_tap = now
            F.cmp_restore()
        end
    elseif e.event == "press" then
        F.cmp_toggle_stay()
    end
end

-- remember audio / subtitle choice per folder (series)
function F.series_key()
    local path = mp.get_property("path")
    if not path or path:find("^%a[%w+.-]*://") then return nil end
    if not (path:match("^%a:[/\\]") or path:match("^[/\\]")) then
        path = utils.join_path(mp.get_property("working-directory") or "", path)
    end
    local dir = utils.split_path(path)
    if not dir or dir == "" then return nil end
    return (dir:lower():gsub("/", "\\"))
end

local function selected_track(kind)
    for _, t in ipairs(mp.get_property_native("track-list") or {}) do
        if t.type == kind and t.selected and (t["main-selection"] == nil or t["main-selection"] == 0) then
            return t
        end
    end
    return nil
end

function F.remember_tracks()
    if not st.mem_ready then return end
    local key = F.series_key()
    if not key then return end
    local m = st.series[key] or {}
    local a = selected_track("audio")
    if a then
        m.alang, m.atitle = a.lang or false, a.title or false
    end
    local sb = selected_track("sub")
    if sb then
        m.slang, m.stitle, m.soff = sb.lang or false, sb.title or false, false
    else
        m.soff = true
    end
    st.series[key] = m
    C.save_state()
end

function F.apply_memory()
    local key = F.series_key()
    local m = key and st.series[key]
    if not m then return end
    local tracks = mp.get_property_native("track-list") or {}
    local function pick(kind, lang, title)
        if not lang then return nil end
        local best = nil
        for _, t in ipairs(tracks) do
            if t.type == kind and t.lang == lang then
                if title and t.title == title then return t end
                best = best or t
            end
        end
        return best
    end
    local at = pick("audio", m.alang, m.atitle)
    if at and not at.selected then mp.set_property("aid", tostring(at.id)) end
    if m.soff then
        mp.set_property("sid", "no")
    else
        local stk = pick("sub", m.slang, m.stitle)
        if stk and not stk.selected then mp.set_property("sid", tostring(stk.id)) end
    end
end

------------------------------------------------------------------
-- Enhancement state readers (mirrors enhance-toggles.lua)
------------------------------------------------------------------
function F.neural_kind()
    local list = mp.get_property_native("glsl-shaders")
    if type(list) ~= "table" then return nil end
    for _, v in ipairs(list) do
        if type(v) == "string" then
            if v:find("ArtCNN", 1, true) then return "anime" end
            if v:find("FSRCNNX", 1, true) then return "live" end
        end
    end
    return nil
end

function F.is_anime_path()
    local d = ((mp.get_property("path") or ""):lower():match("^(.*[/\\])") or "")
    return (d:find("%f[%a]anime%f[%A]") or d:find("%f[%a]animation%f[%A]")
        or d:find("%f[%a]cartoon%f[%A]") or d:find("%f[%a]cartoons%f[%A]")) ~= nil
end

function F.current_mode()
    return F.neural_kind() or (F.is_anime_path() and "anime" or "live")
end

function F.deband_on()
    return mp.get_property_bool("deband") == true
end

function F.denoise_on()
    local vf = mp.get_property_native("vf")
    if type(vf) ~= "table" then return false end
    for _, f in ipairs(vf) do
        if type(f) == "table" and f.enabled ~= false then
            if f.label == "satori-denoise" then return true end
            if f.name == "lavfi" then
                local g = (f.params and f.params.graph) or ""
                if g:find("hqdn3d", 1, true) then return true end
            end
        end
    end
    return false
end

------------------------------------------------------------------
-- Progress, subtitle style, file dialog, sleep timer, bookmarks, quality, UI, window
------------------------------------------------------------------
function F.record_progress()
    local c = st.cur_file
    if not c or not c.path or not c.dur or c.dur < 60 or not c.pos then return end
    local key = (c.path:lower():gsub("/", "\\"))
    for i = #st.recent, 1, -1 do
        if type(st.recent[i]) ~= "table" or ((st.recent[i].path or ""):lower():gsub("/", "\\")) == key then
            table.remove(st.recent, i)
        end
    end
    table.insert(st.recent, 1, {
        path = c.path, title = c.title or "?", pos = math.floor(c.pos),
        dur = math.floor(c.dur), done = (c.dur - c.pos) < 45,
    })
    while #st.recent > 20 do table.remove(st.recent) end
    st.seen[key] = {
        p = math.floor(c.pos), d = math.floor(c.dur),
        done = (c.dur - c.pos) < 45, t = os.time(),
    }
    do                                                          -- keep at most 1500 files
        local n, ks = 0, {}
        for k, v in pairs(st.seen) do n = n + 1; ks[#ks + 1] = { k = k, t = (type(v) == "table" and v.t) or 0 } end
        if n > 1500 then
            table.sort(ks, function(a, b) return a.t < b.t end)
            for i = 1, n - 1400 do st.seen[ks[i].k] = nil end
        end
    end
    C.save_state()
end

function F.progress_tick()
    if not st.cur_file then return end
    local pos = mp.get_property_number("time-pos")
    local dur = mp.get_property_number("duration")
    if pos then st.cur_file.pos = pos end
    if dur then st.cur_file.dur = dur end
    st.prog_n = st.prog_n + 1
    if st.prog_n % 20 == 0 and not mp.get_property_bool("pause") then F.record_progress() end
end

local SUB_COLORS  = { White = "#FFFFFF", Yellow = "#FFE066", Gray = "#C8C8C8" }
local SUB_OUTLINE = { Thin = 1.5, Normal = 3, Thick = 4.5 }

local function set_first(names, val)
    for _, n in ipairs(names) do
        if mp.set_property_native(n, val) then return true end
    end
    return false
end

local SUB_FONTS   = { Default = "sans-serif", ["Segoe UI"] = "Segoe UI", Trebuchet = "Trebuchet MS",
                      Arial = "Arial", Verdana = "Verdana" }

function F.apply_subs_style()
    local s = st.subs
    mp.set_property("sub-font", SUB_FONTS[s.font] or "sans-serif")
    mp.set_property("sub-color", SUB_COLORS[s.color] or "#FFFFFF")
    set_first({ "sub-outline-size", "sub-border-size" }, SUB_OUTLINE[s.outline] or 3)
    local box_ok = true
    if s.box then
        mp.set_property("sub-back-color", "#99000000")
        box_ok = mp.set_property("sub-border-style", "background-box") and true or false
    else
        mp.set_property("sub-border-style", "outline-and-shadow")
    end
    mp.set_property("sub-ass-override", s.override and "force" or "yes")
    return box_ok
end

function F.apply_subs()
    mp.set_property_number("sub-scale", tonumber(st.subs.scale) or 1)
    mp.set_property_number("sub-pos", tonumber(st.subs.pos) or 100)
    F.apply_subs_style()
end

function F.capture_subs()
    st.subs.scale = math.floor((mp.get_property_number("sub-scale") or 1) * 100 + 0.5) / 100
    st.subs.pos = math.floor((mp.get_property_number("sub-pos") or 100) + 0.5)
    C.save_state()
end

function F.open_folder(path)
    if not path or path == "" then return end
    local p = (path:gsub("/", "\\"))
    mp.command_native_async({
        name = "subprocess", playback_only = false,
        args = { "explorer.exe", "/select," .. p },
    }, function() end)
end

function F.open_file_dialog()
    local ps = [[Add-Type -AssemblyName System.Windows.Forms; [Console]::OutputEncoding = [Text.Encoding]::UTF8; $f = New-Object System.Windows.Forms.Form; $f.TopMost = $true; $f.StartPosition = 'Manual'; $f.Location = New-Object System.Drawing.Point(-32000,-32000); $f.ShowInTaskbar = $false; $d = New-Object System.Windows.Forms.OpenFileDialog; $d.Title = 'Open video'; $d.Filter = 'Videos|*.mkv;*.mp4;*.avi;*.webm;*.mov;*.m4v;*.ts;*.m2ts;*.wmv;*.flv;*.mpg;*.mpeg|All files|*.*'; if ($d.ShowDialog($f) -eq 'OK') { Write-Output $d.FileName }; $f.Dispose()]]
    mp.command_native_async({
        name = "subprocess", args = { "powershell", "-NoProfile", "-STA", "-Command", ps },
        capture_stdout = true, playback_only = false,
    }, function(ok, res)
        if ok and type(res) == "table" and res.stdout then
            local f = res.stdout:gsub("[\r\n]+$", "")
            if f ~= "" then mp.commandv("loadfile", f, "replace") end
        end
    end)
end

local function sleep_now()
    st.sleep = nil
    mp.set_property_bool("pause", true)
    C.toast("Sleep timer: paused", 3)
    mp.add_timeout(0.6, function() mp.set_property_bool("window-minimized", true) end)
end

function F.set_sleep(mins)
    if mins == nil then
        st.sleep = nil
        C.toast("Sleep timer off", 1.4)
    elseif mins == "eof" then
        st.sleep = { mode = "eof" }
        C.toast("Sleep after this episode", 1.6)
    else
        st.sleep = { mode = "time", at = mp.get_time() + mins * 60 }
        C.toast("Sleep in " .. mins .. " min", 1.6)
    end
end

function F.sleep_status()
    if not st.sleep then return "OFF" end
    if st.sleep.mode == "eof" then return "Episode" end
    return math.max(0, math.ceil((st.sleep.at - mp.get_time()) / 60)) .. " min"
end

function F.sleep_tick()
    local s = st.sleep
    if not s then return end
    if s.mode == "time" then
        if mp.get_time() >= s.at then sleep_now() end
    else
        local dur = mp.get_property_number("duration")
        local pos = mp.get_property_number("time-pos")
        if mp.get_property_bool("eof-reached") or (dur and pos and dur - pos <= 1) then sleep_now() end
    end
end

function F.bm_key()
    return st.cur_file and st.cur_file.path and (st.cur_file.path:lower():gsub("/", "\\")) or nil
end

function F.add_bookmark()
    local k = F.bm_key()
    local pos = mp.get_property_number("time-pos")
    if not k or not pos then return end
    local list = st.bm[k] or {}
    for _, t in ipairs(list) do
        if math.abs(t - pos) < 2 then C.toast("Bookmark already here", 1.2) return end
    end
    list[#list + 1] = math.floor(pos)
    table.sort(list)
    while #list > 50 do table.remove(list, 1) end
    st.bm[k] = list
    C.save_state()
    C.toast("Bookmark at " .. C.fmt_time(pos), 1.5)
end

local PERF_MAP = {
    { "FSRCNNX_x2_16-0-4-1.glsl", "FSRCNNX_x2_8-0-4-1.glsl" },
    { "ArtCNN_C4F32_DS.glsl", "ArtCNN_C4F16_DS.glsl" },
}

function F.remap_shaders()
    local list = mp.get_property_native("glsl-shaders")
    if type(list) ~= "table" then return end
    local out, changed = {}, false
    for i, v in ipairs(list) do
        local nv = v
        for _, pair in ipairs(PERF_MAP) do
            local from, to = pair[1], pair[2]
            if st.perf ~= "balanced" then from, to = to, from end
            local pat = (from:gsub("%p", "%%%0"))
            nv = (nv:gsub(pat, to))
        end
        if nv ~= v then changed = true end
        out[i] = nv
    end
    if changed then mp.set_property_native("glsl-shaders", out) end
end

function F.toggle_perf()
    st.perf = (st.perf == "balanced") and "max" or "balanced"
    C.save_state()
    F.remap_shaders()
    C.toast("Quality: " .. ((st.perf == "balanced") and "Balanced (lighter)" or "Max"), 1.6)
end

function F.apply_ui()
    cfg.HIDE_AFTER = C.clamp(tonumber(st.ui.hide) or 3, 1, 10)
    cfg.BG_ALPHA = math.floor(C.clamp(tonumber(st.ui.trans) or 23, 0, 90) / 100 * 255 + 0.5)
    cfg.WIDTH_FRAC = C.clamp(tonumber(st.ui.width) or 55, 55, 90) / 100
end

function F.save_window()
    local fs = mp.get_property_bool("fullscreen")
    local mx = mp.get_property_bool("window-maximized")
    st.win = st.win or {}
    st.win.fs, st.win.max = fs and true or false, mx and true or false
    if not fs and not mx then
        local d = mp.get_property_native("osd-dimensions")
        if type(d) == "table" and (d.w or 0) > 200 and (d.h or 0) > 150 then
            st.win.w, st.win.h = math.floor(d.w), math.floor(d.h)
        end
    end
    C.save_state()
end

------------------------------------------------------------------
-- Skip Opening (chapter-based)
------------------------------------------------------------------
local function is_intro_title(title)
    title = (title or ""):lower()
    return title:find("opening", 1, true) ~= nil or title:find("intro", 1, true) ~= nil
        or title:match("^op%s*%d*$") ~= nil or title:match("^op[%s%p]") ~= nil
end

local function intro_chapter(pos, dur)
    local ch = st.chapters or {}
    local has = false
    for i, c in ipairs(ch) do
        if is_intro_title(c.title) then
            has = true
            local s0 = c.time or 0
            local e0 = (ch[i + 1] and ch[i + 1].time) or dur
            if pos >= s0 - 2 and pos < e0 - 2 then
                local t = (c.title or ""):lower()
                return { finish = e0, label = t:find("intro", 1, true) and "Intro" or "Opening" }, true
            end
        end
    end
    return nil, has
end

function F.skip_info()
    if st.skip_secs <= 0 or st.skip_done then return nil end
    local dur = mp.get_property_number("duration")
    local pos = mp.get_property_number("time-pos") or st.last_pos   -- time-pos blinks nil during seeks
    if not dur or not pos then return nil end
    local oc = intro_chapter(pos, dur)
    if oc then return { label = "Skip " .. oc.label, abs = oc.finish } end
    return nil
end

return F
