-- pill-osc.lua  -  Satori floating "pill" playback controls for mpv
-- Needs: enhance-toggles.lua (for the Neural / Deband / Denoise / Mode tiles)
--
-- Features
--   * floating pill, auto-hide, slide + fade animation, mini progress line when hidden
--   * slim top bar + mode badge, playlist drawer with season grouping & hover thumbnails
--   * "Skip Opening" button on episodes with Opening / Intro chapters
--   * "..." tools panel: neural/deband/denoise/mode, picture sliders, sync delays,
--     subtitle styling, sleep timer, bookmarks, rebindable shortcuts, themes
--   * chapter ticks + chapter name + thumbfast preview in the seek tooltip
--   * hold left mouse on the RIGHT half of the video = 2x speed
-- Mouse: click video = pause/play, double-click = fullscreen, wheel = volume.

local mp = require 'mp'
local utils = require 'mp.utils'

------------------------------------------------------------------
-- Settings (safe to tweak)
------------------------------------------------------------------
local WIDTH_FRAC       = 0.55     -- pill width as a fraction of window width
local HIDE_AFTER       = 3.0      -- seconds of mouse inactivity before hiding
local FADE_TIME        = 0.22
local BG_ALPHA         = 0x3A     -- pill background: 0 = solid, 255 = invisible
local FONT             = "Segoe UI"
local HOLD_SPEED       = 2.0      -- hold-to-speed rate
local HOLD_DELAY       = 0.30     -- seconds to hold before speed kicks in
local VOL_MAX          = 130    -- highest volume the slider / number allows
local TOPBAR_H         = 40     -- top window bar height (at 1080p)
local UPNEXT_SECS      = 20     -- "Up next" card appears this many seconds before the end

local THEMES = {
    { name = "Neutral", bg = "181818", line = "6A6A6A", text = "F0F0F0", dim = "8C8C8C", accent = "FFFFFF" },
    { name = "Amber",   bg = "1C1712", line = "7A6247", text = "F5EBDD", dim = "9A8B78", accent = "FFB454" },
    { name = "Anime",   bg = "1D1626", line = "7B5C94", text = "F6E9FA", dim = "9A87A8", accent = "F27BC4" },
    { name = "Blue",    bg = "121821", line = "4A6580", text = "E6EEF7", dim = "8497AA", accent = "5AB4FF" },
}

local VIDEO_EXT = { mkv = true, mp4 = true, avi = true, webm = true, mov = true, m4v = true,
                    ts = true, m2ts = true, flv = true, wmv = true, mpg = true, mpeg = true }

------------------------------------------------------------------
-- State
------------------------------------------------------------------
local st = {
    mouse_x = -1, mouse_y = -1, mouse_in = false,
    last_activity = -100, fade = 0,
    drag = nil, drag_hit = nil, pressed = nil, press_hit = nil, hover = nil,
    layer = nil,
    pl = nil, pl_rect = nil,               -- playlist drawer (left side)
    E = {}, geo = nil,
    tracks = {}, chapters = {},
    last_seek = 0,
    dbl_time = -10, last_click = -10, pause_before = nil,
    swallow = false, on_ui = false,
    theme = 1, skip_secs = 85, skip_done = false, skip_a = 0, skip_rect = nil,
    mini_mode = "windowed",               -- thin progress line when the pill is hidden: always | windowed | off
    notify = true,                        -- volume / pause / speed / seek notifications
    time_mode = "elapsed",                -- bottom-left time label: elapsed | remaining
    vol_hud = nil, vol_seen = nil, mute_seen = nil,
    pause_notified = nil, pause_timer = nil, speed_seen = nil, speed_quiet = -10,
    pre_seek_pos = nil, last_pos = nil, quiet_seek_until = -10, loaded_at = -10,
    stats_on = false, night = "off",
    cmp_active = false, cmp_stay = false, cmp_snap = nil, cmp_last_tap = -10, cmp_skip_up = false,
    series = {}, mem_ready = false, mem_timer = nil,
    hover_prev = nil, hover_t = 0, skip_info = nil,
    subs = { scale = 1, pos = 100, color = "White", outline = "Normal", box = false, override = false },
    seen = {},                            -- per-file progress for the playlist marks (path -> p, d, done, t)
    recent = {}, autonext = true, cur_file = nil, resume = nil, prog_n = 0,
    up_cancel = false, up_fired = false, up_a = 0, next_ep = nil, next_ep_ready = false,
    up_rect = nil, up_play_r = nil, up_cancel_r = nil,
    thumb_info = nil, thumb_shown = false, thumb_key = nil, thumb_frame = false,
    fhits = {}, fcards = {}, fhits_new = {}, fcards_new = {}, idle = false,
    resume_card = nil, sleep = nil, bm = {}, perf = "max", lightscrub = true, scrub_snap = nil,
    ui = { hide = 3, trans = 23, width = 55 }, win = nil, menu_at = nil,
    keys = {}, capture = nil, cap_names = nil, conflict = nil,
    toast = nil,
    hold_timer = nil, holding = false, prev_speed = 1,
    last_mini = 0,
    disp_seek = 0, disp_vol = 0,          -- smoothed positions actually drawn
    drag_frac = nil, hold_until = nil,    -- seek preview (follows the mouse, not the video)
    seek_busy = false, seek_pending = nil,
}

local T = {}                              -- active theme colours (BGR for ASS)
local ev = {}                             -- ASS events built each frame
local AF = nil                            -- alpha factor override (nil = pill fade)
local overlay = mp.create_osd_overlay("ass-events")
local overlay_on = false
local last_render = mp.get_time()
local ticker = nil

------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------
local function clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

local function hex2(n)
    return string.format("%02X", math.floor(clamp(n, 0, 255) + 0.5))
end

local function alf(base, f)
    return hex2(255 - (255 - base) * f)
end

local function al(base)
    return alf(base, AF or st.fade)
end

local function bgr(rgb)
    return rgb:sub(5, 6) .. rgb:sub(3, 4) .. rgb:sub(1, 2)
end

local function esc(s)
    s = tostring(s or "")
    s = s:gsub("\\", "/"):gsub("{", "("):gsub("}", ")")
    return s
end

local function trunc(s, n)
    if #s <= n then return s end
    s = s:sub(1, n - 1)
    s = s:gsub("[\192-\255][\128-\191]*$", "")
    return s .. "..."
end

local function point_in(r, x, y)
    return r ~= nil and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

local function fmt_time(t)
    if not t or t < 0 then t = 0 end
    t = math.floor(t)
    local h = math.floor(t / 3600)
    local m = math.floor((t % 3600) / 60)
    local s = t % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%02d:%02d", m, s)
end

local function fmt_speed(s)
    local t = string.format("%.2f", s)
    t = t:gsub("0+$", ""):gsub("%.$", "")
    return t .. "x"
end

local function track_label(t)
    local label = tostring(t.id) .. ". " .. (t.lang and t.lang:upper() or "UND")
    if t.title and t.title ~= "" then
        label = label .. " - " .. t.title
    end
    return trunc(label, 44)
end

local function natkey(s)
    return (s:lower():gsub("%d+", function(d) return string.format("%012d", tonumber(d) or 0) end))
end

------------------------------------------------------------------
-- Theme + saved settings
------------------------------------------------------------------
local function apply_theme(i)
    local th = THEMES[i] or THEMES[1]
    T.bg, T.line, T.text, T.dim, T.accent = bgr(th.bg), bgr(th.line), bgr(th.text), bgr(th.dim), bgr(th.accent)
    T.name = th.name
end

local STATE_FILE = mp.command_native({ "expand-path", "~~/pill-osc-state.json" })

local function load_state()
    if not STATE_FILE then return end
    local function read_json(p)
        local f = io.open(p, "r")
        if not f then return nil end
        local s = f:read("*a")
        f:close()
        local parsed = utils.parse_json(s)
        return type(parsed) == "table" and parsed or nil
    end
    local t = read_json(STATE_FILE) or read_json(STATE_FILE .. ".bak")
    if type(t) == "table" then
        if type(t.theme) == "number" and THEMES[t.theme] then st.theme = t.theme end
        if type(t.skip) == "number" then st.skip_secs = t.skip end
        if t.mini == "always" or t.mini == "windowed" or t.mini == "off" then st.mini_mode = t.mini end
        if type(t.notify) == "boolean" then st.notify = t.notify end
        if t.time == "elapsed" or t.time == "remaining" then st.time_mode = t.time end
        if type(t.stats) == "boolean" then st.stats_on = t.stats end
        if t.night == "off" or t.night == "light" or t.night == "strong" then st.night = t.night end
        if type(t.series) == "table" then st.series = t.series end
        if type(t.recent) == "table" then st.recent = t.recent end
        if type(t.seen) == "table" then st.seen = t.seen end
        for _, r in ipairs(st.recent) do                       -- first run: start from the history
            if type(r) == "table" and r.path then
                local k = (r.path:lower():gsub("/", "\\"))
                if not st.seen[k] then st.seen[k] = { p = r.pos, d = r.dur, done = r.done, t = 0 } end
            end
        end
        if type(t.autonext) == "boolean" then st.autonext = t.autonext end
        if type(t.bm) == "table" then st.bm = t.bm end
        if type(t.keys) == "table" then st.keys = t.keys end
        if t.perf == "max" or t.perf == "balanced" then st.perf = t.perf end
        if type(t.lightscrub) == "boolean" then st.lightscrub = t.lightscrub end
        if type(t.win) == "table" then st.win = t.win end
        if type(t.ui) == "table" then
            for k, v in pairs(t.ui) do if type(v) == "number" then st.ui[k] = v end end
        end
        if type(t.subs) == "table" then
            for k, v in pairs(t.subs) do st.subs[k] = v end
        end
    end
end

local function save_state()
    if not STATE_FILE then return end
    local payload = utils.format_json({ theme = st.theme, skip = st.skip_secs, mini = st.mini_mode,
                                        notify = st.notify, time = st.time_mode,
                                        stats = st.stats_on, night = st.night, series = st.series,
                                        recent = st.recent, autonext = st.autonext, subs = st.subs,
                                        bm = st.bm, perf = st.perf, lightscrub = st.lightscrub,
                                        ui = st.ui, win = st.win, keys = st.keys, seen = st.seen })
    if not payload then return end
    local tmp = STATE_FILE .. ".tmp"
    local bak = STATE_FILE .. ".bak"
    local f = io.open(tmp, "wb")
    if not f then return end
    local ok = f:write(payload)
    f:close()
    if not ok then os.remove(tmp); return end
    os.remove(bak)
    os.rename(STATE_FILE, bak)
    if os.rename(tmp, STATE_FILE) then
        os.remove(bak)
    else
        os.rename(bak, STATE_FILE)
        os.remove(tmp)
    end
end

load_state()
apply_theme(st.theme)

local function toast(msg, secs)
    local now = mp.get_time()
    st.toast = { text = msg, t0 = now, t1 = now + (secs or 1.6) }
    if ticker then ticker.timeout = 1 / 60 end
end

local function show_vol()
    if not st.notify then return end
    local now = mp.get_time()
    st.vol_hud = { t0 = now, t1 = now + 1.5 }
    if ticker then ticker.timeout = 1 / 60 end
end

local function cycle_theme()
    st.theme = st.theme % #THEMES + 1
    apply_theme(st.theme)
    save_state()
    toast("Theme: " .. T.name, 1.5)
end

local MINI_LABEL = { always = "Always", windowed = "Windowed only", off = "Off" }

local function cycle_mini()
    local order = { "windowed", "always", "off" }
    for i, m in ipairs(order) do
        if m == st.mini_mode then
            st.mini_mode = order[i % #order + 1]
            break
        end
    end
    save_state()
    toast("Mini bar: " .. MINI_LABEL[st.mini_mode], 1.6)
end

------------------------------------------------------------------
-- Night mode, A-B loop, stats, before/after compare, per-series tracks
------------------------------------------------------------------
local NIGHT_FILTERS = {
    off    = "",
    light  = "@satori-night:lavfi=[acompressor=threshold=0.125:ratio=3:attack=20:release=250:makeup=2]",
    strong = "@satori-night:lavfi=[acompressor=threshold=0.063:ratio=6:attack=15:release=200:makeup=4,alimiter=limit=0.95]",
}
local NIGHT_LABEL = { off = "Off", light = "Light", strong = "Strong" }

local function apply_night()
    mp.commandv("af", "remove", "@satori-night")
    local flt = NIGHT_FILTERS[st.night]
    if flt and flt ~= "" then mp.commandv("af", "add", flt) end
end

local function cycle_night()
    local order = { "off", "light", "strong" }
    for i, m in ipairs(order) do
        if m == st.night then
            st.night = order[i % #order + 1]
            break
        end
    end
    apply_night()
    save_state()
    toast("Night mode: " .. NIGHT_LABEL[st.night], 1.5)
end

local function ab_state()
    local a = mp.get_property_native("ab-loop-a")
    local b = mp.get_property_native("ab-loop-b")
    return (type(a) == "number") and a or nil, (type(b) == "number") and b or nil
end

local function ab_cycle()
    local a, b = ab_state()
    local pos = mp.get_property_number("time-pos")
    if not pos then return end
    if not a then
        mp.set_property_number("ab-loop-a", pos)
        toast("Loop start A: " .. fmt_time(pos), 1.6)
    elseif not b then
        if pos <= a + 0.2 then toast("Pick B after A", 1.5) return end
        mp.set_property_number("ab-loop-b", pos)
        toast("Looping " .. fmt_time(a) .. " - " .. fmt_time(pos), 1.8)
    else
        mp.set_property("ab-loop-a", "no")
        mp.set_property("ab-loop-b", "no")
        toast("Loop cleared", 1.4)
    end
end

local function toggle_stats()
    st.stats_on = not st.stats_on
    save_state()
    toast("Stats " .. (st.stats_on and "on" or "off"), 1.2)
end

-- before / after: strip shaders, denoise and deband, then put them back exactly
local function cmp_apply_original()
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

local function cmp_restore()
    if not st.cmp_active then return end
    local snap = st.cmp_snap or {}
    st.cmp_active = false
    st.cmp_snap = nil
    mp.set_property_native("glsl-shaders", snap.shaders or {})
    mp.set_property_native("vf", snap.vf or {})
    mp.set_property_bool("deband", snap.deband == true)
end

local function cmp_toggle_stay()
    if st.cmp_active then
        st.cmp_stay = false
        cmp_restore()
        toast("Enhanced", 1.0)
    else
        cmp_apply_original()
        st.cmp_stay = true
    end
end

local function cmp_key(e)
    local now = mp.get_time()
    if e.event == "down" then
        if st.cmp_stay then
            st.cmp_stay = false
            cmp_restore()
            st.cmp_skip_up = true
        else
            cmp_apply_original()
        end
    elseif e.event == "up" then
        if st.cmp_skip_up then st.cmp_skip_up = false return end
        if st.cmp_stay then return end
        if now - st.cmp_last_tap < 0.35 then
            st.cmp_stay = true          -- double tap: stay on the original
            st.cmp_last_tap = -10
        else
            st.cmp_last_tap = now
            cmp_restore()
        end
    elseif e.event == "press" then
        cmp_toggle_stay()
    end
end

-- remember audio / subtitle choice per folder (series)
local function series_key()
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

local function remember_tracks()
    if not st.mem_ready then return end
    local key = series_key()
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
    save_state()
end

local function apply_memory()
    local key = series_key()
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
local function neural_kind()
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

local function is_anime_path()
    local d = ((mp.get_property("path") or ""):lower():match("^(.*[/\\])") or "")
    return (d:find("%f[%a]anime%f[%A]") or d:find("%f[%a]animation%f[%A]")
        or d:find("%f[%a]cartoon%f[%A]") or d:find("%f[%a]cartoons%f[%A]")) ~= nil
end

local function current_mode()
    return neural_kind() or (is_anime_path() and "anime" or "live")
end

local function deband_on()
    return mp.get_property_bool("deband") == true
end

local function denoise_on()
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
-- Episodes (folder browsing)
------------------------------------------------------------------
local function scan_dir()
    local path = mp.get_property("path")
    if not path or path:find("^%a[%w+.-]*://") then return nil end
    if not (path:match("^%a:[/\\]") or path:match("^[/\\]")) then
        path = utils.join_path(mp.get_property("working-directory") or "", path)
    end
    local dir, file = utils.split_path(path)
    local files = utils.readdir(dir, "files")
    if not files then return nil end
    local list = {}
    for _, f in ipairs(files) do
        local ext = f:match("%.([^.]+)$")
        if ext and VIDEO_EXT[ext:lower()] then list[#list + 1] = f end
    end
    table.sort(list, function(a, b) return natkey(a) < natkey(b) end)
    return dir, file, list
end

-- Playlist drawer state and functions live in one table (Lua allows only 200 locals here)
local PL = { W = 380, ANIM = 0.18, ROW = 40 }      -- width, row height (1080p), slide time

-- Season folders: siblings named like "Season 1", "S02", "Part 3", "Cour 2" or just "2",
-- next to the folder of the playing file (which must be named like that too)
function PL.is_season(name)
    local l = name:lower()
    return (l:match("season%s*%d") or l:match("^s%d%d?$") or l:match("^s%d%d?[%s%._%-]")
        or l:match("part%s*%d") or l:match("cour%s*%d") or l:match("series%s*%d") or l:match("^%d+$")) ~= nil
end

-- list of { name, dir, files } in natural order, plus the playing folder's name; nil if no seasons
function PL.seasons(dir)
    if not dir then return nil end
    local parent, me = utils.split_path((dir:gsub("[/\\]+$", "")))
    if not me or me == "" or not PL.is_season(me) then return nil end
    local subs = utils.readdir(parent, "dirs") or {}
    table.sort(subs, function(a, b) return natkey(a) < natkey(b) end)
    local out = {}
    for _, d in ipairs(subs) do
        if PL.is_season(d) then
            local full = utils.join_path(parent, d)
            local files = {}
            for _, f in ipairs(utils.readdir(full, "files") or {}) do
                local ext = f:match("%.([^.]+)$")
                if ext and VIDEO_EXT[ext:lower()] then files[#files + 1] = f end
            end
            if #files > 0 then
                table.sort(files, function(a, b) return natkey(a) < natkey(b) end)
                out[#out + 1] = { name = d, dir = full, files = files }
            end
        end
    end
    if #out < 2 then return nil end
    return out, me
end

-- first file of the next season (delta 1) or last file of the previous one (delta -1)
function PL.adjacent(dir, delta)
    local seasons, me = PL.seasons(dir)
    if not seasons then return nil end
    for i, sz in ipairs(seasons) do
        if sz.name:lower() == me:lower() then
            local o = seasons[i + delta]
            if not o then return nil end
            local f = (delta > 0) and o.files[1] or o.files[#o.files]
            return utils.join_path(o.dir, f), o.name, f
        end
    end
    return nil
end

local function step_episode(delta)
    local count = mp.get_property_number("playlist-count") or 1
    if count > 1 then
        mp.commandv(delta > 0 and "playlist-next" or "playlist-prev", "weak")
        return
    end
    local dir, file, list = scan_dir()
    if not list then toast("No folder to browse"); return end
    for i, f in ipairs(list) do
        if f == file then
            local n = list[i + delta]
            local adj, sname = nil, nil
            if not n then adj, sname = PL.adjacent(dir, delta) end
            if n then
                mp.commandv("loadfile", utils.join_path(dir, n), "replace")
            elseif adj then
                toast(sname, 1.6)                                  -- into the next / previous season
                mp.commandv("loadfile", adj, "replace")
            else
                toast(delta > 0 and "Last episode" or "First episode")
            end
            return
        end
    end
end

------------------------------------------------------------------
-- Up next, continue watching, subtitle style
------------------------------------------------------------------
local function next_episode()
    if st.next_ep_ready then return st.next_ep end
    st.next_ep_ready = true
    st.next_ep = nil
    local count = mp.get_property_number("playlist-count") or 1
    local ppos = mp.get_property_number("playlist-pos") or 0
    if count > 1 and ppos + 1 < count then
        local fn = mp.get_property("playlist/" .. (ppos + 1) .. "/filename")
        if fn then
            local _, name = utils.split_path(fn)
            st.next_ep = { playlist = true, name = ((name or fn):gsub("%.[^.]+$", "")) }
        end
        return st.next_ep
    end
    local dir, file, list = scan_dir()
    if list then
        for i, f in ipairs(list) do
            if f == file and list[i + 1] then
                st.next_ep = { path = utils.join_path(dir, list[i + 1]), name = (list[i + 1]:gsub("%.[^.]+$", "")) }
            elseif f == file and i == #list then                      -- last one: first of the next season
                local adj, sname, af = PL.adjacent(dir, 1)
                if adj then st.next_ep = { path = adj, name = sname .. "  -  " .. (af:gsub("%.[^.]+$", "")) } end
            end
        end
    end
    return st.next_ep
end

local function upnext_fire()
    local n = st.next_ep
    if not n or st.up_fired then return end
    if st.sleep and st.sleep.mode == "eof" then return end
    st.up_fired = true
    if n.playlist then
        mp.commandv("playlist-next", "force")
    else
        mp.commandv("loadfile", n.path, "replace")
    end
end

local function abs_path(p)
    if not p or p:find("^%a[%w+.-]*://") then return nil end
    if not (p:match("^%a:[/\\]") or p:match("^[/\\]")) then
        p = utils.join_path(mp.get_property("working-directory") or "", p)
    end
    return p
end

local function record_progress()
    local c = st.cur_file
    if not c or not c.path or not c.dur or c.dur < 60 or not c.pos then return end
    local key = (c.path:lower():gsub("/", "\\"))
    for i = #st.recent, 1, -1 do
        if type(st.recent[i]) ~= "table" or ((st.recent[i].path or ""):lower():gsub("/", "\\")) == key then
            table.remove(st.recent, i)
        end
    end
    table.insert(st.recent, 1, { path = c.path, title = c.title or "?", pos = math.floor(c.pos),
                                 dur = math.floor(c.dur), done = (c.dur - c.pos) < 45 })
    while #st.recent > 20 do table.remove(st.recent) end
    st.seen[key] = { p = math.floor(c.pos), d = math.floor(c.dur),
                     done = (c.dur - c.pos) < 45, t = os.time() }
    do                                                          -- keep at most 1500 files
        local n, ks = 0, {}
        for k, v in pairs(st.seen) do n = n + 1; ks[#ks + 1] = { k = k, t = (type(v) == "table" and v.t) or 0 } end
        if n > 1500 then
            table.sort(ks, function(a, b) return a.t < b.t end)
            for i = 1, n - 1400 do st.seen[ks[i].k] = nil end
        end
    end
    save_state()
end

local function progress_tick()
    if not st.cur_file then return end
    local pos = mp.get_property_number("time-pos")
    local dur = mp.get_property_number("duration")
    if pos then st.cur_file.pos = pos end
    if dur then st.cur_file.dur = dur end
    st.prog_n = st.prog_n + 1
    if st.prog_n % 20 == 0 and not mp.get_property_bool("pause") then record_progress() end
end

local SUB_COLORS  = { White = "#FFFFFF", Yellow = "#FFE066", Gray = "#C8C8C8" }
local SUB_OUTLINE = { Thin = 1.5, Normal = 3, Thick = 4.5 }
local ED = {
    SCALE  = { min = 0.3,  max = 3,       step = 0.05, dec = 2, maxdigits = 3 },
    SUBPOS = { min = 0,    max = 150,     step = 1,    dec = 0, maxdigits = 3 },
    PIC    = { min = -100, max = 100,     step = 1,    dec = 0, maxdigits = 3 },
    DELAY  = { min = -60,  max = 60,      step = 0.1,  dec = 1, maxdigits = 4 },
    VOL    = { min = 0,    max = VOL_MAX, step = 1,    dec = 0, maxdigits = 3 },
}

local function set_first(names, val)
    for _, n in ipairs(names) do
        if mp.set_property_native(n, val) then return true end
    end
    return false
end

local function apply_subs_style()
    local s = st.subs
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

local function apply_subs()
    mp.set_property_number("sub-scale", tonumber(st.subs.scale) or 1)
    mp.set_property_number("sub-pos", tonumber(st.subs.pos) or 100)
    apply_subs_style()
end

local function capture_subs()
    st.subs.scale = math.floor((mp.get_property_number("sub-scale") or 1) * 100 + 0.5) / 100
    st.subs.pos = math.floor((mp.get_property_number("sub-pos") or 100) + 0.5)
    save_state()
end

------------------------------------------------------------------
-- Open dialog, sleep timer, bookmarks, quality, interface, window
------------------------------------------------------------------
local function open_file_dialog()
    local ps = [[Add-Type -AssemblyName System.Windows.Forms; [Console]::OutputEncoding = [Text.Encoding]::UTF8; $f = New-Object System.Windows.Forms.Form; $f.TopMost = $true; $f.StartPosition = 'Manual'; $f.Location = New-Object System.Drawing.Point(-32000,-32000); $f.ShowInTaskbar = $false; $d = New-Object System.Windows.Forms.OpenFileDialog; $d.Title = 'Open video'; $d.Filter = 'Videos|*.mkv;*.mp4;*.avi;*.webm;*.mov;*.m4v;*.ts;*.m2ts;*.wmv;*.flv;*.mpg;*.mpeg|All files|*.*'; if ($d.ShowDialog($f) -eq 'OK') { Write-Output $d.FileName }; $f.Dispose()]]
    mp.command_native_async({ name = "subprocess", args = { "powershell", "-NoProfile", "-STA", "-Command", ps },
                              capture_stdout = true, playback_only = false },
        function(ok, res)
            if ok and type(res) == "table" and res.stdout then
                local f = res.stdout:gsub("[\r\n]+$", "")
                if f ~= "" then mp.commandv("loadfile", f, "replace") end
            end
        end)
end

local function sleep_now()
    st.sleep = nil
    mp.set_property_bool("pause", true)
    toast("Sleep timer: paused", 3)
    mp.add_timeout(0.6, function() mp.set_property_bool("window-minimized", true) end)
end

local function set_sleep(mins)
    if mins == nil then
        st.sleep = nil
        toast("Sleep timer off", 1.4)
    elseif mins == "eof" then
        st.sleep = { mode = "eof" }
        toast("Sleep after this episode", 1.6)
    else
        st.sleep = { mode = "time", at = mp.get_time() + mins * 60 }
        toast("Sleep in " .. mins .. " min", 1.6)
    end
end

local function sleep_status()
    if not st.sleep then return "OFF" end
    if st.sleep.mode == "eof" then return "Episode" end
    return math.max(0, math.ceil((st.sleep.at - mp.get_time()) / 60)) .. " min"
end

local function sleep_tick()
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

local function bm_key()
    return st.cur_file and st.cur_file.path and (st.cur_file.path:lower():gsub("/", "\\")) or nil
end

local function add_bookmark()
    local k = bm_key()
    local pos = mp.get_property_number("time-pos")
    if not k or not pos then return end
    local list = st.bm[k] or {}
    for _, t in ipairs(list) do
        if math.abs(t - pos) < 2 then toast("Bookmark already here", 1.2) return end
    end
    list[#list + 1] = math.floor(pos)
    table.sort(list)
    while #list > 50 do table.remove(list, 1) end
    st.bm[k] = list
    save_state()
    toast("Bookmark at " .. fmt_time(pos), 1.5)
end

local PERF_MAP = {
    { "FSRCNNX_x2_16-0-4-1.glsl", "FSRCNNX_x2_8-0-4-1.glsl" },
    { "ArtCNN_C4F32_DS.glsl", "ArtCNN_C4F16_DS.glsl" },
}

local function remap_shaders()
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

local function toggle_perf()
    st.perf = (st.perf == "balanced") and "max" or "balanced"
    save_state()
    remap_shaders()
    toast("Quality: " .. ((st.perf == "balanced") and "Balanced (lighter)" or "Max"), 1.6)
end

local function apply_ui()
    HIDE_AFTER = clamp(tonumber(st.ui.hide) or 3, 1, 10)
    BG_ALPHA = math.floor(clamp(tonumber(st.ui.trans) or 23, 0, 90) / 100 * 255 + 0.5)
    WIDTH_FRAC = clamp(tonumber(st.ui.width) or 55, 55, 90) / 100
end

local function save_window()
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
    save_state()
end

------------------------------------------------------------------
-- Shortcuts: player actions and their keys
------------------------------------------------------------------
local SHORTCUTS = {
    { group = "Playback" },
    { id = "play",     label = "Play / pause",        key = "SPACE" },
    { id = "next",     label = "Next episode",        key = ">" },
    { id = "prev",     label = "Previous episode",    key = "<" },
    { id = "fwd5",     label = "Forward 5 s",         key = "RIGHT" },
    { id = "back5",    label = "Back 5 s",            key = "LEFT" },
    { id = "fwd60",    label = "Forward 1 min",       key = "UP" },
    { id = "back60",   label = "Back 1 min",          key = "DOWN" },
    { id = "faster",   label = "Speed up",            key = "]" },
    { id = "slower",   label = "Slow down",           key = "[" },
    { group = "Sound and subtitles" },
    { id = "volup",    label = "Volume up",           key = "0" },
    { id = "voldown",  label = "Volume down",         key = "9" },
    { id = "mute",     label = "Mute",                key = "m" },
    { id = "subnext",  label = "Next subtitle",       key = "j" },
    { id = "audnext",  label = "Next audio track",    key = "#" },
    { id = "night",    label = "Night mode",          key = "F11" },
    { group = "Window and tools" },
    { id = "fs",       label = "Fullscreen",          key = "f" },
    { id = "shot",     label = "Screenshot",          key = "s" },
    { id = "bookmark", label = "Add bookmark",        key = "b" },
    { id = "ab",       label = "A-B loop",            key = "F9" },
    { id = "stats",    label = "Stats",               key = "F10" },
    { id = "theme",    label = "Theme",               key = "F7" },
    { id = "minibar",  label = "Mini bar",            key = "F8" },
    { id = "playlist", label = "Playlist",            key = "l" },
    { id = "help",     label = "Shortcut help",       key = "?" },
    { group = "Picture" },
    { id = "neural",   label = "Neural upscale",      key = "F1" },
    { id = "deband",   label = "Deband",              key = "F2" },
    { id = "denoise",  label = "Denoise",             key = "F3" },
    { id = "status",   label = "Picture status",      key = "F4" },
    { id = "anime",    label = "Anime mode",          key = "F5" },
    { id = "live",     label = "Live-action mode",    key = "F6" },
}

local function key_of(a)
    local k = st.keys[a.id]
    if k == nil then return a.key end
    if k == "" then return nil end
    return k
end

local function key_label(k)
    if not k or k == "" then return "none" end
    local names = { SPACE = "Space", RIGHT = "Right", LEFT = "Left", UP = "Up", DOWN = "Down",
                    ENTER = "Enter", ESC = "Esc", BS = "Backspace", TAB = "Tab",
                    MBTN_MID = "Middle click", MBTN_BACK = "Mouse back", MBTN_FORWARD = "Mouse forward" }
    local mod, base = k:match("^(.*%+)(.+)$")
    if not base then mod, base = "", k end
    local nb = names[base] or (base:match("^MBTN(%d+)$") and ("Mouse " .. base:sub(5))) or base
    return mod .. nb
end

------------------------------------------------------------------
-- Layers (popup lists and panels)
------------------------------------------------------------------
local KB = {}              -- shortcut bindings & key capture (table keeps top-level locals well under 200)
function KB.action_label(id)
    for _, a in ipairs(SHORTCUTS) do if a.id == id then return a.label end end
    return id
end

local esc_layer = nil      -- Esc: back one panel, or close at the top

-- Esc stays bound while a panel or the playlist drawer is open
function PL.sync_esc()
    if st.layer or (st.pl and not st.pl.closing) then
        mp.add_forced_key_binding("ESC", "pill-esc", esc_layer)
    else
        mp.remove_key_binding("pill-esc")
    end
end

local function close_layer()
    st.conflict = nil
    if st.capture and KB.stop_capture then KB.stop_capture(false) end
    if st.layer and st.layer.kind == "subs" then capture_subs() end
    if st.edit and ED.finish then ED.finish(false) end
    if st.layer then
        st.layer = nil
        PL.sync_esc()
    end
end

local function set_layer(L)
    if st.layer and st.layer.kind == "subs" and L.kind ~= "subs" then capture_subs() end
    if st.edit and ED.finish then ED.finish(false) end
    if st.capture and KB.stop_capture then KB.stop_capture(false) end
    st.conflict = nil
    st.layer_dir = 0                                           -- 0 open, 1 deeper, -1 back
    if st.layer and st.layer ~= L then
        L.prev = st.layer                                      -- remember where we came from
        st.layer_dir = 1
    end
    st.layer_t0 = mp.get_time()
    mp.add_forced_key_binding("ESC", "pill-esc", esc_layer)
    L.hits = {}
    st.layer = L
end

local function go_back()
    local L = st.layer
    if not L or not L.prev then close_layer() return end
    local p = L.prev
    close_layer()
    set_layer(p)          -- st.layer is empty now, so p keeps its own parent
    st.layer_dir = -1
end

esc_layer = function()
    if st.layer then
        if st.layer.prev then go_back() else close_layer() end
    elseif st.pl and not st.pl.closing then
        if st.fade > 0.5 then
            PL.toggle()
        else                                        -- drawer hidden with the pill: Esc acts as usual
            mp.set_property_bool("fullscreen", false)
        end
    end
end

------------------------------------------------------------------
-- Playlist drawer: videos in the current folder, on the left side
------------------------------------------------------------------
function PL.refresh(keep)                        -- keep: leave the scroll where it is
    local P = st.pl
    if not P then return end
    P.items, P.cur, P.dir, P.seasons = {}, nil, nil, nil
    if (mp.get_property_number("playlist-count") or 0) > 1 then
        -- several files were opened together: show mpv's own queue
        P.mode = "queue"
        for i, e in ipairs(mp.get_property_native("playlist") or {}) do
            local fn = e.filename or ""
            local name = e.title
            if not name or name == "" then
                name = (fn:match("([^/\\]+)$") or fn):gsub("%.[^.]+$", "")
            end
            local ap = abs_path(fn)
            P.items[i] = { name = name, index = i - 1, file = ap, key = ap and (ap:lower():gsub("/", "\\")) }
            if e.current or e.playing then P.cur = i end
        end
    else
        -- a single file: show the other videos in its folder
        P.mode = "folder"
        local dir, file, list = scan_dir()
        P.dir = dir
        local seasons, me = PL.seasons(dir)
        P.seasons = nil
        if seasons then                                         -- every season folder, grouped
            P.seasons, P.open = {}, P.open or {}
            for si, sz in ipairs(seasons) do
                local mine = sz.name:lower() == me:lower()
                P.seasons[si] = { name = sz.name, count = #sz.files, mine = mine }
                for k, f in ipairs(sz.files) do
                    local fp = utils.join_path(sz.dir, f)
                    P.items[#P.items + 1] = { name = (f:gsub("%.[^.]+$", "")), path = fp, file = fp, season = si,
                                              num = k, key = (fp:lower():gsub("/", "\\")) }
                    if mine and f == file then P.cur = #P.items end
                end
                if P.open[sz.name] == nil then P.open[sz.name] = mine end   -- playing season starts open
            end
        else
            for i, f in ipairs(list or {}) do
                local fp = utils.join_path(dir, f)
                P.items[i] = { name = (f:gsub("%.[^.]+$", "")), path = fp, file = fp, key = (fp:lower():gsub("/", "\\")) }
                if f == file then P.cur = i end
            end
        end
    end
    if not keep then P.want_center = true end     -- scroll the playing file into view
    PL.probe_next()
end

-- Resolve the running mpv executable so subprocesses work even when mpv is not on PATH
function PL.mpv_exe()
    if PL._mpv == nil then
        local p = mp.get_property("process-path")
        PL._mpv = (type(p) == "string" and p ~= "") and p or "mpv"
    end
    return PL._mpv
end

-- Durations of files not played yet: a hidden mpv opens each one (one at a time,
-- no window, no config) and prints its length; results are saved in st.seen.
PL.failed = {}
function PL.probe_next()
    local P = st.pl
    if not P or P.closing or PL.busy then return end
    if st.fade < 0.1 then PL.paused_probe = true; return end
    PL.paused_probe = false
    for _, it in ipairs(P.items) do
        local sn = it.key and st.seen[it.key]
        if it.file and not PL.failed[it.key] and not (type(sn) == "table" and (sn.d or 0) > 0) then
            PL.busy = true
            mp.command_native_async({
                name = "subprocess", playback_only = false, capture_stdout = true, capture_stderr = true,
                args = { PL.mpv_exe(), "--no-config", "--load-scripts=no", "--vo=null", "--ao=null", "--aid=no",
                         "--sid=no", "--hwdec=no", "--frames=1", "--term-playing-msg=SATORIDUR=${=duration}",
                         "--", it.file },
            }, function(ok, res)
                PL.busy = false
                local out = (ok and type(res) == "table") and ((res.stdout or "") .. (res.stderr or "")) or ""
                local d = tonumber(out:match("SATORIDUR=([%d%.]+)"))
                if d and d > 0 then
                    local e = st.seen[it.key]
                    if type(e) ~= "table" then e = { t = 0 }; st.seen[it.key] = e end
                    e.d = math.floor(d)
                    PL.dirty = true
                else
                    PL.failed[it.key] = true
                end
                PL.probe_next()
            end)
            return
        end
    end
    if PL.dirty then PL.dirty = false; save_state() end
end

-- "2h 14m" / "35m"
function PL.hm(t)
    local m = math.floor((t or 0) / 60 + 0.5)
    if m < 1 then return "<1m" end
    if m < 60 then return m .. "m" end
    return math.floor(m / 60) .. "h " .. (m % 60) .. "m"
end

PL.ICONS = {   -- Material Icons outlines (Apache-2.0, Google), 24-unit grid
    shuffle = { {10.59,9.17, 5.41,4, 4,5.41, 9.17,10.58, 10.59,9.17}, {14.5,4, 16.54,6.04, 4,18.59, 5.41,20, 17.96,7.46, 20,9.5, 20,4, 14.5,4}, {14.83,13.41, 13.42,14.82, 16.55,17.95, 14.5,20, 20,20, 20,14.5, 17.96,16.54, 14.83,13.41} },
    loop_all = { {7,7, 17,7, 17,10, 21,6, 17,2, 17,5, 5,5, 5,11, 7,11, 7,7}, {17,17, 7,17, 7,14, 3,18, 7,22, 7,19, 19,19, 19,13, 17,13, 17,17} },
    loop_one = { {7,7, 17,7, 17,10, 21,6, 17,2, 17,5, 5,5, 5,11, 7,11, 7,7}, {17,17, 7,17, 7,14, 3,18, 7,22, 7,19, 19,19, 19,13, 17,13, 17,17}, {13,15, 13,9, 12,9, 10,10, 10,11, 11.5,11, 11.5,15, 13,15} },
    close = { {19,6.41, 17.59,5, 12,10.59, 6.41,5, 5,6.41, 10.59,12, 5,17.59, 6.41,19, 12,13.41, 17.59,19, 19,17.59, 13.41,12} },
}


-- draw one of PL.ICONS centred at cx, cy, size px tall (drawn with shape(), defined further down)
function PL.icon(shape_fn, name, cx, cy, size, color, alpha)
    local k = size / 24
    local parts = {}
    for _, sub in ipairs(PL.ICONS[name]) do
        for i = 1, #sub, 2 do
            parts[#parts + 1] = string.format("%s %.1f %.1f", (i == 1) and "m" or "l",
                cx + (sub[i] - 12) * k, cy + (sub[i + 1] - 12) * k)
        end
    end
    shape_fn(table.concat(parts, " "), color, alpha or 0)
end

-- Hover thumbnails: a hidden mpv grabs one frame (20% in) of the hovered file into a
-- raw BGRA file in a bounded cache folder; it is shown with overlay-add beside the drawer.
PL.TH_ID = 50                                   -- thumbfast uses 42
PL.th_ok, PL.th_fail, PL.th_made = {}, {}, 0

function PL.th_prune()
    if not PL.th_dir then return end
    local files = utils.readdir(PL.th_dir, "files")
    if not files or #files <= 120 then return end
    local list = {}
    for _, f in ipairs(files) do
        if f:match("^satori%-thumb%-.+%.bgra$") then
            local p = utils.join_path(PL.th_dir, f)
            local info = utils.file_info(p)
            list[#list + 1] = { p = p, t = (info and info.mtime) or 0 }
        end
    end
    if #list <= 120 then return end
    table.sort(list, function(a, b) return a.t < b.t end)
    for i = 1, #list - 80 do
        os.remove(list[i].p)
        PL.th_ok[list[i].p] = nil
    end
end

function PL.th_path(key, w, h)
    local hsh = 5381
    local str = key .. "|" .. w .. "x" .. h
    for i = 1, #str do hsh = (hsh * 33 + str:byte(i)) % 4294967296 end
    if not PL.th_dir then
        local base = mp.command_native({ "expand-path", "~~cache/" })
        if type(base) ~= "string" or base == "" or base:find("~~", 1, true) then
            base = os.getenv("TEMP") or os.getenv("TMP") or mp.command_native({ "expand-path", "~~/" })
        end
        local sub = utils.join_path(base, "satori-thumbs")
        if not utils.file_info(sub) then
            local is_win = package.config:sub(1, 1) == "\\"
            mp.command_native({ name = "subprocess", playback_only = false,
                args = is_win and { "cmd", "/c", "mkdir", sub } or { "mkdir", "-p", sub } })
        end
        PL.th_dir = utils.file_info(sub) and sub or base
        PL.th_prune()
    end
    return utils.join_path(PL.th_dir, string.format("satori-thumb-%08x.bgra", hsh))
end

-- called every frame after PL.draw; PL.want = { it, r (row rect), edge (drawer right), g } or nil
function PL.thumb_sync()
    local want = PL.want
    if not want then
        if PL.th_shown then mp.commandv("overlay-remove", tostring(PL.TH_ID)); PL.th_shown = nil end
        PL.th_rect = nil
        return
    end
    local g, sc = want.g, want.g.sc
    local W = math.floor(240 * sc / 2) * 2
    local H = math.floor(W * 9 / 16 / 2) * 2
    local path = PL.th_path(want.it.key, W, H)
    if not PL.th_ok[path] then
        local f = io.open(path, "rb")
        if f then f:close(); PL.th_ok[path] = true end
    end
    if PL.th_ok[path] then
        local x = math.floor(want.edge + 12 * sc)
        local y = math.floor(clamp(want.r.y + want.r.h / 2 - H / 2, (TOPBAR_H + 14) * sc, g.h - H - 20 * sc))
        local sig = path .. x .. "," .. y
        if PL.th_shown ~= sig then
            mp.commandv("overlay-add", tostring(PL.TH_ID), tostring(x), tostring(y), path, "0", "bgra",
                        tostring(W), tostring(H), tostring(4 * W))
            PL.th_shown = sig
        end
        PL.th_rect = { x = x, y = y, w = W, h = H }
        return
    end
    -- not made yet: hide the old one and make this one (one at a time)
    if PL.th_shown then mp.commandv("overlay-remove", tostring(PL.TH_ID)); PL.th_shown = nil end
    PL.th_rect = nil
    if PL.th_busy or PL.th_fail[path] or not want.it.file then return end
    local e = st.seen[want.it.key]
    local at = (type(e) == "table" and (e.d or 0) > 0) and math.floor(e.d * 0.2) or 60
    PL.th_busy = true
    mp.command_native_async({
        name = "subprocess", playback_only = false, capture_stdout = true, capture_stderr = true,
        args = { PL.mpv_exe(), "--no-config", "--msg-level=all=no", "--really-quiet", "--no-terminal",
                 "--load-scripts=no", "--osc=no", "--ytdl=no", "--load-auto-profiles=no",
                 "--no-sub", "--no-audio", "--start=" .. at, "--hr-seek=no", "--frames=1", "--hwdec=no",
                 "--vd-lavc-fast", "--vd-lavc-skiploopfilter=all", "--sws-scaler=fast-bilinear",
                 string.format("--vf=scale=w=%d:h=%d:force_original_aspect_ratio=decrease,pad=w=%d:h=%d:x=-1:y=-1,format=bgra", W, H, W, H),
                 "--ovc=rawvideo", "--of=image2", "--ofopts=update=1", "--o=" .. path,
                 "--", want.it.file },
    }, function()
        PL.th_busy = false
        local f = io.open(path, "rb")
        local size = f and f:seek("end") or 0
        if f then f:close() end
        if size >= W * H * 4 then
            PL.th_ok[path] = true
            PL.th_made = PL.th_made + 1
            if PL.th_made % 20 == 0 then PL.th_prune() end
        else
            os.remove(path)
            PL.th_fail[path] = true
        end
    end)
end

-- Queue actions. In folder mode the folder first becomes mpv's queue (same order,
-- the playing file stays where it is), so moves and removals have something to act on.
function PL.to_queue()
    local P = st.pl
    if not P then return false end
    if P.mode == "queue" then return true end
    if not P.cur or #P.items < 2 then return false end
    for i, it in ipairs(P.items) do
        if i ~= P.cur then mp.commandv("loadfile", it.path, "append") end
    end
    if P.cur > 1 then mp.commandv("playlist-move", "0", tostring(P.cur)) end
    PL.refresh(true)
    return true
end

function PL.play(idx)
    local P = st.pl
    local it = P and P.items[idx]
    if not it or idx == P.cur then return end
    if it.path and P.mode == "folder" then mp.commandv("loadfile", it.path, "replace")
    else mp.commandv("playlist-play-index", tostring(it.index or (idx - 1))) end
end

function PL.act(kind, idx)
    if not PL.to_queue() then return end
    local P = st.pl
    local n, qi, cur = #P.items, idx - 1, (P.cur or 1) - 1
    if kind == "next" then
        if qi ~= cur and qi ~= cur + 1 then mp.commandv("playlist-move", tostring(qi), tostring(cur + 1)) end
        toast("Plays next", 1.2)
    elseif kind == "up" and qi > 0 then
        mp.commandv("playlist-move", tostring(qi), tostring(qi - 1))
    elseif kind == "down" and qi < n - 1 then
        mp.commandv("playlist-move", tostring(qi), tostring(qi + 2))
    elseif kind == "remove" and qi ~= cur then
        mp.commandv("playlist-remove", tostring(qi))
    end
    PL.refresh(true)
end

-- drag to reorder: PL.drag = { from = item index, slot = files above the drop point }
function PL.drop()
    local d, P = PL.drag, st.pl
    PL.drag = nil
    if not d or not P or not d.slot then return end
    local f, s2 = d.from, d.slot
    if s2 == f - 1 or s2 == f then return end              -- dropped where it was
    if not PL.to_queue() then return end
    mp.commandv("playlist-move", tostring(f - 1), tostring(s2))
    PL.refresh(true)
end

function PL.row_menu(idx)
    local P = st.pl
    local it = P and P.items[idx]
    if not it then return end
    local cur = (idx == P.cur)
    local items = {}
    local function add(label, run) items[#items + 1] = { label = label, run = run } end
    if not cur then
        add("Play now", function() PL.play(idx) end)
        add("Play next", function() PL.act("next", idx) end)
    end
    if idx > 1 then add("Move up", function() PL.act("up", idx) end) end
    if idx < #P.items then add("Move down", function() PL.act("down", idx) end) end
    if not cur then add("Remove from the list", function() PL.act("remove", idx) end) end
    if #items == 0 then return end
    set_layer({ kind = "list", sub = "plrow", items = items, title = trunc(it.name, 34), scroll = 0,
                max_vis = 8, at = { x = st.mouse_x + 6, y = st.mouse_y } })
end

function PL.loop_state()
    if mp.get_property("loop-file") ~= "no" then return "one" end
    if mp.get_property("loop-playlist") ~= "no" then return "all" end
    return "off"
end

function PL.cycle_loop()
    local s0 = PL.loop_state()
    if s0 == "off" then
        PL.to_queue()
        mp.set_property("loop-file", "no"); mp.set_property("loop-playlist", "inf")
        toast("Loop: whole list", 1.3)
    elseif s0 == "all" then
        mp.set_property("loop-playlist", "no"); mp.set_property("loop-file", "inf")
        toast("Loop: this file", 1.3)
    else
        mp.set_property("loop-file", "no"); mp.set_property("loop-playlist", "no")
        toast("Loop: off", 1.3)
    end
end

function PL.shuffle()
    if not PL.to_queue() then return end
    mp.commandv("playlist-shuffle")
    PL.refresh()
    toast("Shuffled", 1.2)
end

PL.toggle = function()
    local now = mp.get_time()
    if st.pl and not st.pl.closing then
        st.pl.closing, st.pl.t0 = true, now       -- slide out, then removed while drawing
    elseif mp.get_property_bool("idle-active") then
        toast("Open a video first", 1.4)
        return
    else
        st.pl = { t0 = now, scroll = 0 }
        PL.refresh()
    end
    PL.sync_esc()
end

local function open_list(kind, anchor)
    if st.layer and st.layer.kind == "list" and st.layer.sub == kind then
        close_layer()
        return
    end
    local items, title, scroll = {}, nil, 0
    local tracks = st.tracks or {}

    if kind == "sub" then
        title = "Subtitles"
        local any = false
        for _, t in ipairs(tracks) do
            if t.type == "sub" and t.selected then any = true end
        end
        items[#items + 1] = { label = "Subtitles off", active = not any,
            run = function() mp.commandv("set", "sid", "no") end }
        for _, t in ipairs(tracks) do
            if t.type == "sub" then
                items[#items + 1] = { label = track_label(t), active = t.selected and true or false,
                    run = function() mp.commandv("set", "sid", tostring(t.id)) end }
            end
        end
    elseif kind == "audio" then
        title = "Audio"
        for _, t in ipairs(tracks) do
            if t.type == "audio" then
                items[#items + 1] = { label = track_label(t), active = t.selected and true or false,
                    run = function() mp.commandv("set", "aid", tostring(t.id)) end }
            end
        end
        if #items == 0 then
            items[1] = { label = "No audio tracks", active = false, run = function() end }
        end
    elseif kind == "speed" then
        title = "Speed"
        local cur = mp.get_property_number("speed") or 1
        for _, v in ipairs({ 0.5, 0.75, 1.0, 1.25, 1.5, 2.0 }) do
            items[#items + 1] = { label = fmt_speed(v), active = math.abs(cur - v) < 0.001,
                run = function() mp.commandv("set", "speed", tostring(v)) end }
        end
    elseif kind == "menu" then
        local idle = mp.get_property_bool("idle-active")
        local function add(label, run, active) items[#items + 1] = { label = label, run = run, active = active } end
        if not idle then
            add(mp.get_property_bool("pause") and "Play" or "Pause", function() mp.commandv("cycle", "pause") end)
        end
        add("Open file...", open_file_dialog)
        if not idle then
            add("Audio track", function() open_list("audio", "audio") end)
            add("Subtitles", function() open_list("sub", "sub") end)
            add("Second subtitle", function() open_list("sub2", "sub") end)
            add("Speed", function() open_list("speed", "speed") end)
            add("Sleep timer  (" .. sleep_status() .. ")", function() open_list("sleep", "more") end)
            add("Add bookmark", add_bookmark)
            add("Bookmarks", function() open_list("bookmarks", "more") end)
            add("Playlist", function() PL.toggle() end, st.pl ~= nil and not st.pl.closing)
            add("Screenshot", function() mp.commandv("screenshot"); toast("Screenshot saved", 1.5) end)
            add("Tools", function() set_layer({ kind = "tools", anchor = "more" }) end)
        end
        add("Continue watching", function() open_list("recent", "more") end)
        add("Keyboard shortcuts", function() set_layer({ kind = "help" }) end)
        add("Always on top", function()
            local on = not mp.get_property_bool("ontop")
            mp.set_property_bool("ontop", on)
            toast(on and "Always on top" or "Normal window", 1.2)
        end, mp.get_property_bool("ontop"))
        add(mp.get_property_bool("fullscreen") and "Exit fullscreen" or "Fullscreen",
            function() mp.commandv("cycle", "fullscreen") end)
        add("Close", function() mp.commandv("quit") end)
        set_layer({ kind = "list", sub = kind, items = items, title = nil, scroll = 0, max_vis = 20,
                    at = st.menu_at })
        return
    elseif kind == "sub2" then
        title = "Second subtitle (top)"
        local cur = mp.get_property("secondary-sid") or "no"
        items[#items + 1] = { label = "Off", active = (cur == "no" or cur == "auto" or cur == ""),
            run = function() mp.set_property("secondary-sid", "no") end }
        for _, t in ipairs(tracks) do
            if t.type == "sub" then
                items[#items + 1] = { label = track_label(t), active = (cur == tostring(t.id)),
                    run = function() mp.set_property("secondary-sid", tostring(t.id)) end }
            end
        end
    elseif kind == "sleep" then
        title = "Sleep timer"
        local s = st.sleep
        items[#items + 1] = { label = "Off", active = s == nil, run = function() set_sleep(nil) end }
        items[#items + 1] = { label = "End of this episode", active = (s and s.mode == "eof") or false,
            run = function() set_sleep("eof") end }
        for _, m in ipairs({ 15, 30, 45, 60, 90 }) do
            items[#items + 1] = { label = m .. " minutes", active = false, run = function() set_sleep(m) end }
        end
    elseif kind == "bookmarks" then
        title = "Bookmarks"
        local k = bm_key()
        local list = (k and st.bm[k]) or {}
        for _, t in ipairs(list) do
            items[#items + 1] = { label = fmt_time(t), active = false, run = function()
                st.quiet_seek_until = mp.get_time() + 1.5
                mp.commandv("seek", tostring(t), "absolute+exact")
            end }
        end
        if #list == 0 then
            items[1] = { label = "No bookmarks yet (press B)", active = false, run = function() end }
        else
            items[#items + 1] = { label = "Clear all bookmarks", active = false, run = function()
                st.bm[k] = nil
                save_state()
                toast("Bookmarks cleared", 1.3)
            end }
        end
    elseif kind == "recent" then
        title = "Continue watching"
        local curk = st.cur_file and st.cur_file.path and st.cur_file.path:lower()
        for _, r in ipairs(st.recent or {}) do
            if type(r) == "table" and r.path then
                local lbl = trunc(r.title or "?", 34) .. "   "
                    .. (r.done and "watched" or (fmt_time(r.pos) .. " / " .. fmt_time(r.dur)))
                items[#items + 1] = {
                    label = lbl,
                    active = (curk ~= nil and r.path:lower() == curk),
                    run = function()
                        st.resume = { path = r.path, pos = r.done and 0 or r.pos }
                        mp.commandv("loadfile", r.path, "replace")
                    end,
                }
            end
        end
        if #items == 0 then
            items[1] = { label = "Nothing watched yet", active = false, run = function() end }
        end
    end

    set_layer({ kind = "list", sub = kind, anchor = anchor, items = items, title = title,
                scroll = scroll, max_vis = 12 })
end

local function toggle_tools()
    if st.layer and st.layer.kind == "tools" then
        close_layer()
    else
        set_layer({ kind = "tools", anchor = "more" })
    end
end

local function tools_tiles()
    local nk = neural_kind()
    local mode = current_mode()
    local function onoff(b) return b and "ON" or "OFF" end
    local sk = st.skip_secs
    local db, dn = deband_on(), denoise_on()
    local ab_a, ab_b = ab_state()
    return {
        { label = "Neural upscale", status = onoff(nk ~= nil), on = nk ~= nil,
          run = function() mp.commandv("script-message", "enhance-neural") end },
        { label = "Deband", status = onoff(db), on = db,
          run = function() mp.commandv("script-message", "enhance-deband") end },
        { label = "Denoise", status = onoff(dn), on = dn,
          run = function() mp.commandv("script-message", "enhance-denoise") end },
        { label = "Mode", status = (mode == "anime") and "ANIME" or "LIVE", on = true,
          run = function() mp.commandv("script-message", (mode == "anime") and "enhance-live" or "enhance-anime") end },
        { label = "Picture", status = "adjust",
          run = function() set_layer({ kind = "picture", anchor = "more" }) end },
        { label = "Sync delays", status = "adjust",
          run = function() set_layer({ kind = "delays", anchor = "more" }) end },
        { label = "Playlist", status = (st.pl and not st.pl.closing) and "OPEN" or "show",
          on = st.pl ~= nil and not st.pl.closing,
          run = function() close_layer(); PL.toggle() end },
        { label = "Continue", status = "recent", run = function() open_list("recent", "more") end },
        { label = "Subtitle style", status = "adjust",
          run = function() set_layer({ kind = "subs", anchor = "more" }) end },
        { label = "Auto-next", status = st.autonext and "ON" or "OFF", on = st.autonext,
          run = function()
              st.autonext = not st.autonext
              save_state()
              toast("Auto-next " .. (st.autonext and "on" or "off"), 1.3)
          end },
        { label = "Theme", status = T.name, run = cycle_theme },
        { label = "Skip Opening", status = (sk > 0) and "ON" or "OFF", on = sk > 0,
          run = function()
              st.skip_secs = (st.skip_secs > 0) and 0 or 85
              save_state()
              toast("Skip Opening button " .. ((st.skip_secs > 0) and "on" or "off"), 1.4)
          end },
        { label = "Mini bar", status = (st.mini_mode == "windowed") and "Window" or MINI_LABEL[st.mini_mode],
          on = st.mini_mode ~= "off", run = cycle_mini },
        { label = "Notifications", status = st.notify and "ON" or "OFF", on = st.notify,
          run = function()
              st.notify = not st.notify
              save_state()
              toast("Notifications " .. (st.notify and "on" or "off"), 1.4)
          end },
        { label = "A-B loop", status = (ab_a and ab_b) and "A-B" or (ab_a and "A set" or "OFF"), on = ab_a ~= nil,
          run = ab_cycle },
        { label = "Night mode", status = NIGHT_LABEL[st.night], on = st.night ~= "off", run = cycle_night },
        { label = "Stats", status = st.stats_on and "ON" or "OFF", on = st.stats_on, run = toggle_stats },
        { label = "Original", status = st.cmp_active and "ON" or "OFF", on = st.cmp_active, run = cmp_toggle_stay },
        { label = "Quality", status = (st.perf == "balanced") and "Balanced" or "Max",
          on = st.perf ~= "balanced", run = toggle_perf },
        { label = "Light scrub", status = st.lightscrub and "ON" or "OFF", on = st.lightscrub,
          run = function()
              st.lightscrub = not st.lightscrub
              save_state()
              toast("Light scrubbing " .. (st.lightscrub and "on" or "off"), 1.3)
          end },
        { label = "Sleep timer", status = sleep_status(), on = st.sleep ~= nil,
          run = function() open_list("sleep", "more") end },
        { label = "Shortcuts", status = "keys",
          run = function() set_layer({ kind = "keys", anchor = "more", scroll = 0 }) end },
        { label = "Interface", status = "adjust",
          run = function() set_layer({ kind = "ui", anchor = "more" }) end },
        { label = "Screenshot", status = "save",
          run = function() mp.commandv("screenshot"); toast("Screenshot saved", 1.5) end },
    }
end

local PIC = {
    { "brightness", "Brightness" },
    { "contrast",   "Contrast" },
    { "saturation", "Saturation" },
    { "gamma",      "Gamma" },
}

local function nudge(prop, d)
    local v = mp.get_property_number(prop) or 0
    v = math.floor((v + d) * 10 + 0.5) / 10
    mp.set_property_number(prop, v)
end

-- ----- typing an exact number into a Picture / Sync value -----
function ED.round_to(v, dec)
    local m = 10 ^ dec
    return math.floor(v * m + 0.5) / m
end

function ED.fmt(v, dec)
    if dec > 0 then return string.format("%." .. dec .. "f", v) end
    return string.format("%d", v)
end

function ED.apply(v)
    local e = st.edit
    if not e then return end
    local val = ED.round_to(clamp(v, e.o.min, e.o.max), e.o.dec)
    if e.o.set then e.o.set(val) else mp.set_property_number(e.prop, val) end
end

function ED.finish(rebind_esc)
    if not st.edit then return end
    st.edit = nil
    for _, name in ipairs(st.edit_keys or {}) do mp.remove_key_binding(name) end
    st.edit_keys = nil
    if rebind_esc and st.layer then
        mp.add_forced_key_binding("ESC", "pill-esc", esc_layer)
    end
end

function ED.commit()
    local e = st.edit
    if not e then return end
    local v = tonumber(e.buf)
    if v then ED.apply(v) else ED.apply(e.orig) end
    ED.finish(true)
end

function ED.cancel()
    local e = st.edit
    if not e then return end
    ED.apply(e.orig)
    ED.finish(true)
end

function ED.digit(d)
    local e = st.edit
    if not e then return end
    if e.fresh then
        e.buf, e.fresh = d, false
        return
    end
    local frac = e.buf:match("%.(%d*)$")
    if frac and #frac >= e.o.dec then return end
    local digits = e.buf:gsub("[-.]", "")
    if #digits < e.o.maxdigits then e.buf = e.buf .. d end
end

function ED.dot()
    local e = st.edit
    if not e or e.o.dec == 0 then return end
    if e.fresh or e.buf == "" then
        e.buf = "0."
    elseif e.buf == "-" then
        e.buf = "-0."
    elseif not e.buf:find(".", 1, true) then
        e.buf = e.buf .. "."
    end
    e.fresh = false
end

function ED.minus()
    local e = st.edit
    if not e then return end
    if e.fresh then
        e.buf, e.fresh = "-", false
    elseif e.buf:sub(1, 1) == "-" then
        e.buf = e.buf:sub(2)
    else
        e.buf = "-" .. e.buf
    end
end

function ED.bs()
    local e = st.edit
    if not e then return end
    if e.fresh then e.buf, e.fresh = "", false else e.buf = e.buf:sub(1, -2) end
end

function ED.step(d)
    local e = st.edit
    if not e then return end
    local v = ED.round_to(clamp((tonumber(e.buf) or 0) + d * e.o.step, e.o.min, e.o.max), e.o.dec)
    e.buf, e.fresh = ED.fmt(v, e.o.dec), false
    ED.apply(v)
end

function ED.begin(prop, opts)
    if st.edit then ED.finish(true) end
    local o = opts or ED.PIC
    local cur = ED.round_to((o.get and o.get()) or mp.get_property_number(prop) or 0, o.dec)
    st.edit = { prop = prop, o = o, buf = ED.fmt(cur, o.dec), fresh = true, orig = cur }
    st.edit_keys = {}
    mp.remove_key_binding("pill-esc")      -- Esc now cancels the edit instead of closing the panel
    local function bind(key, name, fn)
        mp.add_forced_key_binding(key, name, fn, { repeatable = true })
        st.edit_keys[#st.edit_keys + 1] = name
    end
    for d = 0, 9 do
        local ds = tostring(d)
        bind(ds, "pe-d" .. ds, function() ED.digit(ds) end)
        bind("KP" .. ds, "pe-kp" .. ds, function() ED.digit(ds) end)
    end
    if o.dec > 0 then
        bind(".", "pe-dot", ED.dot)
        bind("KP_DEC", "pe-kpdot", ED.dot)
    end
    bind("-", "pe-minus", ED.minus)
    bind("BS", "pe-bs", ED.bs)
    bind("UP", "pe-up", function() ED.step(1) end)
    bind("DOWN", "pe-down", function() ED.step(-1) end)
    bind("ENTER", "pe-enter", ED.commit)
    bind("KP_ENTER", "pe-kpenter", ED.commit)
    bind("ESC", "pe-esc", ED.cancel)
end

------------------------------------------------------------------
-- ASS drawing primitives
------------------------------------------------------------------
local KAPPA = 0.5523

local function path_rect(x, y, w, h)
    return string.format("m %.1f %.1f l %.1f %.1f %.1f %.1f %.1f %.1f",
        x, y, x + w, y, x + w, y + h, x, y + h)
end

local function path_rrect(x, y, w, h, r)
    r = math.min(r, w / 2, h / 2)
    local k = r * (1 - KAPPA)
    local x2, y2 = x + w, y + h
    return string.format(
        "m %.1f %.1f l %.1f %.1f b %.1f %.1f %.1f %.1f %.1f %.1f " ..
        "l %.1f %.1f b %.1f %.1f %.1f %.1f %.1f %.1f " ..
        "l %.1f %.1f b %.1f %.1f %.1f %.1f %.1f %.1f " ..
        "l %.1f %.1f b %.1f %.1f %.1f %.1f %.1f %.1f",
        x + r, y,
        x2 - r, y,
        x2 - k, y, x2, y + k, x2, y + r,
        x2, y2 - r,
        x2, y2 - k, x2 - k, y2, x2 - r, y2,
        x + r, y2,
        x + k, y2, x, y2 - k, x, y2 - r,
        x, y + r,
        x, y + k, x + k, y, x + r, y)
end

local function path_circle(cx, cy, r)
    return path_rrect(cx - r, cy - r, 2 * r, 2 * r, r)
end

local function path_poly(pts)
    local parts = { string.format("m %.1f %.1f", pts[1][1], pts[1][2]) }
    for i = 2, #pts do
        parts[#parts + 1] = string.format("l %.1f %.1f", pts[i][1], pts[i][2])
    end
    return table.concat(parts, " ")
end

-- filled shape; outline = {w=, color=, alpha=} optional
local function shape(path, color, base_alpha, outline)
    local b = "\\bord0"
    if outline then
        b = string.format("\\bord%.1f\\3c&H%s&\\3a&H%s&", outline.w, outline.color, al(outline.alpha))
    end
    ev[#ev + 1] = string.format("{\\an7\\pos(0,0)%s\\shad0\\1c&H%s&\\1a&H%s&\\p1}%s{\\p0}",
        b, color, al(base_alpha), path)
end

local function text(x, y, str, size, color, an, base_alpha, bold, shadow)
    local sh = "\\shad0"
    if shadow then
        sh = string.format("\\shad1.5\\4c&H000000&\\4a&H%s&", al(110))
    end
    ev[#ev + 1] = string.format("{\\an%d\\pos(%.1f,%.1f)\\fn%s\\fs%.1f\\b%d\\bord0%s\\1c&H%s&\\1a&H%s&}%s",
        an or 5, x, y, FONT, size, bold and 1 or 0, sh, color, al(base_alpha or 0), esc(str))
end

local function outline_style(sc)
    return { w = 1.2 * sc, color = T.line, alpha = 150 }
end

------------------------------------------------------------------
-- Geometry / layout
------------------------------------------------------------------
local function geometry()
    local w, h = mp.get_osd_size()
    if not w or w <= 0 or not h or h <= 0 then return nil end
    local sc = h / 1080
    local pw = math.min(math.max(w * WIDTH_FRAC, 1120 * sc), w - 24 * sc)
    local ph = 100 * sc
    return {
        w = w, h = h, sc = sc,
        pw = pw, ph = ph,
        px = (w - pw) / 2,
        py = h - ph - 34 * sc,
        base_py = h - ph - 34 * sc,
    }
end

local function over_pill()
    local g = st.geo
    if st.idle or not g or not st.mouse_in then return false end
    return point_in({ x = g.px - 6, y = g.py - 6, w = g.pw + 12, h = g.ph + 12 }, st.mouse_x, st.mouse_y)
end

local function over_layer()
    return st.mouse_in and st.layer ~= nil and st.layer.rect ~= nil
        and point_in(st.layer.rect, st.mouse_x, st.mouse_y)
end

local function over_skip()
    return st.mouse_in and st.skip_rect ~= nil and point_in(st.skip_rect, st.mouse_x, st.mouse_y)
end

local function over_top()
    return st.mouse_in and st.top_rect ~= nil and st.fade > 0.5
        and point_in(st.top_rect, st.mouse_x, st.mouse_y)
end

local function top_hit()
    if not over_top() then return nil end
    for id, r in pairs(st.TE or {}) do
        if point_in(r, st.mouse_x, st.mouse_y) then return id end
    end
    return nil
end

local function fhit_at(x, y)
    for i = #st.fhits, 1, -1 do
        local h = st.fhits[i]
        if point_in(h.r, x, y) then return h end
    end
    return nil
end

local function over_fcard()
    if not st.mouse_in then return false end
    for _, r in ipairs(st.fcards) do
        if point_in(r, st.mouse_x, st.mouse_y) then return true end
    end
    return false
end

local function over_up()
    return st.mouse_in and st.up_rect ~= nil and point_in(st.up_rect, st.mouse_x, st.mouse_y)
end

local function up_btn_at(x, y)
    if st.up_play_r and point_in(st.up_play_r, x, y) then return "up_play" end
    if st.up_cancel_r and point_in(st.up_cancel_r, x, y) then return "up_cancel" end
    return nil
end

local function time_text()
    local dur = mp.get_property_number("duration")
    local pos = mp.get_property_number("time-pos")
    if dur and dur > 0 then
        if st.time_mode == "remaining" then
            return "-" .. fmt_time(math.max(0, dur - (pos or 0))) .. " / " .. fmt_time(dur)
        end
        return fmt_time(pos) .. " / " .. fmt_time(dur)
    end
    return fmt_time(pos)
end

local measurer = mp.create_osd_overlay("ass-events")
measurer.hidden = true
measurer.compute_bounds = true
local width_cache = {}

-- width in OSD pixels of a text drawn with text(); digits share one width, so the
-- cache key replaces them with 0 and the result is reused while the time ticks
local function text_width(str, size, bold, res_w, res_h)
    local key = str:gsub("%d", "0") .. "|" .. string.format("%.1f", size) .. "|" .. (bold and 1 or 0) .. "|" .. res_w
    local w = width_cache[key]
    if w then return w end
    measurer.res_x, measurer.res_y = res_w, res_h
    measurer.data = string.format("{\\an7\\pos(0,0)\\fn%s\\fs%.1f\\b%d\\bord0\\shad0}%s",
        FONT, size, bold and 1 or 0, (str:gsub("%d", "0")))
    local ok, r = pcall(function() return measurer:update() end)
    if ok and type(r) == "table" and r.x0 and r.x1 then
        w = r.x1 - r.x0
    else
        w = #str * size * 0.48              -- fallback estimate
    end
    width_cache[key] = w
    return w
end

local function layout(g)
    local sc = g.sc
    local E = {}
    local pad = 30 * sc
    local GROUP_GAP = 40 * sc            -- airy space between the three groups
    g.rowy1 = g.py + 27 * sc
    g.rowy2 = g.py + 71 * sc
    g.sx0 = g.px + pad
    g.sx1 = g.px + g.pw - pad

    local function add(id, cx, cy, w, h)
        E[id] = { x = cx - w / 2, y = cy - h / 2, w = w, h = h, cx = cx, cy = cy }
    end

    E.seek = { x = g.sx0 - 8 * sc, y = g.rowy1 - 14 * sc, w = (g.sx1 - g.sx0) + 16 * sc, h = 28 * sc,
               cx = (g.sx0 + g.sx1) / 2, cy = g.rowy1 }

    -- ---- left group: time | mute, volume slider, volume number ----
    local dur = mp.get_property_number("duration")
    local L = #fmt_time(dur or 0)
    local nch = (dur and dur > 0) and (2 * L + 4) or 6      -- widest form: "-00:00 / 00:00"
    local tw = nch * 11.2 * sc
    do
        local w = text_width(time_text(), 21 * sc, false, g.w, g.h)
        local padx = 12 * sc
        E.time = { x = g.sx0 - padx, y = g.rowy2 - 16 * sc, w = w + 2 * padx, h = 32 * sc,
                   cx = g.sx0 + w / 2, cy = g.rowy2 }
    end
    local xl = g.sx0 + tw + 28 * sc
    add("mute", xl + 14 * sc, g.rowy2, 28 * sc, 36 * sc)
    xl = xl + 28 * sc + 10 * sc
    g.vx0 = xl
    g.vx1 = xl + 80 * sc
    E.vol = { x = g.vx0 - 6 * sc, y = g.rowy2 - 14 * sc, w = (g.vx1 - g.vx0) + 12 * sc, h = 28 * sc,
              cx = (g.vx0 + g.vx1) / 2, cy = g.rowy2 }
    xl = g.vx1 + 12 * sc
    add("volnum", xl + 22 * sc, g.rowy2, 44 * sc, 28 * sc)
    local left_end = xl + 44 * sc

    -- ---- right group: SUB, AUDIO, speed, ..., fullscreen ----
    local xr = g.px + g.pw - pad
    local function place(id, w, gap)
        xr = xr - w
        add(id, xr + w / 2, g.rowy2, w, 36 * sc)
        xr = xr - gap
    end
    place("fs",    30 * sc, 12 * sc)
    place("more",  30 * sc, 12 * sc)
    place("list",  30 * sc, 12 * sc)
    place("speed", 54 * sc, 12 * sc)
    place("audio", 58 * sc, 12 * sc)
    place("sub",   46 * sc, 0)
    local right_start = E.sub.x

    -- ---- center group: playback, centred in the free space between the groups ----
    local bsz, step = 38 * sc, 52 * sc
    local ids = { "prev", "back", "play", "fwd", "next" }
    local free0, free1 = left_end + GROUP_GAP, right_start - GROUP_GAP
    local cw = (#ids - 1) * step + bsz
    if free1 - free0 < cw then                     -- too tight: drop -10 / +10 first
        ids = { "prev", "play", "next" }
        cw = (#ids - 1) * step + bsz
    end
    local cx = g.px + g.pw / 2
    if free1 - free0 >= cw then
        cx = clamp(cx, free0 + cw / 2, free1 - cw / 2)
    else
        cx = (free0 + free1) / 2
    end
    for i, id in ipairs(ids) do
        add(id, cx + (i - (#ids + 1) / 2) * step, g.rowy2, bsz, bsz)
    end

    return E
end

local function chapter_at(t)
    local found = nil
    for _, c in ipairs(st.chapters or {}) do
        if c.time <= t + 0.01 then found = c end
    end
    return found
end

------------------------------------------------------------------
-- Layer drawing (list popups + panels)
------------------------------------------------------------------
local PANEL_ANIM = 0.16      -- seconds

local draw_layer_inner

local function draw_layer(g, E)
    local t0 = st.layer_t0
    local p = t0 and clamp((mp.get_time() - t0) / PANEL_ANIM, 0, 1) or 1
    if p >= 1 then
        draw_layer_inner(g, E)
        return
    end
    local e = 1 - (1 - p) ^ 3                            -- ease-out
    local sc = g.sc
    local dir = st.layer_dir or 0
    local dx = (dir == 0) and 0 or (dir * 26 * sc * (1 - e))
    local dy = (dir == 0) and (10 * sc * (1 - e)) or 0
    local first = #ev + 1
    local saved = AF
    AF = (AF or st.fade) * e
    draw_layer_inner(g, E)
    AF = saved
    for i = first, #ev do
        ev[i] = ev[i]:gsub("\\pos%(([%-%d%.]+),([%-%d%.]+)%)", function(a, b)
            return string.format("\\pos(%.1f,%.1f)", tonumber(a) + dx, tonumber(b) + dy)
        end, 1)
    end
end

draw_layer_inner = function(g, E)
    local L = st.layer
    if not L then return end
    local sc = g.sc
    local mx, my = st.mouse_x, st.mouse_y
    L.hits = {}
    local function addhit(h) L.hits[#L.hits + 1] = h end
    local function hov(r) return st.mouse_in and point_in(r, mx, my) end
    local anchor = E[L.anchor]
    local bk = L.prev and 30 * sc or 0

    -- breadcrumb title: "Tools  >  Picture"; the parent part is clickable (goes back)
    local function parent_name(P)
        if P.kind == "tools" then return "Tools" end
        if P.kind == "list" then return P.title or ((P.sub == "menu") and "Menu" or "Back") end
        local names = { picture = "Picture", delays = "Sync delays", ui = "Interface", keys = "Shortcuts",
                        subs = "Subtitle style", help = "Shortcuts" }
        return names[P.kind] or "Back"
    end
    local function title(tx, ty, label, size)
        if not L.prev then
            text(tx, ty, label, size, T.dim, 4, 0, true)
            return
        end
        local ptxt = parent_name(L.prev) .. "  \226\128\186  "
        local w = text_width(ptxt, size, true, g.w, g.h)
        local r = { x = tx - 4 * sc, y = ty - 13 * sc, w = w + 4 * sc, h = 26 * sc,
                    kind = "button", id = "crumb", close = false, run = go_back }
        addhit(r)
        text(tx, ty, ptxt, size, hov(r) and T.accent or T.dim, 4, 0, true)
        text(tx + w, ty, label, size, T.text, 4, 0, true)
    end

    -- small helper: text button with hover highlight
    local function button(r, label, size, run, close, id)
        r.kind = "button"; r.run = run; r.close = close
        r.id = id or (L.kind .. ":" .. label)
        addhit(r)
        if hov(r) then shape(path_rrect(r.x, r.y, r.w, r.h, 9 * sc), T.accent, 215) end
        text(r.x + r.w / 2, r.y + r.h / 2, label, size, hov(r) and T.accent or T.text, 5, 0, true)
    end

    if L.kind == "list" then
        local n_all = #L.items
        local vis = math.min(n_all, L.max_vis or 12)
        L.scroll = clamp(math.floor(L.scroll or 0), 0, math.max(0, n_all - vis))
        local item_h, padv = 34 * sc, 8 * sc
        local title_h = L.title and 32 * sc or 0
        local maxc = 10
        for i = 1, n_all do maxc = math.max(maxc, #L.items[i].label) end
        maxc = math.min(maxc, 52)
        local w2 = maxc * 9.4 * sc + 64 * sc
        local h2 = vis * item_h + 2 * padv + title_h
        local ax = anchor and anchor.cx or (g.px + g.pw / 2)
        local x = clamp(ax - w2 / 2, g.px, math.max(g.px, g.px + g.pw - w2))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        if L.at then
            x = clamp(L.at.x, 8 * sc, math.max(8 * sc, g.w - w2 - 8 * sc))
            y = clamp(L.at.y, 8 * sc, math.max(8 * sc, g.h - h2 - 8 * sc))
        end
        L.rect = { x = x, y = y, w = w2, h = h2 }
        shape(path_rrect(x, y, w2, h2, 18 * sc), T.bg, 0x28, outline_style(sc))
        if L.title then
            title(x + 22 * sc + bk, y + padv + 14 * sc, L.title, 15 * sc)
        end
        local y0 = y + padv + title_h
        for i = 1, vis do
            local it = L.items[L.scroll + i]
            local r = { x = x + 6 * sc, y = y0 + (i - 1) * item_h, w = w2 - 12 * sc, h = item_h,
                        kind = "button", run = it.run, close = true, id = "item" .. (L.scroll + i) }
            addhit(r)
            if hov(r) then shape(path_rrect(r.x, r.y, r.w, r.h, 9 * sc), T.accent, 225) end
            if it.active then shape(path_circle(x + 24 * sc, r.y + item_h / 2, 4 * sc), T.accent, 0) end
            text(x + 40 * sc, r.y + item_h / 2, it.label, 19 * sc, it.active and T.accent or T.text, 4)
        end
        if L.scroll > 0 then
            local cx2 = x + w2 - 22 * sc
            shape(path_poly({ { cx2 - 6 * sc, y + padv + 20 * sc }, { cx2 + 6 * sc, y + padv + 20 * sc },
                              { cx2, y + padv + 12 * sc } }), T.dim, 0)
        end
        if L.scroll + vis < n_all then
            local cx2 = x + w2 - 22 * sc
            shape(path_poly({ { cx2 - 6 * sc, y + h2 - padv - 20 * sc }, { cx2 + 6 * sc, y + h2 - padv - 20 * sc },
                              { cx2, y + h2 - padv - 12 * sc } }), T.dim, 0)
        end

    elseif L.kind == "tools" then
        local tiles = tools_tiles()
        local by = {}
        for _, t in ipairs(tiles) do by[t.label] = t end
        local GROUPS = {
            { "Picture",  { "Neural upscale", "Mode", "Quality", "Original", "Deband", "Denoise", "Picture", "Light scrub" } },
            { "Playback", { "Playlist", "Continue", "Auto-next", "Skip Opening", "Sleep timer", "A-B loop", "Screenshot" } },
            { "Sound and subtitles", { "Subtitle style", "Sync delays", "Night mode" } },
            { "Interface", { "Theme", "Mini bar", "Notifications", "Stats", "Shortcuts", "Interface" } },
        }
        local placed, sections = {}, {}
        for _, gr in ipairs(GROUPS) do
            local list = {}
            for _, lbl in ipairs(gr[2]) do
                if by[lbl] then list[#list + 1] = by[lbl]; placed[lbl] = true end
            end
            if #list > 0 then sections[#sections + 1] = { name = gr[1], tiles = list } end
        end
        local rest = {}
        for _, t in ipairs(tiles) do if not placed[t.label] then rest[#rest + 1] = t end end
        if #rest > 0 then sections[#sections + 1] = { name = "Other", tiles = rest } end

        local cols, tw, th, gap, marg = 4, 150 * sc, 58 * sc, 10 * sc, 16 * sc
        local head_h, sec_gap = 26 * sc, 14 * sc
        local w2 = cols * tw + (cols - 1) * gap + 2 * marg
        local title_h = 34 * sc
        local body = 0
        for i, sec in ipairs(sections) do
            local rows = math.ceil(#sec.tiles / cols)
            body = body + head_h + rows * th + (rows - 1) * gap + ((i < #sections) and sec_gap or 0)
        end
        local h2 = title_h + body + 2 * marg
        local x = clamp(g.px + g.pw - w2, 12 * sc, math.max(12 * sc, g.w - w2 - 12 * sc))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        shape(path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x28, outline_style(sc))
        title(x + marg + 4 * sc + bk, y + marg + 12 * sc, "Tools", 16 * sc)
        local cy = y + marg + title_h
        for si, sec in ipairs(sections) do
            text(x + marg + 2 * sc, cy + head_h / 2 - 2 * sc, sec.name:upper(), 12 * sc, T.accent, 4, 0, true)
            shape(path_rect(x + marg + #sec.name * 8.4 * sc + 14 * sc, cy + head_h / 2 - 2 * sc,
                  math.max(0, w2 - 2 * marg - #sec.name * 8.4 * sc - 14 * sc), 1 * sc), T.line, 160)
            cy = cy + head_h
            for i, t in ipairs(sec.tiles) do
                local c = (i - 1) % cols
                local r0 = math.floor((i - 1) / cols)
                local r = { x = x + marg + c * (tw + gap), y = cy + r0 * (th + gap), w = tw, h = th,
                            kind = "button", run = t.run, close = false, id = "tile:" .. t.label }
                addhit(r)
                shape(path_rrect(r.x, r.y, r.w, r.h, 12 * sc), T.accent, hov(r) and 214 or 238)
                text(r.x + 14 * sc, r.y + 17 * sc, t.label, 14 * sc, T.dim, 4)
                text(r.x + 14 * sc, r.y + 40 * sc, t.status, 19 * sc, t.on and T.accent or T.text, 4, 0, true)
            end
            local rows = math.ceil(#sec.tiles / cols)
            cy = cy + rows * th + (rows - 1) * gap + sec_gap
        end

    elseif L.kind == "picture" then
        local w2, pad = 470 * sc, 20 * sc
        local row_h = 42 * sc
        local title_h = 36 * sc
        local h2 = title_h + #PIC * row_h + 50 * sc + 2 * pad
        local x = clamp(g.px + g.pw - w2, 12 * sc, math.max(12 * sc, g.w - w2 - 12 * sc))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        shape(path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x28, outline_style(sc))
        title(x + pad + bk, y + pad + 8 * sc, "Picture", 16 * sc)
        text(x + w2 - pad, y + pad + 8 * sc, "click a number to type  |  wheel = +/-1", 13 * sc, T.dim, 6)
        local tx0, tx1 = x + pad + 110 * sc, x + w2 - pad - 56 * sc
        for i, p in ipairs(PIC) do
            local prop, label = p[1], p[2]
            local ry = y + pad + title_h + (i - 1) * row_h + row_h / 2
            local val = mp.get_property_number(prop) or 0
            local f = clamp((val + 100) / 200, 0, 1)
            local hit = { x = tx0 - 8 * sc, y = ry - 16 * sc, w = (tx1 - tx0) + 16 * sc, h = 32 * sc,
                          kind = "slider", tx0 = tx0, tx1 = tx1, min = -100, max = 100, prop = prop, o = ED.PIC,
                          set = function(v) mp.set_property_number(prop, v) end }
            addhit(hit)
            local hot_s = hov(hit) or (st.drag == "slider" and st.drag_hit and st.drag_hit.tx0 == tx0 and st.drag_hit.y == hit.y)
            local bh = (hot_s and 6 or 4) * sc
            text(x + pad, ry, label, 17 * sc, T.text, 4)
            shape(path_rrect(tx0, ry - bh / 2, tx1 - tx0, bh, bh / 2), T.accent, 200)
            shape(path_rect((tx0 + tx1) / 2 - 1 * sc, ry - 6 * sc, 2 * sc, 12 * sc), T.dim, 60)
            local fx = tx0 + (tx1 - tx0) * f
            local mid = (tx0 + tx1) / 2
            shape(path_rrect(math.min(mid, fx), ry - bh / 2, math.max(bh, math.abs(fx - mid)), bh, bh / 2), T.accent, 0)
            shape(path_circle(fx, ry, 7 * sc), T.accent, 0)
            local fr = { x = x + w2 - pad - 54 * sc, y = ry - 15 * sc, w = 54 * sc, h = 30 * sc,
                         kind = "button", id = "val:" .. prop, prop = prop, o = ED.PIC, close = false,
                         run = function() ED.begin(prop, ED.PIC) end }
            addhit(fr)
            if st.edit and st.edit.prop == prop then
                shape(path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
                local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
                text(fr.x + fr.w - 8 * sc, ry, st.edit.buf .. caret, 17 * sc, T.accent, 6, 0, true)
            else
                shape(path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.accent, hov(fr) and 218 or 238)
                text(fr.x + fr.w - 8 * sc, ry, string.format("%d", val), 17 * sc, T.text, 6)
            end
        end
        local rr = { x = x + w2 - pad - 110 * sc, y = y + h2 - pad - 36 * sc, w = 110 * sc, h = 36 * sc }
        button(rr, "Reset", 16 * sc, function()
            for _, p in ipairs(PIC) do mp.set_property_number(p[1], 0) end
        end, false, "pic-reset")

    elseif L.kind == "delays" then
        local w2, pad = 470 * sc, 20 * sc
        local row_h = 54 * sc
        local title_h = 36 * sc
        local h2 = title_h + 2 * row_h + 2 * pad
        local x = clamp(g.px + g.pw - w2, 12 * sc, math.max(12 * sc, g.w - w2 - 12 * sc))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        shape(path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x28, outline_style(sc))
        title(x + pad + bk, y + pad + 8 * sc, "Sync delays (+ = later)", 16 * sc)
        text(x + w2 - pad, y + pad + 8 * sc, "click a value to type", 13 * sc, T.dim, 6)
        local rows = { { "sub-delay", "Subtitles" }, { "audio-delay", "Audio" } }
        for i, rw in ipairs(rows) do
            local prop, label = rw[1], rw[2]
            local ry = y + pad + title_h + (i - 1) * row_h + row_h / 2
            local val = mp.get_property_number(prop) or 0
            text(x + pad, ry, label, 17 * sc, T.text, 4)
            local bx = x + pad + 120 * sc
            button({ x = bx, y = ry - 17 * sc, w = 38 * sc, h = 34 * sc }, "-", 22 * sc,
                function() nudge(prop, -0.1) end, false, prop .. "-minus")
            local fr = { x = bx + 38 * sc + 6 * sc, y = ry - 15 * sc, w = 88 * sc, h = 30 * sc,
                         kind = "button", id = "val:" .. prop, prop = prop, o = ED.DELAY, close = false,
                         run = function() ED.begin(prop, ED.DELAY) end }
            addhit(fr)
            if st.edit and st.edit.prop == prop then
                shape(path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
                local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
                text(fr.x + fr.w / 2, ry, st.edit.buf .. caret, 18 * sc, T.accent, 5, 0, true)
            else
                shape(path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.accent, hov(fr) and 218 or 238)
                text(fr.x + fr.w / 2, ry, string.format("%+.1f s", val), 18 * sc, T.text, 5, 0, true)
            end
            button({ x = bx + 38 * sc + 100 * sc, y = ry - 17 * sc, w = 38 * sc, h = 34 * sc }, "+", 22 * sc,
                function() nudge(prop, 0.1) end, false, prop .. "-plus")
            button({ x = x + w2 - pad - 80 * sc, y = ry - 17 * sc, w = 80 * sc, h = 34 * sc }, "Reset", 15 * sc,
                function() mp.set_property_number(prop, 0) end, false, prop .. "-reset")
        end

    elseif L.kind == "ui" then
        local w2, pad = 520 * sc, 20 * sc
        local row_h = 50 * sc
        local title_h = 36 * sc
        local h2 = title_h + 3 * row_h + 52 * sc + 2 * pad
        local x = clamp(g.px + g.pw - w2, 12 * sc, math.max(12 * sc, g.w - w2 - 12 * sc))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        shape(path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x28, outline_style(sc))
        title(x + pad + bk, y + pad + 8 * sc, "Interface", 16 * sc)
        text(x + w2 - pad, y + pad + 8 * sc, "click a value to type  |  wheel = +/-", 13 * sc, T.dim, 6)
        local cx0 = x + pad + 170 * sc
        local function setter(k) return function(v) st.ui[k] = v; apply_ui(); save_state() end end
        local rows = {
            { "Hide after", "ui:hide", { min = 1, max = 10, step = 0.5, dec = 1, maxdigits = 3,
                get = function() return st.ui.hide end, set = setter("hide") }, function(v) return string.format("%.1f s", v) end },
            { "Transparency", "ui:trans", { min = 0, max = 90, step = 5, dec = 0, maxdigits = 2,
                get = function() return st.ui.trans end, set = setter("trans") }, function(v) return string.format("%d %%", v) end },
            { "Pill width", "ui:width", { min = 55, max = 90, step = 1, dec = 0, maxdigits = 2,
                get = function() return st.ui.width end, set = setter("width") }, function(v) return string.format("%d %%", v) end },
        }
        for i, rw in ipairs(rows) do
            local label, prop, o, disp = rw[1], rw[2], rw[3], rw[4]
            local ry = y + pad + title_h + (i - 1) * row_h + row_h / 2
            text(x + pad, ry, label, 17 * sc, T.text, 4)
            local function stepv(d)
                o.set(ED.round_to(clamp(o.get() + d * o.step, o.min, o.max), o.dec))
            end
            button({ x = cx0, y = ry - 16 * sc, w = 36 * sc, h = 32 * sc }, "-", 22 * sc,
                function() stepv(-1) end, false, prop .. "-minus")
            local fr = { x = cx0 + 44 * sc, y = ry - 15 * sc, w = 96 * sc, h = 30 * sc,
                         kind = "button", id = "val:" .. prop, prop = prop, o = o, close = false,
                         run = function() ED.begin(prop, o) end }
            addhit(fr)
            if st.edit and st.edit.prop == prop then
                shape(path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
                local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
                text(fr.x + fr.w / 2, ry, st.edit.buf .. caret, 17 * sc, T.accent, 5, 0, true)
            else
                shape(path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.accent, hov(fr) and 218 or 238)
                text(fr.x + fr.w / 2, ry, disp(o.get()), 17 * sc, T.text, 5, 0, true)
            end
            button({ x = cx0 + 148 * sc, y = ry - 16 * sc, w = 36 * sc, h = 32 * sc }, "+", 22 * sc,
                function() stepv(1) end, false, prop .. "-plus")
        end
        local fy = y + h2 - pad - 34 * sc
        text(x + pad, fy + 17 * sc, "Pill width has a minimum so all buttons fit", 13 * sc, T.dim, 4)
        button({ x = x + w2 - pad - 100 * sc, y = fy, w = 100 * sc, h = 34 * sc }, "Reset", 16 * sc, function()
            st.ui = { hide = 3, trans = 23, width = 55 }
            apply_ui()
            save_state()
        end, false, "ui-reset")

    elseif L.kind == "keys" then
        local row_h, pad = 32 * sc, 20 * sc
        local w2 = 520 * sc
        local title_h = 40 * sc
        local cf = st.conflict
        local strip_h = cf and 86 * sc or 0
        local foot_h = 48 * sc
        local vis = math.max(5, math.floor((g.py - 40 * sc - title_h - 2 * pad - strip_h - foot_h) / row_h))
        vis = math.min(vis, #SHORTCUTS)
        L.scroll = clamp(math.floor(L.scroll or 0), 0, math.max(0, #SHORTCUTS - vis))
        local h2 = title_h + vis * row_h + 2 * pad + strip_h + foot_h
        local x = clamp(g.px + g.pw - w2, 12 * sc, math.max(12 * sc, g.w - w2 - 12 * sc))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        shape(path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x28, outline_style(sc))
        title(x + pad + bk, y + pad + 8 * sc, "Shortcuts", 16 * sc)
        text(x + w2 - pad, y + pad + 8 * sc,
             st.capture and "Esc cancels" or "click an action to change its key", 13 * sc, T.dim, 6)
        local y0 = y + pad + title_h
        for i = 1, vis do
            local a = SHORTCUTS[L.scroll + i]
            local ry = y0 + (i - 1) * row_h + row_h / 2
            if a.group then
                text(x + pad, ry + 4 * sc, a.group:upper(), 12 * sc, T.accent, 4, 0, true)
            else
                local r = { x = x + 8 * sc, y = ry - row_h / 2 + 2 * sc, w = w2 - 16 * sc, h = row_h - 4 * sc,
                            kind = "button", id = "key:" .. a.id, close = false,
                            run = function() if KB.start_capture then KB.start_capture(a.id) end end }
                addhit(r)
                local capt = st.capture == a.id
                if capt then
                    shape(path_rrect(r.x, r.y, r.w, r.h, 8 * sc), T.accent, 215)
                elseif hov(r) then
                    shape(path_rrect(r.x, r.y, r.w, r.h, 8 * sc), T.accent, 232)
                end
                text(x + pad, ry, a.label, 16 * sc, capt and T.accent or T.text, 4, 0, capt)
                local kl = capt and "Press a key..." or key_label(key_of(a))
                local kw = math.max(44 * sc, #kl * 9.5 * sc + 20 * sc)
                local kx = x + w2 - pad - kw
                if capt then
                    shape(path_rrect(kx, ry - 12 * sc, kw, 24 * sc, 6 * sc), T.bg, 0,
                          { w = 1.6 * sc, color = T.accent, alpha = 0 })
                else
                    shape(path_rrect(kx, ry - 12 * sc, kw, 24 * sc, 6 * sc), T.accent, 225,
                          { w = 1 * sc, color = T.line, alpha = 120 })
                end
                text(kx + kw / 2, ry, kl, 14 * sc, capt and T.accent or T.text, 5, 0, true)
                if not capt and key_of(a) ~= a.key then
                    -- changed from default: dot after the name + a reset button left of the key
                    shape(path_circle(x + pad + #a.label * 8.6 * sc + 10 * sc, ry, 3 * sc), T.accent, 0)
                    local rr = { x = kx - 34 * sc, y = ry - 13 * sc, w = 26 * sc, h = 26 * sc,
                                 kind = "button", id = "rst:" .. a.id, close = false,
                                 run = function() KB.reset_action(a.id) end }
                    addhit(rr)
                    local hr = hov(rr)
                    if hr then shape(path_rrect(rr.x, rr.y, rr.w, rr.h, 6 * sc), T.accent, 215) end
                    text(rr.x + rr.w / 2, ry, "x", 14 * sc, hr and T.accent or T.dim, 5, 0, true)
                end
            end
        end
        if L.scroll > 0 then
            local cx2 = x + w2 / 2
            shape(path_poly({ { cx2 - 6 * sc, y0 - 4 * sc }, { cx2 + 6 * sc, y0 - 4 * sc }, { cx2, y0 - 11 * sc } }), T.dim, 0)
        end
        do
            local fy = y + h2 - pad - 34 * sc
            local changed = 0
            for _, a in ipairs(SHORTCUTS) do if a.id and key_of(a) ~= a.key then changed = changed + 1 end end
            text(x + pad, fy + 17 * sc,
                 changed > 0 and (changed .. " changed  |  x resets one") or "All keys are default", 13 * sc, T.dim, 4)
            if changed > 0 then
                button({ x = x + w2 - pad - 110 * sc, y = fy, w = 110 * sc, h = 34 * sc }, "Reset all", 15 * sc,
                    function() KB.reset_all() end, false, "keys-reset-all")
            end
        end
        if cf then
            local sy = y + h2 - pad - foot_h - strip_h + 10 * sc
            shape(path_rect(x + pad, sy - 6 * sc, w2 - 2 * pad, 1 * sc), T.line, 120)
            text(x + pad, sy + 14 * sc, key_label(cf.key) .. " is already used by " .. KB.action_label(cf.other) .. ".",
                 15 * sc, T.text, 4, 0, true)
            local old = cf.old and key_label(cf.old) or "no key"
            text(x + pad, sy + 40 * sc, "Swap: " .. KB.action_label(cf.other) .. " gets " .. old, 13 * sc, T.dim, 4)
            button({ x = x + w2 - pad - 196 * sc, y = sy + 24 * sc, w = 92 * sc, h = 32 * sc }, "Swap", 15 * sc,
                function() KB.resolve_conflict(true) end, false, "cf-swap")
            button({ x = x + w2 - pad - 96 * sc, y = sy + 24 * sc, w = 96 * sc, h = 32 * sc }, "Cancel", 15 * sc,
                function() KB.resolve_conflict(false) end, false, "cf-cancel")
        end
        if L.scroll + vis < #SHORTCUTS then
            local cx2 = x + w2 / 2
            local yb = y + h2 - 8 * sc - strip_h - foot_h
            shape(path_poly({ { cx2 - 6 * sc, yb - 7 * sc }, { cx2 + 6 * sc, yb - 7 * sc }, { cx2, yb } }), T.dim, 0)
        end

    elseif L.kind == "help" then
        local keys = {}
        for _, a in ipairs(SHORTCUTS) do
            if a.id then
                local k = key_of(a)
                if k then keys[#keys + 1] = { key_label(k), a.label } end
            end
        end
        keys[#keys + 1] = { "Tab", "Hold: original picture" }
        keys[#keys + 1] = { "Tab x2", "Stay on original" }
        keys[#keys + 1] = { "Right-click", "Menu" }
        keys[#keys + 1] = { "Click / double", "Pause / fullscreen" }
        keys[#keys + 1] = { "Hold right half", "2x speed" }
        keys[#keys + 1] = { "Wheel", "Volume" }
        local per = math.ceil(#keys / 2)
        local colw, row_h, pad = 380 * sc, 25 * sc, 22 * sc
        local w2 = 2 * colw + 2 * pad
        local h2 = per * row_h + 2 * pad + 40 * sc
        local x = (g.w - w2) / 2
        local y = math.max(10 * sc, (g.h - h2) / 2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        shape(path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x18, outline_style(sc))
        title(x + pad + bk, y + pad + 6 * sc, "Keyboard shortcuts", 17 * sc)
        text(x + w2 - pad, y + pad + 6 * sc, "Esc or click outside to close", 13 * sc, T.dim, 6)
        for i, kv in ipairs(keys) do
            local c = (i <= per) and 0 or 1
            local r = (i <= per) and (i - 1) or (i - 1 - per)
            local kx = x + pad + c * colw
            local ky = y + pad + 40 * sc + r * row_h + row_h / 2
            text(kx, ky, kv[1], 14 * sc, T.accent, 4, 0, true)
            text(kx + 150 * sc, ky, kv[2], 14 * sc, T.text, 4)
        end

    elseif L.kind == "subs" then
        local w2, pad = 540 * sc, 20 * sc
        local row_h = 46 * sc
        local title_h = 36 * sc
        local h2 = title_h + 6 * row_h + 52 * sc + 2 * pad
        local x = clamp(g.px + g.pw - w2, 12 * sc, math.max(12 * sc, g.w - w2 - 12 * sc))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        shape(path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x28, outline_style(sc))
        title(x + pad + bk, y + pad + 8 * sc, "Subtitle style", 16 * sc)
        text(x + w2 - pad, y + pad + 8 * sc, "click a value to type  |  wheel = +/-", 13 * sc, T.dim, 6)
        local cx0 = x + pad + 150 * sc
        local s = st.subs
        local function row_y(i) return y + pad + title_h + (i - 1) * row_h + row_h / 2 end

        local function step_prop(prop, o, d)
            local cur = ED.round_to(mp.get_property_number(prop) or 0, o.dec)
            mp.set_property_number(prop, ED.round_to(clamp(cur + d * o.step, o.min, o.max), o.dec))
        end

        local function stepper(i, label, prop, o, disp)
            local ry = row_y(i)
            text(x + pad, ry, label, 17 * sc, T.text, 4)
            button({ x = cx0, y = ry - 16 * sc, w = 36 * sc, h = 32 * sc }, "-", 22 * sc,
                function() step_prop(prop, o, -1) end, false, prop .. "-minus")
            local fr = { x = cx0 + 44 * sc, y = ry - 15 * sc, w = 90 * sc, h = 30 * sc,
                         kind = "button", id = "val:" .. prop, prop = prop, o = o, close = false,
                         run = function() ED.begin(prop, o) end }
            addhit(fr)
            if st.edit and st.edit.prop == prop then
                shape(path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
                local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
                text(fr.x + fr.w / 2, ry, st.edit.buf .. caret, 17 * sc, T.accent, 5, 0, true)
            else
                shape(path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.accent, hov(fr) and 218 or 238)
                text(fr.x + fr.w / 2, ry, disp(mp.get_property_number(prop) or 0), 17 * sc, T.text, 5, 0, true)
            end
            button({ x = cx0 + 142 * sc, y = ry - 16 * sc, w = 36 * sc, h = 32 * sc }, "+", 22 * sc,
                function() step_prop(prop, o, 1) end, false, prop .. "-plus")
        end

        local function chips(i, label, opts)
            local ry = row_y(i)
            text(x + pad, ry, label, 17 * sc, T.text, 4)
            local cx = cx0
            for _, c in ipairs(opts) do
                local cw = (#c[1] * 9 + 34) * sc
                local r = { x = cx, y = ry - 15 * sc, w = cw, h = 30 * sc,
                            kind = "button", run = c[3], close = false, id = "chip:" .. label .. ":" .. c[1] }
                addhit(r)
                if c[2] then
                    shape(path_rrect(r.x, r.y, r.w, r.h, r.h / 2), T.accent, 205,
                        { w = 1.4 * sc, color = T.accent, alpha = 0 })
                else
                    shape(path_rrect(r.x, r.y, r.w, r.h, r.h / 2), T.accent, hov(r) and 215 or 238)
                end
                text(r.x + r.w / 2, r.y + r.h / 2, c[1], 15 * sc, (c[2] or hov(r)) and T.accent or T.text, 5, 0, c[2])
                cx = cx + cw + 8 * sc
            end
        end

        local function setsub(k, v)
            s[k] = v
            local ok = apply_subs_style()
            if k == "box" and v and not ok then toast("Background box needs a newer mpv", 2) end
            save_state()
        end

        stepper(1, "Size", "sub-scale", ED.SCALE, function(v) return string.format("%.2fx", v) end)
        stepper(2, "Position", "sub-pos", ED.SUBPOS, function(v) return string.format("%d", math.floor(v + 0.5)) end)
        text(cx0 + 190 * sc, row_y(2), "100 = bottom", 13 * sc, T.dim, 4)
        chips(3, "Color", {
            { "White",  s.color == "White",  function() setsub("color", "White") end },
            { "Yellow", s.color == "Yellow", function() setsub("color", "Yellow") end },
            { "Gray",   s.color == "Gray",   function() setsub("color", "Gray") end },
        })
        chips(4, "Outline", {
            { "Thin",   s.outline == "Thin",   function() setsub("outline", "Thin") end },
            { "Normal", s.outline == "Normal", function() setsub("outline", "Normal") end },
            { "Thick",  s.outline == "Thick",  function() setsub("outline", "Thick") end },
        })
        chips(5, "Background", {
            { "Off", not s.box, function() setsub("box", false) end },
            { "Box", s.box == true, function() setsub("box", true) end },
        })
        chips(6, "Styled subs", {
            { "Keep look", not s.override, function() setsub("override", false) end },
            { "Override",  s.override == true, function() setsub("override", true) end },
        })

        local fy = y + h2 - pad - 34 * sc
        text(x + pad, fy + 17 * sc, "Override also restyles ASS (anime) subs", 13 * sc, T.dim, 4)
        button({ x = x + w2 - pad - 100 * sc, y = fy, w = 100 * sc, h = 34 * sc }, "Reset", 16 * sc, function()
            st.subs = { scale = 1, pos = 100, color = "White", outline = "Normal", box = false, override = false }
            apply_subs()
            save_state()
        end, false, "subs-reset")
    end

    -- back button (top-left of any panel opened from another panel)
    if L.prev and L.rect then
        local r0 = L.rect
        local lx = (L.kind == "list") and 22 * sc or ((L.kind == "help") and 24 * sc or 20 * sc)
        local cy = r0.y + ((L.kind == "list") and 22 * sc or ((L.kind == "help") and 30 * sc or 28 * sc))
        local br = { x = r0.x + lx - 8 * sc, y = cy - 14 * sc, w = 32 * sc, h = 28 * sc,
                     kind = "button", id = "back", close = false, run = go_back }
        addhit(br)
        local hb = hov(br)
        if hb then shape(path_rrect(br.x, br.y, br.w, br.h, 8 * sc), T.accent, 215) end
        local c = hb and T.accent or T.text
        local ax, t = br.x + 12 * sc, 2 * sc
        shape(path_poly({ { ax + 7 * sc, cy - 8 * sc }, { ax + 7 * sc + t, cy - 8 * sc + t },
                          { ax + t * 1.4, cy }, { ax + 7 * sc + t, cy + 8 * sc - t }, { ax + 7 * sc, cy + 8 * sc },
                          { ax - 0.5 * sc, cy } }), c, 0)
    end
end

------------------------------------------------------------------
-- Rendering
------------------------------------------------------------------
function PL.draw(g, now)
    local P = st.pl
    st.pl_edge = nil
    PL.want = nil
    if not P then st.pl_rect = nil return end
    local sc = g.sc
    local p = clamp((now - P.t0) / PL.ANIM, 0, 1)
    local e = 1 - (1 - p) ^ 3
    if P.closing and p >= 1 then st.pl, st.pl_rect = nil, nil return end
    local a = P.closing and (1 - e) or e
    a = a * st.fade * st.fade * (3 - 2 * st.fade)     -- hides and returns together with the pill
    if a < 0.002 then st.pl_rect = nil return end
    local live = not P.closing and a > 0.5
    if live and PL.paused_probe and not PL.busy then PL.probe_next() end
    local w = PL.W * sc
    local x = 14 * sc - (1 - a) * 40 * sc                -- left edge, slides in from the left
    local y = (TOPBAR_H + 14) * sc
    local h = math.max(220 * sc, g.base_py - 16 * sc - y)
    local box = { x = x, y = y, w = w, h = h }
    st.pl_edge = x + w           -- the mode badge sits beside the drawer (follows the slide)
    st.pl_rect = live and box or nil
    if live then st.fcards_new[#st.fcards_new + 1] = box end
    local function button(id, r, run)
        if live then st.fhits_new[#st.fhits_new + 1] = { id = id, r = r, run = run } end
    end
    AF = a
    shape(path_rrect(x, y, w, h, 20 * sc), T.bg, 0x28, outline_style(sc))

    -- header: title, "4 / 12", close
    local pad = 20 * sc
    local n = #P.items
    text(x + pad, y + 32 * sc, "Playlist", 19 * sc, T.text, 4, 0, true)
    if n > 0 then
        text(x + w - 132 * sc, y + 32 * sc, (P.cur and (P.cur .. " / ") or "") .. n, 15 * sc, T.dim, 6)
    end
    -- header buttons: shuffle, loop, close (Material icons, 18 px glyphs in 32 px boxes, 36 px apart)
    local function hbtn(id, bx, icon, on, run)
        local r = { x = bx, y = y + 16 * sc, w = 32 * sc, h = 32 * sc }
        local hv = st.hover == id
        if hv then shape(path_rrect(r.x, r.y, r.w, r.h, 9 * sc), T.accent, 215) end
        local c = (hv or on) and T.accent or T.dim
        PL.icon(shape, icon, r.x + r.w / 2, r.y + r.h / 2 - (on and 1.5 * sc or 0), 18 * sc, c, 0)
        if on then shape(path_circle(r.x + r.w / 2, r.y + r.h - 3 * sc, 1.8 * sc), T.accent, 0) end  -- "on" dot
        button(id, r, run)
    end
    local ls = PL.loop_state()
    hbtn("f:pl_shuffle", x + w - 120 * sc, "shuffle", false, PL.shuffle)
    hbtn("f:pl_loop", x + w - 84 * sc, (ls == "one") and "loop_one" or "loop_all", ls ~= "off", PL.cycle_loop)
    hbtn("f:pl_close", x + w - 48 * sc, "close", false, PL.toggle)
    local sub
    if P.mode == "queue" then
        sub = "Your queue  (" .. n .. " files)"
    else
        local d0 = P.dir and (P.dir:gsub("[/\\]+$", "")) or ""
        if P.seasons then d0 = (utils.split_path(d0) or ""):gsub("[/\\]+$", "") end   -- series folder
        sub = d0:match("([^/\\]+)$") or ""
    end
    local left, unknown = 0, false                              -- unwatched time in the list
    for i, it in ipairs(P.items) do
        if i == P.cur then
            local d = mp.get_property_number("duration")
            if d then left = left + math.max(0, d - (mp.get_property_number("time-pos") or 0)) end
        else
            local e = it.key and st.seen[it.key]
            if type(e) == "table" and (e.d or 0) > 0 then
                if not e.done then left = left + math.max(0, e.d - (((e.p or 0) >= 30) and e.p or 0)) end
            else
                unknown = true
            end
        end
    end
    local ltxt = nil
    if n > 0 then
        ltxt = (left < 1 and not unknown) and "All watched"
            or (PL.hm(left) .. (unknown and "+" or "") .. " left")
        text(x + w - pad, y + 58 * sc, ltxt, 13 * sc, T.dim, 6)
    end
    text(x + pad, y + 58 * sc, trunc(sub, ltxt and 26 or 40), 14 * sc, T.dim, 4)
    shape(path_rect(x + pad, y + 76 * sc, w - 2 * pad, 1 * sc), T.line, 160)

    -- rows
    local ly0 = y + 84 * sc
    local rh = PL.ROW * sc
    local vis = math.max(1, math.floor((y + h - 12 * sc - ly0) / rh))
    -- what is listed: files, or season headers with the files of open seasons
    local rows = {}
    if P.seasons then
        for si, sz in ipairs(P.seasons) do
            rows[#rows + 1] = { head = si }
            if P.open[sz.name] then
                for i, it in ipairs(P.items) do if it.season == si then rows[#rows + 1] = { idx = i } end end
            end
        end
    else
        for i = 1, n do rows[i] = { idx = i } end
    end
    local nr = #rows
    if P.want_center and P.cur then
        for ri, rw in ipairs(rows) do
            if rw.idx == P.cur then P.scroll = ri - math.floor(vis / 2) - 1 end
        end
        P.want_center = false
    end
    P.scroll = clamp(math.floor(P.scroll or 0), 0, math.max(0, nr - vis))
    local drag = live and PL.drag or nil
    if drag then
        local my = st.mouse_y
        if now - (drag.as or 0) > 0.07 then                      -- scroll while held near an edge
            if my < ly0 + rh * 0.5 and P.scroll > 0 then
                P.scroll, drag.as = P.scroll - 1, now
            elseif my > ly0 + vis * rh - rh * 0.5 and P.scroll + vis < nr then
                P.scroll, drag.as = P.scroll + 1, now
            end
        end
        -- drop point in rows (season headers included), then as "files above it" for playlist-move
        drag.rslot = clamp(math.floor((my - ly0) / rh + 0.5) + P.scroll, 0, nr)
        drag.slot = n
        for ri = drag.rslot + 1, nr do
            if rows[ri].idx then
                drag.slot = rows[ri].idx - 1
                break
            elseif rows[ri].head then
                for ii, it in ipairs(P.items) do
                    if it.season == rows[ri].head then drag.slot = ii - 1; break end
                end
                break
            end
        end
    end
    if n == 0 then
        text(x + w / 2, ly0 + 40 * sc, P.dir and "No videos in this folder" or "Not a file on this PC",
             16 * sc, T.dim, 5)
    end
    local maxch = math.max(8, math.floor((w - 2 * pad - 92 * sc) / (8.4 * sc)))
    for i = 1, math.min(vis, nr - P.scroll) do
        local rw = rows[P.scroll + i]
        local r = { x = x + 8 * sc, y = ly0 + (i - 1) * rh, w = w - 16 * sc, h = rh - 2 * sc }
        if rw.head then                                              -- season header: click to open / close
            local sz = P.seasons[rw.head]
            local id = "f:plS" .. rw.head
            local hv = st.hover == id
            local open = P.open[sz.name]
            if hv then shape(path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 215) end
            local cy = r.y + r.h / 2
            local ix = x + pad + 3 * sc
            local c = (hv or sz.mine) and T.accent or T.dim
            if open then
                shape(path_poly({ { ix, cy - 3 * sc }, { ix + 10 * sc, cy - 3 * sc }, { ix + 5 * sc, cy + 3 * sc } }), c, 0)
            else
                shape(path_poly({ { ix + 2 * sc, cy - 5 * sc }, { ix + 2 * sc, cy + 5 * sc }, { ix + 8 * sc, cy } }), c, 0)
            end
            text(x + pad + 30 * sc, cy, trunc(sz.name, maxch), 15 * sc, (hv or sz.mine) and T.accent or T.text, 4, 0, true)
            local dn = 0
            for _, it in ipairs(P.items) do
                local e = it.season == rw.head and it.key and st.seen[it.key]
                if type(e) == "table" and e.done then dn = dn + 1 end
            end
            text(r.x + r.w - 16 * sc, cy, dn .. " / " .. sz.count, 13 * sc, T.dim, 6)
            button(id, r, function() P.open[sz.name] = not P.open[sz.name] end)
            goto continue
        end
        local idx = rw.idx
        local it = P.items[idx]
        local id = "f:pl" .. idx
        local hv = st.hover == id and not drag
        local saved_af = AF
        if drag and drag.from == idx then AF = a * 0.3 end         -- the row being dragged stays as a ghost
        local cur = (idx == P.cur)
        if hv then shape(path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 215)
        elseif cur then shape(path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 234) end
        if hv and not cur and live and it.key and not drag then     -- hover thumbnail after a short wait
            if PL.hov_id ~= id then PL.hov_id, PL.hov_t = id, now end
            if now - PL.hov_t > 0.35 then PL.want = { it = it, r = r, edge = x + w, g = g } end
        end
        local cy = r.y + r.h / 2
        if cur then
            local ix = x + pad + 3 * sc
            shape(path_poly({ { ix, cy - 6 * sc }, { ix, cy + 6 * sc }, { ix + 10 * sc, cy } }), T.accent, 0)
        else
            text(x + pad + 8 * sc, cy, tostring(it.num or idx), 13 * sc, T.dim, 5)
        end
        local sn = it.key and st.seen[it.key] or nil
        if type(sn) ~= "table" then sn = nil end
        local done = (not cur) and sn and sn.done
        local part = (not cur) and sn and not done and (sn.p or 0) >= 30 and (sn.d or 0) > 0
        text(x + pad + 30 * sc, cy, trunc(it.name, maxch), 16 * sc,
             (cur or hv) and T.accent or (done and T.dim or T.text), 4, 0, cur)
        local mx = r.x + r.w - 16 * sc                               -- right edge for the mark
        if done then                                                 -- watched: check mark
            local c, t = T.accent, 1.3 * sc
            shape(path_poly({ { mx - 14 * sc, cy - 1 * sc }, { mx - 14 * sc + t, cy - 1 * sc - t },
                              { mx - 9 * sc, cy + 3 * sc }, { mx - 9 * sc, cy + 3 * sc + 2 * t } }), c, 40)
            shape(path_poly({ { mx - 9 * sc, cy + 3 * sc }, { mx, cy - 6 * sc }, { mx + t, cy - 6 * sc + t },
                              { mx - 9 * sc, cy + 3 * sc + 2 * t } }), c, 40)
        elseif part then                                             -- started: percent + thin bar
            local f = clamp(sn.p / sn.d, 0, 1)
            text(mx, cy, math.floor(f * 100 + 0.5) .. "%", 13 * sc, T.dim, 6)
            local bx, bw = x + pad + 30 * sc, r.w - 30 * sc - 92 * sc
            shape(path_rect(bx, r.y + r.h - 7 * sc, bw, 2 * sc), T.accent, 205)
            shape(path_rect(bx, r.y + r.h - 7 * sc, math.max(1, bw * f), 2 * sc), T.accent, 60)
        else                                                         -- not started / playing: length
            local d = cur and mp.get_property_number("duration") or (sn and sn.d)
            if d and d > 0 then
                text(mx, cy, fmt_time(d), 13 * sc, cur and T.accent or T.dim, 6)
            end
        end
        button(id, r, function()
            PL.play(idx)
        end)
        AF = saved_af
        ::continue::
    end
    if drag and drag.slot then                                   -- drop line + the row under the mouse
        local ly = ly0 + (drag.rslot - P.scroll) * rh - 1 * sc
        if ly >= ly0 - 2 * sc and ly <= ly0 + vis * rh then
            shape(path_rect(x + pad, ly - 1 * sc, w - 2 * pad, 2 * sc), T.accent, 0)
            shape(path_circle(x + pad, ly, 3.5 * sc), T.accent, 0)
        end
        local it = P.items[drag.from]
        if it then
            local gy = clamp(st.mouse_y - rh / 2, ly0 - rh / 2, ly0 + vis * rh - rh / 2)
            shape(path_rrect(x + 8 * sc, gy, w - 16 * sc, rh - 2 * sc, 10 * sc), T.bg, 0x08,
                  { w = 1.4 * sc, color = T.accent, alpha = 40 })
            text(x + pad + 30 * sc, gy + rh / 2 - 1 * sc, trunc(it.name, maxch), 16 * sc, T.accent, 4, 0, true)
        end
    end
    -- more above / below
    local ax = x + w - 24 * sc
    if P.scroll > 0 then
        shape(path_poly({ { ax - 5 * sc, ly0 - 1 * sc }, { ax + 5 * sc, ly0 - 1 * sc }, { ax, ly0 - 7 * sc } }), T.dim, 0)
    end
    if P.scroll + vis < nr then
        local by = y + h - 9 * sc
        shape(path_poly({ { ax - 5 * sc, by - 6 * sc }, { ax + 5 * sc, by - 6 * sc }, { ax, by } }), T.dim, 0)
    end
    if PL.want and PL.th_rect then                               -- frame around the thumbnail
        local tr = PL.th_rect
        shape(path_rrect(tr.x - 4 * sc, tr.y - 4 * sc, tr.w + 8 * sc, tr.h + 8 * sc, 10 * sc), T.bg, 0x10, outline_style(sc))
    end
    AF = nil
end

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

-- what the floating skip button should do right now (nil = hidden)
-- Skip is offered only inside an "Opening" / "Intro" chapter (no guessing)
local function skip_info()
    if st.skip_secs <= 0 or st.skip_done then return nil end
    local dur = mp.get_property_number("duration")
    local pos = mp.get_property_number("time-pos") or st.last_pos   -- time-pos blinks nil during seeks
    if not dur or not pos then return nil end
    local oc = intro_chapter(pos, dur)
    if oc then return { label = "Skip " .. oc.label, abs = oc.finish } end
    return nil
end

local TIP_TEXT = {
    tb_close = "Close", tb_min = "Minimize", tb_pin = "Always on top", volnum = "Click to type the volume",
    prev = "Previous episode", next = "Next episode", back = "Back 10 seconds", fwd = "Forward 10 seconds",
    more = "Tools", list = "Playlist", speed = "Playback speed", audio = "Audio tracks", sub = "Subtitles",
    time = "Click: elapsed / time left", vol = "Volume (wheel to adjust)",
}

local function tip_text(id)
    if id == "tb_max" then return mp.get_property_bool("window-maximized") and "Restore" or "Maximize" end
    if id == "tb_fs" then return mp.get_property_bool("fullscreen") and "Exit fullscreen" or "Fullscreen" end
    if id == "play" then return mp.get_property_bool("pause") and "Play" or "Pause" end
    if id == "mute" then return mp.get_property_bool("mute") and "Unmute" or "Mute" end
    if id == "fs" then return mp.get_property_bool("fullscreen") and "Exit fullscreen" or "Fullscreen" end
    return TIP_TEXT[id]
end

local function layout_top(g, ease)
    local sc = g.sc
    local tbh = TOPBAR_H * sc
    local ty0 = -(1 - ease) * 12 * sc
    st.top_rect = { x = 0, y = ty0, w = g.w, h = tbh }
    local TE = {}
    local bw = 46 * sc
    local xr = g.w
    for _, id in ipairs({ "tb_close", "tb_fs", "tb_max", "tb_min", "tb_pin" }) do
        xr = xr - bw
        TE[id] = { x = xr, y = ty0, w = bw, h = tbh, cx = xr + bw / 2, cy = ty0 + tbh / 2 }
    end
    st.TE = TE
    st.title_x1 = xr
end

local function draw_topbar(g)
    local sc = g.sc
    do
        local tr = st.top_rect
        local tbh = tr.h
        shape(path_rect(0, tr.y, g.w, tbh), T.bg, BG_ALPHA)
        shape(path_rect(0, tr.y + tbh - 1 * sc, g.w, 1 * sc), T.line, 150)
        local title = mp.get_property("filename/no-ext") or mp.get_property("media-title") or ""
        local maxc = math.max(8, math.floor((st.title_x1 - 40 * sc) / (9.5 * sc)))
        text(18 * sc, tr.y + tbh / 2, trunc(title, maxc), 16 * sc, T.text, 4, 0, true)
        local cy = tr.y + tbh / 2
        for id, r in pairs(st.TE) do
            local h = st.hover == id or st.pressed == id
            if h then
                if id == "tb_close" then
                    shape(path_rect(r.x, r.y, r.w, r.h), "2311E8", st.pressed == id and 40 or 0)
                else
                    shape(path_rect(r.x, r.y, r.w, r.h), T.accent, st.pressed == id and 205 or 225)
                end
            end
            local c = h and (id == "tb_close" and "FFFFFF" or T.accent) or T.text
            local cx = r.cx
            if id == "tb_close" then
                local d, t = 6 * sc, 1.6 * sc
                shape(path_poly({ { cx - d, cy - d + t }, { cx - d + t, cy - d }, { cx + d, cy + d - t }, { cx + d - t, cy + d } }), c, 0)
                shape(path_poly({ { cx + d - t, cy - d }, { cx + d, cy - d + t }, { cx - d + t, cy + d }, { cx - d, cy + d - t } }), c, 0)
            elseif id == "tb_min" then
                shape(path_rect(cx - 6 * sc, cy, 12 * sc, 1.6 * sc), c, 0)
            elseif id == "tb_max" then
                local t = 1.5 * sc
                local function box(x0, y0, sz)
                    shape(path_rect(x0, y0, sz, t), c, 0)
                    shape(path_rect(x0, y0 + sz - t, sz, t), c, 0)
                    shape(path_rect(x0, y0, t, sz), c, 0)
                    shape(path_rect(x0 + sz - t, y0, t, sz), c, 0)
                end
                if mp.get_property_bool("window-maximized") then
                    box(cx - 3 * sc, cy - 7 * sc, 9 * sc)                 -- restore: two boxes
                    shape(path_rect(cx - 7 * sc, cy - 3 * sc, 9 * sc, 9 * sc), T.bg, BG_ALPHA)
                    box(cx - 7 * sc, cy - 3 * sc, 9 * sc)
                else
                    box(cx - 6 * sc, cy - 6 * sc, 12 * sc)
                end
            elseif id == "tb_fs" then
                local sz, l, t = 13 * sc, 4.5 * sc, 1.6 * sc
                local x0, y0 = cx - sz / 2, cy - sz / 2
                shape(path_rect(x0, y0, l, t), c, 0);                   shape(path_rect(x0, y0, t, l), c, 0)
                shape(path_rect(x0 + sz - l, y0, l, t), c, 0);          shape(path_rect(x0 + sz - t, y0, t, l), c, 0)
                shape(path_rect(x0, y0 + sz - t, l, t), c, 0);          shape(path_rect(x0, y0 + sz - l, t, l), c, 0)
                shape(path_rect(x0 + sz - l, y0 + sz - t, l, t), c, 0); shape(path_rect(x0 + sz - t, y0 + sz - l, t, l), c, 0)
            elseif id == "tb_pin" then
                local on = mp.get_property_bool("ontop")
                local pc = on and T.accent or c
                shape(path_rrect(cx - 4 * sc, cy - 8 * sc, 8 * sc, 6 * sc, 1.5 * sc), pc, 0)
                shape(path_poly({ { cx - 7 * sc, cy - 2 * sc }, { cx + 7 * sc, cy - 2 * sc },
                                  { cx + 3 * sc, cy + 2 * sc }, { cx - 3 * sc, cy + 2 * sc } }), pc, 0)
                shape(path_rect(cx - 0.8 * sc, cy + 2 * sc, 1.6 * sc, 7 * sc), pc, 0)
                if on then shape(path_circle(cx, cy + 12 * sc, 1.6 * sc), T.accent, 0) end
            end
        end
    end
end

local function render()
    local now = mp.get_time()
    local dt = now - last_render
    last_render = now

    if ticker then
        local animating = st.drag ~= nil or (st.fade > 0.001 and st.fade < 0.999)
            or (st.layer_t0 ~= nil and now - st.layer_t0 < 0.3)
            or (st.pl ~= nil and now - st.pl.t0 < PL.ANIM + 0.05)
            or (st.skip_a > 0.001 and st.skip_a < 0.999)
            or (st.up_a > 0.001 and st.up_a < 0.999)
            or (st.toast ~= nil and now < st.toast.t1)
            or (st.vol_hud ~= nil and now < st.vol_hud.t1)
            or st.resume_card ~= nil
        if animating then
            ticker.timeout = 1 / 60
        elseif st.idle then
            ticker.timeout = (now - st.last_activity < 1.0) and (1 / 30) or (1 / 8)
        elseif st.fade >= 0.999 or st.up_rect ~= nil or st.stats_on then
            ticker.timeout = 1 / 30
        elseif st.mini_mode == "always" or (st.mini_mode == "windowed" and not mp.get_property_bool("fullscreen")) then
            ticker.timeout = 0.25
        else
            ticker.timeout = 0.5
        end
    end

    st.fhits, st.fcards = st.fhits_new, st.fcards_new
    st.fhits_new, st.fcards_new = {}, {}

    local g = geometry()
    if not g then
        st.fade = 0
        st.skip_rect = nil
        if overlay_on then overlay:remove(); overlay_on = false end
        return
    end
    local sc = g.sc

    -- ================= idle start screen (no file) =================
    if mp.get_property_bool("idle-active") then
        st.idle = true
        st.fade = 1
        st.skip_rect, st.up_rect, st.up_play_r, st.up_cancel_r = nil, nil, nil, nil
        st.geo = g
        st.E = {}
        layout_top(g, 1)
        st.hover = nil
        local fh = st.mouse_in and fhit_at(st.mouse_x, st.mouse_y) or nil
        if fh then st.hover = fh.id elseif over_top() then st.hover = top_hit() or "top" end
        ev = {}
        AF = nil
        draw_topbar(g)

        local function card(r) st.fcards_new[#st.fcards_new + 1] = r end
        local function fbutton(id, r, run) st.fhits_new[#st.fhits_new + 1] = { id = id, r = r, run = run } end

        local recent = {}
        for _, rr in ipairs(st.recent or {}) do
            if type(rr) == "table" and rr.path and #recent < 6 then recent[#recent + 1] = rr end
        end
        local rw, rh, rg = 620 * sc, 50 * sc, 8 * sc
        local block_h = 150 * sc + (#recent > 0 and (40 * sc + #recent * (rh + rg)) or 0)
        local y0 = math.max(TOPBAR_H * sc + 30 * sc, (g.h - block_h) / 2)
        local cxm = g.w / 2
        text(cxm, y0 + 20 * sc, "Drop a video here", 30 * sc, T.text, 5, 0, true)
        text(cxm, y0 + 58 * sc, "or right-click for the menu", 16 * sc, T.dim, 5)
        local ob = { x = cxm - 90 * sc, y = y0 + 84 * sc, w = 180 * sc, h = 44 * sc }
        local oh = st.hover == "f:open"
        shape(path_rrect(ob.x, ob.y, ob.w, ob.h, ob.h / 2), T.accent, oh and 0 or 40)
        text(cxm, ob.y + ob.h / 2, "Open file...", 18 * sc, T.bg, 5, 0, true)
        fbutton("f:open", ob, open_file_dialog)
        card(ob)
        if #recent > 0 then
            local ly = y0 + 150 * sc
            text(cxm - rw / 2, ly + 12 * sc, "Continue watching", 15 * sc, T.dim, 4, 0, true)
            for i, rr in ipairs(recent) do
                local r = { x = cxm - rw / 2, y = ly + 34 * sc + (i - 1) * (rh + rg), w = rw, h = rh }
                local id = "f:recent" .. i
                local hv = st.hover == id
                shape(path_rrect(r.x, r.y, r.w, r.h, 12 * sc), T.bg, hv and 0x10 or BG_ALPHA, outline_style(sc))
                text(r.x + 18 * sc, r.y + r.h / 2 - 2 * sc, trunc(rr.title or "?", 50), 17 * sc,
                     hv and T.accent or T.text, 4, 0, true)
                local info = rr.done and "watched" or (fmt_time(rr.pos) .. " / " .. fmt_time(rr.dur))
                text(r.x + r.w - 18 * sc, r.y + r.h / 2 - 2 * sc, info, 15 * sc, T.dim, 6)
                local f = rr.done and 1 or clamp((rr.pos or 0) / math.max(1, rr.dur or 1), 0, 1)
                shape(path_rect(r.x + 18 * sc, r.y + r.h - 8 * sc, (r.w - 36 * sc), 2 * sc), T.accent, 200)
                shape(path_rect(r.x + 18 * sc, r.y + r.h - 8 * sc, math.max(1, (r.w - 36 * sc) * f), 2 * sc), T.accent, 0)
                fbutton(id, r, function()
                    st.resume = { path = rr.path, pos = rr.done and 0 or rr.pos }
                    mp.commandv("loadfile", rr.path, "replace")
                end)
                card(r)
            end
        end
        PL.want = nil
        PL.thumb_sync()                                  -- no drawer on the start screen
        if st.layer then draw_layer(g, {}) end
        if st.toast and now < st.toast.t1 then
            local note = st.toast.text
            AF = clamp(math.min(now - st.toast.t0, st.toast.t1 - now) / 0.25, 0, 1)
            local nw, nh = #note * 10.5 * sc + 44 * sc, 40 * sc
            local ny = (TOPBAR_H + 20) * sc
            shape(path_rrect((g.w - nw) / 2, ny, nw, nh, nh / 2), T.bg, 0x30, outline_style(sc))
            text(g.w / 2, ny + nh / 2, note, 19 * sc, T.accent, 5, 0, true)
            AF = nil
        end
        -- block window dragging over the cards and open menus
        do
            local x0, y0b, x1, y1 = nil, nil, nil, nil
            local function grow(r)
                if not r then return end
                x0 = x0 and math.min(x0, r.x) or r.x
                y0b = y0b and math.min(y0b, r.y) or r.y
                x1 = x1 and math.max(x1, r.x + r.w) or (r.x + r.w)
                y1 = y1 and math.max(y1, r.y + r.h) or (r.y + r.h)
            end
            for _, r in ipairs(st.fcards_new) do grow(r) end
            if st.layer then grow(st.layer.rect) end
            local key = x0 and string.format("%d,%d,%d,%d", x0, y0b, x1, y1) or "none"
            if key ~= st.area_key then
                st.area_key = key
                if x0 then
                    mp.set_mouse_area(math.floor(x0), math.floor(y0b), math.ceil(x1), math.ceil(y1), "pill-area")
                else
                    mp.set_mouse_area(0, 0, 0, 0, "pill-area")
                end
            end
        end
        overlay.res_x, overlay.res_y = g.w, g.h
        overlay.data = table.concat(ev, "\n")
        overlay:update()
        overlay_on = true
        return
    end
    st.idle = false

    -- visibility + animation
    local over_pl = st.pl_rect ~= nil and st.mouse_in and point_in(st.pl_rect, st.mouse_x, st.mouse_y)
    local show = (now - st.last_activity < HIDE_AFTER) or over_pill() or over_layer() or over_pl
        or st.drag ~= nil or st.layer ~= nil or over_skip() or over_top()
    local step = dt / FADE_TIME
    if show then st.fade = math.min(1, st.fade + step) else st.fade = math.max(0, st.fade - step) end
    local ease = st.fade * st.fade * (3 - 2 * st.fade)
    g.py = g.py + (1 - ease) * 18 * sc          -- slide up while fading in
    st.geo = g
    local E = layout(g)
    st.E = E
    layout_top(g, ease)

    -- skip button fade
    local sk_i = skip_info()
    if sk_i then st.skip_info = sk_i end
    local sk_target = (sk_i and show) and 1 or 0      -- only together with the controls
    local sstep = dt / FADE_TIME
    if sk_target > st.skip_a then st.skip_a = math.min(1, st.skip_a + sstep)
    else st.skip_a = math.max(0, st.skip_a - sstep) end
    if st.skip_a > 0.001 and st.skip_info then
        local bw, bh = math.max(168, #st.skip_info.label * 10.5 + 84) * sc, 46 * sc
        st.skip_rect = { x = g.w - 48 * sc - bw, y = g.base_py + g.ph / 2 - bh / 2, w = bw, h = bh }
    else
        st.skip_rect = nil
    end

    -- hover
    st.hover = nil
    local fh = st.mouse_in and fhit_at(st.mouse_x, st.mouse_y) or nil
    if fh then
        st.hover = fh.id
    elseif over_skip() then
        st.hover = "skip"
    elseif over_up() then
        st.hover = up_btn_at(st.mouse_x, st.mouse_y) or "up"
    elseif over_top() then
        st.hover = top_hit() or "top"
    elseif over_pill() and not over_layer() then
        for id, r in pairs(E) do
            if point_in(r, st.mouse_x, st.mouse_y) then st.hover = id break end
        end
    end
    if st.hover ~= st.hover_prev then
        st.hover_prev = st.hover
        st.hover_t = now
    end
    do
        local lock = st.drag ~= nil or over_pill() or over_layer() or over_skip() or over_up()
        if st.wd_orig ~= "no" and lock ~= st.wd_locked then
            st.wd_locked = lock
            mp.set_property("window-dragging", lock and "no" or (st.wd_orig or "yes"))
        end
    end
    local function hot(id) return st.hover == id or st.pressed == id end
    local function hl(id)
        if hot(id) then
            local r = E[id]
            shape(path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, st.pressed == id and 214 or 230)
        end
    end
    local function col(id) return hot(id) and T.accent or T.text end

    ev = {}
    AF = nil
    st.thumb_frame = false

    local dur = mp.get_property_number("duration")
    local pos = mp.get_property_number("time-pos")
    local frac = 0
    if dur and dur > 0 and pos then frac = clamp(pos / dur, 0, 1) end
    if pos and st.pre_seek_pos == nil then st.last_pos = pos end

    -- what the bar shows: the mouse while dragging, then the mouse position until the
    -- video catches up (no jump back), otherwise the real playback position
    local target = frac
    if st.drag == "seek" and st.drag_frac then
        target = st.drag_frac
    elseif st.hold_until then
        if st.drag_frac and now < st.hold_until and math.abs(frac - st.drag_frac) > 0.004 then
            target = st.drag_frac
        else
            st.hold_until = nil
        end
    end
    if st.drag == "seek" then
        st.disp_seek = target
    else
        local k = math.min(1, dt * 22)
        st.disp_seek = st.disp_seek + (target - st.disp_seek) * k
        if math.abs(target - st.disp_seek) < 0.0003 then st.disp_seek = target end
    end
    local dfrac = st.disp_seek

    -- ---------- playlist drawer (under the pill and panels) ----------
    PL.draw(g, now)
    PL.thumb_sync()

    if st.fade > 0.001 then
        -- ---------- title + mode badge ----------
        draw_topbar(g)

        do
            local nk = neural_kind()
            local mode = (current_mode() == "anime") and "ANIME" or "LIVE"
            local label = mode .. "  |  Upscale " .. (nk and "ON" or "OFF")
            local bw2 = #label * 9.6 * sc + 26 * sc
            local by0 = st.top_rect.y + st.top_rect.h + 12 * sc
            local bx0 = st.pl_edge and math.max(18 * sc, st.pl_edge + 14 * sc) or 18 * sc   -- beside the playlist
            shape(path_rrect(bx0, by0, bw2, 28 * sc, 14 * sc), T.bg, BG_ALPHA, outline_style(sc))
            text(bx0 + bw2 / 2, by0 + 14 * sc, label, 14 * sc, nk and T.accent or T.dim, 5, 0, true)
        end

        -- ---------- pill background ----------
        shape(path_rrect(g.px, g.py, g.pw, g.ph, 36 * sc), T.bg, BG_ALPHA, outline_style(sc))

        -- ---------- seek bar ----------
        local seek_hot = (st.hover == "seek") or st.drag == "seek"
        local bh = (seek_hot and 6 or 4) * sc
        local bw = g.sx1 - g.sx0
        shape(path_rrect(g.sx0, g.rowy1 - bh / 2, bw, bh, bh / 2), T.accent, 200)
        if dfrac > 0.0005 then
            shape(path_rrect(g.sx0, g.rowy1 - bh / 2, math.max(bh, bw * dfrac), bh, bh / 2), T.accent, 0)
        end
        if dur and dur > 0 then
            for _, c in ipairs(st.chapters or {}) do
                if c.time > 1 and c.time < dur - 1 then
                    local cx = g.sx0 + bw * (c.time / dur)
                    shape(path_rect(cx - 1.2 * sc, g.rowy1 - bh / 2 - 2 * sc, 2.4 * sc, bh + 4 * sc), T.bg, 30)
                end
            end
        end
        do
            local a_t, b_t = ab_state()
            if dur and dur > 0 and a_t then
                local xa = g.sx0 + bw * clamp(a_t / dur, 0, 1)
                if b_t then
                    local xb = g.sx0 + bw * clamp(b_t / dur, 0, 1)
                    shape(path_rect(xa, g.rowy1 - bh / 2 - 1 * sc, math.max(1, xb - xa), bh + 2 * sc), T.accent, 110)
                    shape(path_rect(xb - 1.2 * sc, g.rowy1 - 9 * sc, 2.4 * sc, 18 * sc), T.accent, 0)
                    text(xb, g.rowy1 - 16 * sc, "B", 11 * sc, T.accent, 5, 0, true)
                end
                shape(path_rect(xa - 1.2 * sc, g.rowy1 - 9 * sc, 2.4 * sc, 18 * sc), T.accent, 0)
                text(xa, g.rowy1 - 16 * sc, "A", 11 * sc, T.accent, 5, 0, true)
            end
        end
        do
            local k = bm_key()
            local list = k and st.bm[k]
            if list and dur and dur > 0 then
                for _, t in ipairs(list) do
                    local bx = g.sx0 + bw * clamp(t / dur, 0, 1)
                    shape(path_circle(bx, g.rowy1 - 9 * sc, 2.6 * sc), T.accent, 0)
                end
            end
        end
        if seek_hot and dur then
            shape(path_circle(g.sx0 + bw * dfrac, g.rowy1, 7 * sc), T.accent, 0)
        end

        -- ---------- time ----------
        local ttxt = time_text()
        hl("time")
        text(E.time.x + E.time.w / 2, E.time.y + E.time.h / 2, ttxt, 21 * sc, col("time"), 5)

        -- ---------- centre buttons ----------
        local y = g.rowy2
        local paused = mp.get_property_bool("pause")

        hl("prev")
        do
            local r = E.prev; local c = col("prev"); local s = 9 * sc
            shape(path_rect(r.cx - s - 2 * sc, y - s, 3 * sc, 2 * s), c, 0)
            shape(path_poly({ { r.cx + s, y - s }, { r.cx + s, y + s }, { r.cx - s + 5 * sc, y } }), c, 0)
        end

        if E.back then
            hl("back")
            text(E.back.cx, y, "-10", 19 * sc, col("back"), 5)
        end

        hl("play")
        do
            local r = E.play; local c = col("play"); local s = 12 * sc
            if paused then
                shape(path_poly({ { r.cx - 8 * sc, y - s }, { r.cx - 8 * sc, y + s }, { r.cx + 12 * sc, y } }), c, 0)
            else
                shape(path_rrect(r.cx - 9 * sc, y - s, 7 * sc, 2 * s, 1.5 * sc), c, 0)
                shape(path_rrect(r.cx + 2 * sc, y - s, 7 * sc, 2 * s, 1.5 * sc), c, 0)
            end
        end

        if E.fwd then
            hl("fwd")
            text(E.fwd.cx, y, "+10", 19 * sc, col("fwd"), 5)
        end

        hl("next")
        do
            local r = E.next; local c = col("next"); local s = 9 * sc
            shape(path_poly({ { r.cx - s, y - s }, { r.cx - s, y + s }, { r.cx + s - 5 * sc, y } }), c, 0)
            shape(path_rect(r.cx + s - 1 * sc, y - s, 3 * sc, 2 * s), c, 0)
        end

        -- ---------- right cluster ----------
        hl("fs")
        do
            local r = E.fs; local c = col("fs")
            local sz, l, t = 18 * sc, 6 * sc, 2 * sc
            local x0, y0 = r.cx - sz / 2, y - sz / 2
            shape(path_rect(x0, y0, l, t), c, 0);                   shape(path_rect(x0, y0, t, l), c, 0)
            shape(path_rect(x0 + sz - l, y0, l, t), c, 0);          shape(path_rect(x0 + sz - t, y0, t, l), c, 0)
            shape(path_rect(x0, y0 + sz - t, l, t), c, 0);          shape(path_rect(x0, y0 + sz - l, t, l), c, 0)
            shape(path_rect(x0 + sz - l, y0 + sz - t, l, t), c, 0); shape(path_rect(x0 + sz - t, y0 + sz - l, t, l), c, 0)
        end

        hl("more")
        do
            local r = E.more
            local c = (hot("more") or (st.layer and st.layer.kind ~= "list")) and T.accent or T.text
            for i = -1, 1 do shape(path_circle(r.cx + i * 7 * sc, y, 2.3 * sc), c, 0) end
        end

        hl("list")
        do
            local r = E.list
            local c = (hot("list") or (st.pl and not st.pl.closing)) and T.accent or T.text
            for i = -1, 1 do
                local yy = y + i * 6 * sc
                shape(path_circle(r.cx - 7 * sc, yy, 1.7 * sc), c, 0)
                shape(path_rect(r.cx - 3 * sc, yy - 1 * sc, 12 * sc, 2 * sc), c, 0)
            end
        end

        hl("speed")
        do
            local spd = mp.get_property_number("speed") or 1
            local c = (hot("speed") or math.abs(spd - 1) > 0.001) and T.accent or T.text
            text(E.speed.cx, y, fmt_speed(spd), 17 * sc, c, 5)
        end

        local sub_on = false
        for _, t in ipairs(st.tracks or {}) do
            if t.type == "sub" and t.selected then sub_on = true end
        end
        hl("audio")
        text(E.audio.cx, y, "AUDIO", 15 * sc, hot("audio") and T.accent or T.text, 5, 0, true)
        hl("sub")
        text(E.sub.cx, y, "SUB", 15 * sc, (hot("sub") or sub_on) and T.accent or T.dim, 5, 0, true)

        -- volume slider
        local vol = mp.get_property_number("volume") or 0
        local muted = mp.get_property_bool("mute")
        local vf = clamp(vol / VOL_MAX, 0, 1)
        local vtarget = muted and 0 or vf
        st.disp_vol = (st.drag == "vol") and vtarget or (st.disp_vol + (vtarget - st.disp_vol) * math.min(1, dt * 30))
        if math.abs(vtarget - st.disp_vol) < 0.002 then st.disp_vol = vtarget end
        local dvf = st.disp_vol
        local vw = g.vx1 - g.vx0
        local vhot = (st.hover == "vol") or st.drag == "vol"
        local vh = (vhot and 5 or 4) * sc
        shape(path_rrect(g.vx0, y - vh / 2, vw, vh, vh / 2), T.accent, 200)
        if dvf > 0.001 then
            shape(path_rrect(g.vx0, y - vh / 2, math.max(vh, vw * dvf), vh, vh / 2), T.accent, 0)
        end
        if VOL_MAX > 100 then
            shape(path_rect(g.vx0 + vw * (100 / VOL_MAX) - 0.8 * sc, y - 5 * sc, 1.6 * sc, 10 * sc), T.dim, 60)
        end
        if vhot then
            shape(path_circle(g.vx0 + vw * dvf, y, 6 * sc), T.accent, 0)
        end

        -- volume number (click to type)
        do
            local r = E.volnum
            if st.edit and st.edit.prop == "volume" then
                shape(path_rrect(r.x, r.y, r.w, r.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
                local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
                text(r.cx, y, st.edit.buf .. caret, 15 * sc, T.accent, 5, 0, true)
            else
                shape(path_rrect(r.x, r.y, r.w, r.h, 8 * sc), T.accent, hot("volnum") and 218 or 240)
                text(r.cx, y, string.format("%d", math.floor(vol + 0.5)), 15 * sc,
                     muted and T.dim or (vol > 100 and T.accent or T.text), 5, 0, hot("volnum"))
            end
        end

        hl("mute")
        do
            local r = E.mute; local c = muted and T.dim or col("mute")
            local cx = r.cx - 3 * sc
            shape(path_poly({
                { cx - 9 * sc, y - 3.5 * sc }, { cx - 5 * sc, y - 3.5 * sc }, { cx + 1 * sc, y - 8 * sc },
                { cx + 1 * sc, y + 8 * sc }, { cx - 5 * sc, y + 3.5 * sc }, { cx - 9 * sc, y + 3.5 * sc } }), c, 0)
            if muted then
                shape(path_poly({
                    { cx + 4 * sc, y - 6 * sc }, { cx + 6 * sc, y - 6 * sc },
                    { cx + 13 * sc, y + 6 * sc }, { cx + 11 * sc, y + 6 * sc } }), c, 0)
            else
                local function wave(x0, hh, bulge, th)
                    shape(string.format(
                        "m %.1f %.1f b %.1f %.1f %.1f %.1f %.1f %.1f l %.1f %.1f b %.1f %.1f %.1f %.1f %.1f %.1f",
                        x0, y - hh,
                        x0 + bulge, y - hh * 0.9, x0 + bulge, y + hh * 0.9, x0, y + hh,
                        x0, y + hh - th,
                        x0 + bulge - th, y + hh * 0.9 - th * 0.5, x0 + bulge - th, y - hh * 0.9 + th * 0.5, x0, y - hh + th), c, 0)
                end
                wave(cx + 4 * sc, 4.5 * sc, 4 * sc, 1.6 * sc)
                if vol > 50 then wave(cx + 7.5 * sc, 7.5 * sc, 5 * sc, 1.6 * sc) end
            end
        end

        -- ---------- seek tooltip (with chapter name) ----------
        if seek_hot and dur and dur > 0 then
            local f = clamp((st.mouse_x - g.sx0) / bw, 0, 1)
            local ht = f * dur
            local ch = chapter_at(ht)
            local ctitle = (ch and ch.title and ch.title ~= "") and trunc(esc(ch.title), 34) or nil
            local tw = 72 * sc
            if ctitle then tw = math.max(tw, #ctitle * 8.8 * sc + 28 * sc) end
            local th = ctitle and 46 * sc or 26 * sc
            local tx = clamp(st.mouse_x, g.sx0 + tw / 2, g.sx1 - tw / 2)
            local ty = g.rowy1 - 22 * sc - th / 2
            local ti = st.thumb_info
            if ti and ti.available ~= false and not ti.disabled and (tonumber(ti.width) or 0) > 0
               and not st.layer and st.fade > 0.9 and st.drag ~= "seek" then
                local iw, ih = tonumber(ti.width), tonumber(ti.height) or 0
                local bx = math.floor(clamp(st.mouse_x - iw / 2, 8 * sc, g.w - iw - 8 * sc))
                local by = math.floor(ty - th / 2 - 10 * sc - ih)
                shape(path_rrect(bx - 4 * sc, by - 4 * sc, iw + 8 * sc, ih + 8 * sc, 10 * sc), T.bg, 0x10,
                    outline_style(sc))
                local key = string.format("%.1f|%d|%d", ht, bx, by)
                if key ~= st.thumb_key then
                    st.thumb_key = key
                    mp.commandv("script-message-to", "thumbfast", "thumb", tostring(ht), tostring(bx), tostring(by))
                end
                st.thumb_shown = true
                st.thumb_frame = true
            end
            shape(path_rrect(tx - tw / 2, ty - th / 2, tw, th, 10 * sc), T.bg, 20, outline_style(sc))
            if ctitle then
                text(tx, ty - 9 * sc, ctitle, 15 * sc, T.dim, 5)
                text(tx, ty + 10 * sc, fmt_time(ht), 17 * sc, T.accent, 5, 0, true)
            else
                text(tx, ty, fmt_time(ht), 17 * sc, T.accent, 5, 0, true)
            end
        end

        -- ---------- button tooltip (after hovering 0.5 s) ----------
        if st.hover and st.hover ~= "seek" and st.hover ~= "skip" and st.drag == nil
           and not st.layer and (now - st.hover_t) > 0.5 and E[st.hover] then
            local tip = tip_text(st.hover)
            if tip then
                local r = E[st.hover]
                local tw = #tip * 8.8 * sc + 28 * sc
                local th = 28 * sc
                local tx = clamp(r.cx, g.px + tw / 2, g.px + g.pw - tw / 2)
                local ty = g.py - 26 * sc
                shape(path_rrect(tx - tw / 2, ty - th / 2, tw, th, 10 * sc), T.bg, 20, outline_style(sc))
                text(tx, ty, tip, 15 * sc, T.text, 5)
            end
        end

        if st.hover and st.TE and st.TE[st.hover] and not st.layer and (now - st.hover_t) > 0.5 then
            local tip = tip_text(st.hover)
            if tip then
                local r = st.TE[st.hover]
                local tw = #tip * 8.8 * sc + 28 * sc
                local th = 28 * sc
                local tx = clamp(r.cx, tw / 2 + 6 * sc, g.w - tw / 2 - 6 * sc)
                local ty = r.y + r.h + 22 * sc
                shape(path_rrect(tx - tw / 2, ty - th / 2, tw, th, 10 * sc), T.bg, 20, outline_style(sc))
                text(tx, ty, tip, 15 * sc, T.text, 5)
            end
        end

        -- ---------- layer (popup / panel) ----------
        if st.layer then
            draw_layer(g, E)
        end
    end

    -- ---------- mini progress line (only while the pill is hidden) ----------
    local mini_ok = (st.mini_mode == "always")
        or (st.mini_mode == "windowed" and not mp.get_property_bool("fullscreen"))
    if mini_ok and st.fade < 0.999 and dur and dur > 0 then
        AF = 1 - st.fade
        local bw3 = g.w
        shape(path_rect(0, g.h - 3 * sc, bw3, 3 * sc), "FFFFFF", 150)
        shape(path_rect(0, g.h - 3 * sc, math.max(1, bw3 * dfrac), 3 * sc), T.accent, 0)
        AF = nil
    end

    -- ---------- skip button ----------
    if st.skip_rect then
        AF = st.skip_a
        local r = st.skip_rect
        local hovr = (st.hover == "skip")
        shape(path_rrect(r.x, r.y, r.w, r.h, r.h / 2), T.bg, hovr and 0x10 or BG_ALPHA,
            { w = 1.8 * sc, color = T.accent, alpha = hovr and 0 or 70 })
        local ix = r.x + 30 * sc
        shape(path_poly({ { ix, r.y + r.h / 2 - 7 * sc }, { ix, r.y + r.h / 2 + 7 * sc }, { ix + 11 * sc, r.y + r.h / 2 } }), T.accent, 0)
        shape(path_poly({ { ix + 10 * sc, r.y + r.h / 2 - 7 * sc }, { ix + 10 * sc, r.y + r.h / 2 + 7 * sc }, { ix + 21 * sc, r.y + r.h / 2 } }), T.accent, 0)
        text(r.x + 60 * sc, r.y + r.h / 2, st.skip_info.label, 20 * sc, hovr and T.accent or T.text, 4, 0, true)
        AF = nil
    end

    -- ---------- Resume card ----------
    if st.resume_card then
        local rc = st.resume_card
        local left = rc.until_t - now
        if left <= 0 then
            st.resume_card = nil
        else
            AF = clamp(math.min(now - rc.t0, left) / 0.25, 0, 1)
            local cw, ch = 470 * sc, 58 * sc
            local cx0 = (g.w - cw) / 2
            local cy0 = g.base_py - 18 * sc - ch
            local r = { x = cx0, y = cy0, w = cw, h = ch }
            st.fcards_new[#st.fcards_new + 1] = r
            shape(path_rrect(cx0, cy0, cw, ch, ch / 2), T.bg, 0x20, outline_style(sc))
            text(cx0 + 24 * sc, cy0 + ch / 2, "Resumed at " .. fmt_time(rc.pos), 17 * sc, T.text, 4, 0, true)
            local b1 = { x = cx0 + cw - 290 * sc, y = cy0 + 12 * sc, w = 120 * sc, h = 34 * sc }
            local b2 = { x = cx0 + cw - 160 * sc, y = cy0 + 12 * sc, w = 140 * sc, h = 34 * sc }
            local h1, h2b = st.hover == "f:res_start", st.hover == "f:res_cont"
            shape(path_rrect(b1.x, b1.y, b1.w, b1.h, b1.h / 2), T.accent, h1 and 200 or 228)
            text(b1.x + b1.w / 2, b1.y + b1.h / 2, "Start over", 15 * sc, h1 and T.accent or T.text, 5, 0, true)
            shape(path_rrect(b2.x, b2.y, b2.w, b2.h, b2.h / 2), T.accent, h2b and 0 or 45)
            text(b2.x + b2.w / 2, b2.y + b2.h / 2, "Continue (" .. math.ceil(left) .. ")", 15 * sc, T.bg, 5, 0, true)
            st.fhits_new[#st.fhits_new + 1] = { id = "f:res_start", r = b1, run = function()
                st.resume_card = nil
                st.quiet_seek_until = mp.get_time() + 1.5
                mp.commandv("seek", "0", "absolute+exact")
            end }
            st.fhits_new[#st.fhits_new + 1] = { id = "f:res_cont", r = b2, run = function() st.resume_card = nil end }
            AF = nil
        end
    end

    -- ---------- Up next card ----------
    local up = nil
    local sleep_eof = st.sleep and st.sleep.mode == "eof"
    if st.autonext and not sleep_eof and not st.up_cancel and not st.up_fired and st.drag == nil and dur and dur > 120 and pos then
        local a_t, b_t = ab_state()
        local lf = mp.get_property("loop-file") or "no"
        local remaining = dur - pos
        if not (a_t and b_t) and (lf == "no" or lf == "false") and remaining <= UPNEXT_SECS and remaining >= -1 then
            local n = next_episode()
            if n then up = { n = n, remaining = math.max(0, remaining) } end
        end
    end
    if up and (up.remaining <= 0.35 or mp.get_property_bool("eof-reached")) then
        upnext_fire()
        up = nil
    end
    if up then
        st.up_a = math.min(1, st.up_a + dt / 0.3)
        AF = st.up_a
        local cw, ch = 380 * sc, 112 * sc
        local cx0 = g.w - 48 * sc - cw
        local cy0 = g.base_py + g.ph - ch
        st.up_rect = { x = cx0, y = cy0, w = cw, h = ch }
        shape(path_rrect(cx0, cy0, cw, ch, 20 * sc), T.bg, 0x20, outline_style(sc))
        text(cx0 + 20 * sc, cy0 + 22 * sc, "Up next  -  playing in " .. math.ceil(up.remaining) .. " s",
             14 * sc, T.dim, 4, 0, true)
        text(cx0 + 20 * sc, cy0 + 48 * sc, trunc(up.n.name or "", 30), 19 * sc, T.text, 4, 0, true)
        local by = cy0 + ch - 46 * sc
        st.up_play_r = { x = cx0 + 20 * sc, y = by, w = 150 * sc, h = 32 * sc }
        st.up_cancel_r = { x = cx0 + 182 * sc, y = by, w = 110 * sc, h = 32 * sc }
        local pr, cr = st.up_play_r, st.up_cancel_r
        local hp, hc = st.hover == "up_play", st.hover == "up_cancel"
        shape(path_rrect(pr.x, pr.y, pr.w, pr.h, 16 * sc), T.accent, hp and 0 or 45)
        text(pr.x + pr.w / 2, pr.y + pr.h / 2, "Play now", 16 * sc, T.bg, 5, 0, true)
        shape(path_rrect(cr.x, cr.y, cr.w, cr.h, 16 * sc), T.accent, hc and 200 or 228)
        text(cr.x + cr.w / 2, cr.y + cr.h / 2, "Cancel", 16 * sc, hc and T.accent or T.text, 5, 0, true)
        local f = clamp(1 - up.remaining / UPNEXT_SECS, 0, 1)
        local bw4 = cw - 40 * sc
        shape(path_rect(cx0 + 20 * sc, cy0 + ch - 8 * sc, bw4, 2.5 * sc), T.accent, 200)
        shape(path_rect(cx0 + 20 * sc, cy0 + ch - 8 * sc, math.max(1, bw4 * f), 2.5 * sc), T.accent, 0)
        AF = nil
    else
        st.up_a = 0
        st.up_rect, st.up_play_r, st.up_cancel_r = nil, nil, nil
    end

    -- ---------- toast + hold badge ----------
    local note = nil
    local nf = 1
    if st.cmp_active then
        note = "ORIGINAL" .. (st.cmp_stay and "  (Tab to return)" or "")
    elseif st.holding then
        note = ">> " .. fmt_speed(HOLD_SPEED)
    elseif st.toast then
        if now < st.toast.t1 then
            note = st.toast.text
            nf = clamp(math.min(now - st.toast.t0, st.toast.t1 - now) / 0.25, 0, 1)
        else
            st.toast = nil
        end
    end
    if note then
        AF = nf
        local nw = #note * 10.5 * sc + 44 * sc
        local nh = 40 * sc
        local ny = (TOPBAR_H + 20) * sc
        shape(path_rrect((g.w - nw) / 2, ny, nw, nh, nh / 2), T.bg, 0x30, outline_style(sc))
        text(g.w / 2, ny + nh / 2, note, 19 * sc, T.accent, 5, 0, true)
        AF = nil
    end

    -- ---------- hide the thumbnail when not hovering the seek bar ----------
    if st.thumb_shown and not st.thumb_frame then
        st.thumb_shown, st.thumb_key = false, nil
        mp.commandv("script-message-to", "thumbfast", "clear")
    end

    -- ---------- volume HUD (top-right) ----------
    local hud = false
    if st.vol_hud then
        if now < st.vol_hud.t1 then
            hud = true
            AF = clamp(math.min(now - st.vol_hud.t0, st.vol_hud.t1 - now) / 0.2, 0, 1)
            local vol = mp.get_property_number("volume") or 0
            local muted = mp.get_property_bool("mute")
            local hw, hh = 270 * sc, 44 * sc
            local hx, hy = g.w - 44 * sc - hw, (TOPBAR_H + 16) * sc
            shape(path_rrect(hx, hy, hw, hh, hh / 2), T.bg, 0x30, outline_style(sc))
            text(hx + 22 * sc, hy + hh / 2, muted and "Muted" or "Volume", 16 * sc,
                 muted and T.dim or T.text, 4, 0, true)
            local bx0, bx1 = hx + 112 * sc, hx + hw - 72 * sc
            local b5 = 5 * sc
            shape(path_rrect(bx0, hy + hh / 2 - b5 / 2, bx1 - bx0, b5, b5 / 2), T.accent, 200)
            local f = muted and 0 or clamp(vol / VOL_MAX, 0, 1)
            if f > 0.001 then
                shape(path_rrect(bx0, hy + hh / 2 - b5 / 2, math.max(b5, (bx1 - bx0) * f), b5, b5 / 2), T.accent, 0)
            end
            text(hx + hw - 20 * sc, hy + hh / 2, string.format("%d%%", math.floor(vol + 0.5)),
                 18 * sc, T.accent, 6, 0, true)
            AF = nil
        else
            st.vol_hud = nil
        end
    end

    -- ---------- stats badge (top-right, under the volume HUD) ----------
    if st.stats_on then
        AF = 1
        local sw_ = mp.get_property_number("video-params/w") or 0
        local sh_ = mp.get_property_number("video-params/h") or 0
        local cfps = mp.get_property_number("container-fps")
        local rfps = mp.get_property_number("estimated-vf-fps")
        local dd = mp.get_property_number("decoder-frame-drop-count") or 0
        local vd = mp.get_property_number("frame-drop-count") or mp.get_property_number("vo-drop-frame-count") or 0
        local avs = mp.get_property_number("avsync")
        local hw = mp.get_property("hwdec-current") or "no"
        local vb = mp.get_property_number("video-bitrate")
        local vfmt = mp.get_property("video-format") or "?"
        local nk = neural_kind()
        local lines = {
            string.format("%dx%d -> %dp   %s fps (rendering %s)", sw_, sh_, g.h,
                cfps and string.format("%.2f", cfps) or "-", rfps and string.format("%.1f", rfps) or "-"),
            string.format("Dropped: decoder %d, display %d   A/V sync: %s", dd, vd,
                avs and string.format("%+.3f s", avs) or "-"),
            string.format("Decoder: %s (%s)   Video bitrate: %s",
                (hw == "no" or hw == "") and "software" or ("hardware " .. hw), vfmt,
                vb and string.format("%.1f Mbps", vb / 1e6) or "-"),
            string.format("Mode: %s   Neural %s%s   Deband %s   Denoise %s",
                (current_mode() == "anime") and "ANIME" or "LIVE", nk and "ON" or "OFF",
                nk and ((nk == "anime") and " (ArtCNN)" or " (FSRCNNX)") or "",
                deband_on() and "ON" or "OFF", denoise_on() and "ON" or "OFF"),
        }
        local maxlen = 0
        for _, l in ipairs(lines) do maxlen = math.max(maxlen, #l) end
        local cw = maxlen * 8.4 * sc + 36 * sc
        local chh = #lines * 24 * sc + 22 * sc
        local cx0, cy0 = g.w - 44 * sc - cw, (TOPBAR_H + 76) * sc
        shape(path_rrect(cx0, cy0, cw, chh, 16 * sc), T.bg, 0x30, outline_style(sc))
        for i, l in ipairs(lines) do
            text(cx0 + 18 * sc, cy0 + 11 * sc + (i - 0.5) * 24 * sc, l, 15 * sc,
                 (i == 4) and T.accent or T.text, 4)
        end
        AF = nil
    end

    -- ---------- block mpv's window dragging over the controls ----------
    -- mpv starts a window drag (and cancels the held mouse button) when the mouse moves
    -- while held; a mouse area without "allow-vo-dragging" stops that over our UI
    do
        local x0, y0, x1, y1 = nil, nil, nil, nil
        local function grow(r)
            if not r then return end
            x0 = x0 and math.min(x0, r.x) or r.x
            y0 = y0 and math.min(y0, r.y) or r.y
            x1 = x1 and math.max(x1, r.x + r.w) or (r.x + r.w)
            y1 = y1 and math.max(y1, r.y + r.h) or (r.y + r.h)
        end
        if st.fade > 0.001 or st.drag then
            grow({ x = g.px - 8, y = g.py - 8, w = g.pw + 16, h = g.ph + 16 })
        end
        if st.layer then grow(st.layer.rect) end
        grow(st.skip_rect)
        grow(st.up_rect)
        for _, r in ipairs(st.fcards_new) do grow(r) end
        -- the top bar is left out on purpose: mpv's own window drag moves the window there
        local key = x0 and string.format("%d,%d,%d,%d", x0, y0, x1, y1) or "none"
        if key ~= st.area_key then
            st.area_key = key
            if x0 then
                mp.set_mouse_area(math.floor(x0), math.floor(y0), math.ceil(x1), math.ceil(y1), "pill-area")
            else
                mp.set_mouse_area(0, 0, 0, 0, "pill-area")
            end
        end
    end

    -- ---------- push to screen ----------
    if #ev == 0 then
        if overlay_on then overlay:remove(); overlay_on = false end
        return
    end
    local only_mini = st.fade <= 0.001 and not st.skip_rect and not note and not hud and not up
        and not st.resume_card
    if only_mini and overlay_on and now - st.last_mini < 0.2 then return end
    if only_mini then st.last_mini = now end

    overlay.res_x = g.w
    overlay.res_y = g.h
    overlay.data = table.concat(ev, "\n")
    overlay:update()
    overlay_on = true
end

------------------------------------------------------------------
-- Interaction
------------------------------------------------------------------
local function activity()
    st.last_activity = mp.get_time()
    if ticker and ticker.timeout > (1 / 30) then ticker.timeout = 1 / 60 end
end

local function pill_hit()
    if not over_pill() then return nil end
    for id, r in pairs(st.E) do
        if point_in(r, st.mouse_x, st.mouse_y) then return id end
    end
    return nil
end

local function layer_hit(x, y)
    local L = st.layer
    if not L or not L.hits then return nil end
    for i = #L.hits, 1, -1 do
        if point_in(L.hits[i], x, y) then return L.hits[i] end
    end
    return nil
end

local function ui_over()
    return over_pill() or over_layer() or over_skip() or over_up() or over_top() or over_fcard()
end

-- fast keyframe seeks while dragging; never queues more than one at a time
local scrub
scrub = function(f)
    -- video follows the knob: fast keyframe seeks, one at a time, at most ~10 per second
    st.seek_pending = f
    if st.seek_busy then return end
    local now = mp.get_time()
    if now - st.last_seek < 0.1 then
        if not st.scrub_timer then
            st.scrub_timer = mp.add_timeout(0.1 - (now - st.last_seek), function()
                st.scrub_timer = nil
                if st.drag == "seek" and st.seek_pending then scrub(st.seek_pending) end
            end)
        end
        return
    end
    st.last_seek = now
    local target = st.seek_pending
    st.seek_pending = nil
    st.seek_busy = true
    mp.command_native_async({ "seek", tostring(target * 100), "absolute-percent+keyframes" },
        function()
            st.seek_busy = false
            -- catch up with where the knob is now (mouse may have stopped meanwhile)
            if st.drag == "seek" and st.seek_pending then
                mp.add_timeout(0.1, function()
                    if st.drag == "seek" and st.seek_pending then scrub(st.seek_pending) end
                end)
            end
        end)
end

local function seek_to_mouse(exact)
    local g = st.geo
    if not g or not g.sx0 then return end
    local dur = mp.get_property_number("duration")
    if not dur or dur <= 0 then return end
    local f = clamp((st.mouse_x - g.sx0) / (g.sx1 - g.sx0), 0, 1)
    st.drag_frac = f
    st.quiet_seek_until = mp.get_time() + 1.5
    if exact then
        st.seek_pending = nil
        mp.commandv("seek", tostring(f * 100), "absolute-percent+exact")
    else
        scrub(f)
    end
end

local function vol_to_mouse()
    local g = st.geo
    if not g or not g.vx0 then return end
    local f = clamp((st.mouse_x - g.vx0) / (g.vx1 - g.vx0), 0, 1)
    mp.commandv("set", "volume", tostring(math.floor(f * VOL_MAX + 0.5)))
    if mp.get_property_bool("mute") then mp.commandv("set", "mute", "no") end
end

local function apply_slider(h)
    local f = clamp((st.mouse_x - h.tx0) / (h.tx1 - h.tx0), 0, 1)
    local v = math.floor(h.min + f * (h.max - h.min) + 0.5)
    if math.abs(v) <= 3 then v = 0 end
    h.set(v)
end

local function do_skip()
    local info = st.skip_info
    st.quiet_seek_until = mp.get_time() + 1.5
    if info and info.abs then
        mp.commandv("seek", tostring(info.abs), "absolute+exact")
        toast("Skipped " .. info.label:sub(6), 1.4)
    else
        mp.commandv("seek", tostring(st.skip_secs), "relative+exact")
        toast("Skipped " .. st.skip_secs .. " s", 1.4)
    end
    st.skip_done = true
end

local function activate_top(id)
    if id == "tb_close" then
        mp.commandv("quit")
    elseif id == "tb_min" then
        mp.set_property_bool("window-minimized", true)
    elseif id == "tb_max" then
        if mp.get_property_bool("fullscreen") then mp.set_property_bool("fullscreen", false) end
        mp.commandv("cycle", "window-maximized")
    elseif id == "tb_fs" then
        mp.commandv("cycle", "fullscreen")
    elseif id == "tb_pin" then
        local on = not mp.get_property_bool("ontop")
        mp.set_property_bool("ontop", on)
        toast(on and "Always on top" or "Normal window", 1.2)
    end
end

local function activate(id)
    if id == "play" then mp.commandv("cycle", "pause")
    elseif id == "prev" then step_episode(-1)
    elseif id == "next" then step_episode(1)
    elseif id == "back" then mp.commandv("seek", "-10")
    elseif id == "fwd" then mp.commandv("seek", "10")
    elseif id == "mute" then mp.commandv("cycle", "mute")
    elseif id == "fs" then mp.commandv("cycle", "fullscreen")
    elseif id == "volnum" then ED.begin("volume", ED.VOL)
    elseif id == "time" then
        st.time_mode = (st.time_mode == "remaining") and "elapsed" or "remaining"
        save_state()
    elseif id == "more" then toggle_tools()
    elseif id == "list" then PL.toggle()
    elseif id == "sub" or id == "audio" or id == "speed" then open_list(id, id)
    end
end

local function video_click()
    local now = mp.get_time()
    if now - st.dbl_time < 0.15 then return end
    if now - st.last_click > 0.5 then
        st.pause_before = mp.get_property_bool("pause")
    end
    st.last_click = now
    mp.commandv("cycle", "pause")
end

local function end_hold()
    if st.holding then
        st.holding = false
        st.speed_quiet = mp.get_time() + 0.4
        mp.set_property_number("speed", st.prev_speed or 1)
    end
end

local function start_hold_timer()
    if st.hold_timer then st.hold_timer:kill() end
    st.hold_timer = mp.add_timeout(HOLD_DELAY, function()
        st.hold_timer = nil
        st.prev_speed = mp.get_property_number("speed") or 1
        st.holding = true
        mp.set_property_number("speed", HOLD_SPEED)
    end)
end

local function on_down()
    activity()
    local x, y = st.mouse_x, st.mouse_y
    st.pressed, st.press_hit, st.drag, st.drag_hit, st.swallow = nil, nil, nil, nil, false
    st.press_y = y

    if st.edit then
        local eh = layer_hit(x, y)
        if eh and eh.id == "val:" .. st.edit.prop then st.swallow = true return end
        if st.edit.prop == "volume" and pill_hit() == "volnum" then st.swallow = true return end
        ED.commit()
    end

    if st.layer then
        local h = layer_hit(x, y)
        if h then
            if h.kind == "slider" then
                st.drag, st.drag_hit = "slider", h
                apply_slider(h)
            else
                st.press_hit = h
            end
            return
        end
        if over_layer() then st.swallow = true return end
        local id = pill_hit()
        local was_anchor = (id ~= nil and (id == st.layer.anchor or id == st.layer.sub))
        close_layer()
        if was_anchor or not ui_over() then st.swallow = true return end
    end

    if over_skip() then
        st.pressed = "skip"; st.on_ui = true
        return
    end

    if over_up() then
        st.on_ui = true
        st.pressed = up_btn_at(x, y) or "up"
        return
    end

    do
        local fh = fhit_at(x, y)
        if fh then
            st.on_ui = true
            st.pressed = fh.id
            st.fpress = fh
            return
        end
        if over_fcard() then
            st.on_ui = true
            st.swallow = true
            return
        end
    end

    if over_top() then
        st.on_ui = true
        local id = top_hit()
        if id then st.pressed = id return end
        -- title area: double-click = maximize / restore, otherwise drag the window
        local now = mp.get_time()
        if now - (st.title_click or -10) < 0.35 then
            st.title_click = -10
            if mp.get_property_bool("fullscreen") then mp.set_property_bool("fullscreen", false) end
            mp.commandv("cycle", "window-maximized")
        else
            st.title_click = now      -- holding and moving here lets mpv drag the window
        end
        st.swallow = true
        return
    end

    if over_pill() then
        st.on_ui = true
        local id = pill_hit()
        if id == "seek" then
            st.drag = "seek"
            if st.lightscrub and not st.cmp_active and not st.scrub_snap then
                local sh = mp.get_property_native("glsl-shaders")
                if type(sh) == "table" and #sh > 0 then
                    st.scrub_snap = sh
                    mp.set_property_native("glsl-shaders", {})
                end
            end
            seek_to_mouse(false)
        elseif id == "vol" then
            st.drag = "vol"; vol_to_mouse()
        elseif id then
            st.pressed = id
        end
    else
        st.on_ui = false
        local g = st.geo
        if g and x > g.w / 2 then start_hold_timer() end
    end
end

local function on_up()
    if st.swallow then st.swallow = false return end

    if st.drag then
        if st.drag == "pl" then PL.drop() end
        if st.drag == "seek" then
            seek_to_mouse(true)
            st.hold_until = mp.get_time() + 0.8
            if st.scrub_snap then
                mp.set_property_native("glsl-shaders", st.scrub_snap)
                st.scrub_snap = nil
            end
        end
        st.drag, st.drag_hit = nil, nil
        return
    end

    if st.press_hit then
        local h = st.press_hit
        st.press_hit = nil
        local cur = layer_hit(st.mouse_x, st.mouse_y)
        if cur and cur.id ~= nil and cur.id == h.id and cur.run then
            if cur.close then close_layer() end
            cur.run()
        end
        return
    end

    if st.pressed then
        local id = st.pressed
        st.pressed = nil
        if id == "skip" then
            if over_skip() then do_skip() end
        elseif id == "up_play" then
            if up_btn_at(st.mouse_x, st.mouse_y) == "up_play" then upnext_fire() end
        elseif id == "up_cancel" then
            if up_btn_at(st.mouse_x, st.mouse_y) == "up_cancel" then
                st.up_cancel = true
                toast("Auto-next cancelled", 1.3)
            end
        elseif id == "up" then
            -- click on the card body: nothing
        elseif id:sub(1, 2) == "f:" then
            local fh = fhit_at(st.mouse_x, st.mouse_y)
            if fh and fh.id == id and fh.run then fh.run() end
            st.fpress = nil
        elseif id:sub(1, 3) == "tb_" then
            if top_hit() == id then activate_top(id) end
        elseif pill_hit() == id then
            activate(id)
        end
        return
    end

    if st.hold_timer then st.hold_timer:kill(); st.hold_timer = nil end
    if st.holding then end_hold() return end
    if not st.on_ui then video_click() end
end

local function on_mouse_pos(_, pos)
    if type(pos) ~= "table" then return end
    st.mouse_in = (pos.hover == true)
    if not st.mouse_in and st.holding then end_hold() end
    if pos.x ~= st.mouse_x or pos.y ~= st.mouse_y then
        st.mouse_x, st.mouse_y = pos.x, pos.y
        activity()
        if st.drag == "seek" then
            seek_to_mouse(false)
        elseif st.drag == "vol" then
            vol_to_mouse()
        elseif st.drag == "slider" and st.drag_hit then
            apply_slider(st.drag_hit)
        elseif not st.drag and st.pressed and st.pl and not st.pl.closing then
            local idx = tonumber(st.pressed:match("^f:pl(%d+)$"))      -- a held playlist row starts a drag
            if idx and math.abs(pos.y - (st.press_y or pos.y)) > 6 then
                st.drag, PL.drag = "pl", { from = idx }
                st.pressed, st.fpress = nil, nil
            end
        end
    end
end

local function on_wheel(dir)
    activity()
    if st.pl_rect and st.mouse_in and not over_layer() and point_in(st.pl_rect, st.mouse_x, st.mouse_y) then
        st.pl.scroll = (st.pl.scroll or 0) - dir * 3
        return
    end
    local L = st.layer
    if L and L.kind == "keys" and over_layer() then
        L.scroll = (L.scroll or 0) - dir * 2
        return
    end
    if L and (L.kind == "picture" or L.kind == "delays" or L.kind == "subs" or L.kind == "ui") then
        local h = layer_hit(st.mouse_x, st.mouse_y)
        if h and h.prop and h.o then
            local o = h.o
            local cur = ED.round_to((o.get and o.get()) or mp.get_property_number(h.prop) or 0, o.dec)
            local v = ED.round_to(clamp(cur + dir * o.step, o.min, o.max), o.dec)
            if o.set then o.set(v) else mp.set_property_number(h.prop, v) end
            if st.edit and st.edit.prop == h.prop then st.edit.buf, st.edit.fresh = ED.fmt(v, o.dec), false end
            return
        end
    end
    if L and L.kind == "list" and over_layer() then
        L.scroll = (L.scroll or 0) - dir * 3
        return
    end
    if over_pill() and pill_hit() == "volnum" then
        local v = clamp(math.floor((mp.get_property_number("volume") or 0) + 0.5) + dir, 0, VOL_MAX)
        mp.set_property_number("volume", v)
        if st.edit and st.edit.prop == "volume" then st.edit.buf, st.edit.fresh = tostring(v), false end
        return
    end
    local v = clamp((mp.get_property_number("volume") or 0) + 2 * dir, 0, VOL_MAX)
    mp.set_property_number("volume", v)
end

------------------------------------------------------------------
-- Bindings and observers
------------------------------------------------------------------
mp.observe_property("mouse-pos", "native", on_mouse_pos)
mp.observe_property("track-list", "native", function(_, v) st.tracks = v or {} end)
mp.observe_property("chapter-list", "native", function(_, v) st.chapters = v or {} end)
mp.observe_property("pause", "bool", function(_, v)
    activity()
    if v == nil then return end
    if st.pause_notified == nil then st.pause_notified = v return end
    if st.pause_timer then st.pause_timer:kill() end
    st.pause_timer = mp.add_timeout(0.3, function()
        st.pause_timer = nil
        local cur = mp.get_property_bool("pause")
        if cur ~= st.pause_notified then
            st.pause_notified = cur
            if st.notify and mp.get_time() - st.loaded_at > 1.0 then
                toast(cur and "Paused" or "Playing", 1.0)
            end
        end
    end)
end)

mp.observe_property("volume", "number", function(_, v)
    if v == nil then return end
    if st.vol_seen == nil then st.vol_seen = v return end
    if v ~= st.vol_seen then
        st.vol_seen = v
        if mp.get_time() - st.loaded_at > 0.5 then show_vol() end
    end
end)

mp.observe_property("mute", "bool", function(_, v)
    if v == nil then return end
    if st.mute_seen == nil then st.mute_seen = v return end
    if v ~= st.mute_seen then
        st.mute_seen = v
        show_vol()
    end
end)

mp.observe_property("speed", "number", function(_, v)
    if v == nil then return end
    if st.speed_seen == nil then st.speed_seen = v return end
    if v == st.speed_seen then return end
    st.speed_seen = v
    if st.holding or mp.get_time() < st.speed_quiet then return end
    if st.notify and mp.get_time() - st.loaded_at > 1.0 then
        toast("Speed " .. fmt_speed(v), 1.2)
    end
end)

mp.register_event("seek", function()
    if st.pre_seek_pos == nil then st.pre_seek_pos = st.last_pos end
end)

mp.register_event("playback-restart", function()
    local from = st.pre_seek_pos
    st.pre_seek_pos = nil
    if not from or not st.notify then return end
    local now = mp.get_time()
    if now < st.quiet_seek_until or now - st.loaded_at < 1.0 then return end
    local pos = mp.get_property_number("time-pos")
    if not pos then return end
    local d = pos - from
    local a = math.abs(d)
    if a < 1.5 then return end
    toast(((d > 0) and "+" or "-") .. (a < 60 and string.format("%d s", math.floor(a + 0.5)) or fmt_time(a)), 1.2)
end)
mp.observe_property("fullscreen", "bool", function() activity() end)
mp.observe_property("focused", "bool", function(_, v)
    if v == false then
        if st.drag == "seek" and st.scrub_snap then
            mp.set_property_native("glsl-shaders", st.scrub_snap)
            st.scrub_snap = nil
        end
        if st.drag == "pl" then PL.drag = nil end
        st.drag, st.drag_hit, st.pressed, st.press_hit = nil, nil, nil, nil
        end_hold()
    end
end)

mp.register_event("file-loaded", function()
    activity()
    close_layer()
    if st.pl and not st.pl.closing then PL.refresh() end
    st.skip_done = false
    st.drag_frac, st.hold_until, st.disp_seek = nil, nil, 0
    st.loaded_at = mp.get_time()
    st.pre_seek_pos, st.last_pos = nil, nil
    st.pause_notified = mp.get_property_bool("pause")
    end_hold()
    if st.night ~= "off" then apply_night() end
    st.mem_ready = false
    apply_memory()
    if st.mem_timer then st.mem_timer:kill() end
    st.mem_timer = mp.add_timeout(1.5, function() st.mem_ready = true end)

    -- resume card: shown when the file starts well past the beginning
    st.resume_card = nil
    mp.add_timeout(0.7, function()
        local p = mp.get_property_number("time-pos")
        local d = mp.get_property_number("duration")
        if p and d and d > 60 and p > 10 and p < d - 30 then
            local t = mp.get_time()
            st.resume_card = { pos = p, t0 = t, until_t = t + 5 }
        end
    end)

    -- up next / continue watching
    st.up_cancel, st.up_fired, st.next_ep_ready, st.next_ep = false, false, false, nil
    st.cur_file = { path = abs_path(mp.get_property("path")), title = mp.get_property("filename/no-ext") }
    st.prog_n = 0
    local rs = st.resume
    st.resume = nil
    if rs and rs.pos and rs.pos > 5 and st.cur_file.path and rs.path
       and rs.path:lower() == st.cur_file.path:lower() then
        mp.add_timeout(0.25, function()
            local p = mp.get_property_number("time-pos") or 0
            if math.abs(p - rs.pos) > 5 then
                st.quiet_seek_until = mp.get_time() + 1.5
                mp.commandv("seek", tostring(rs.pos), "absolute+exact")
            end
        end)
    end
end)

mp.register_event("end-file", function()
    record_progress()
    st.resume_card = nil
    if st.scrub_snap then
        mp.set_property_native("glsl-shaders", st.scrub_snap)
        st.scrub_snap = nil
    end
    st.cur_file = nil
    if st.thumb_shown then
        st.thumb_shown, st.thumb_key = false, nil
        mp.commandv("script-message-to", "thumbfast", "clear")
    end
    if st.cmp_active then
        st.cmp_stay = false
        cmp_restore()
    end
end)

mp.observe_property("aid", "native", function() remember_tracks() end)
mp.observe_property("sid", "native", function() remember_tracks() end)

mp.add_forced_key_binding("mbtn_left", "pill-lmb", function(e)
    if e.event == "down" then
        on_down()
    elseif e.event == "up" then
        on_up()
    elseif e.event == "press" then
        on_down(); on_up()
    end
end, { complex = true })

mp.add_forced_key_binding("mbtn_left_dbl", "pill-dbl", function()
    if st.layer or ui_over() then return end
    st.dbl_time = mp.get_time()
    if st.hold_timer then st.hold_timer:kill(); st.hold_timer = nil end
    end_hold()
    if st.pause_before ~= nil then
        mp.set_property_bool("pause", st.pause_before)
    end
    mp.commandv("cycle", "fullscreen")
end)

mp.add_forced_key_binding("wheel_up",   "pill-wheel-up",   function() on_wheel(1) end)
mp.add_forced_key_binding("wheel_down", "pill-wheel-down", function() on_wheel(-1) end)

mp.add_key_binding("TAB", "pill-compare", cmp_key, { complex = true })

-- input section whose mouse area covers the controls (see render); its only binding is a dummy
mp.set_key_bindings({ { "Ctrl+Alt+Shift+F24", function() end } }, "pill-area", "force")
mp.enable_key_bindings("pill-area")
mp.set_mouse_area(0, 0, 0, 0, "pill-area")

st.wd_orig = mp.get_property("window-dragging") or "yes"
st.wd_locked = false
ticker = mp.add_periodic_timer(1 / 30, render)

if st.night ~= "off" then apply_night() end

apply_subs()
mp.set_property_number("volume-max", VOL_MAX)
apply_ui()
mp.add_periodic_timer(1, sleep_tick)
mp.observe_property("glsl-shaders", "native", function() remap_shaders() end)
if st.win then
    if st.win.w and st.win.h then mp.set_property("geometry", string.format("%dx%d", st.win.w, st.win.h)) end
    if st.win.max then mp.set_property_bool("window-maximized", true) end
    if st.win.fs then mp.set_property_bool("fullscreen", true) end
end

mp.add_forced_key_binding("mbtn_right", "pill-menu", function()
    activity()
    st.menu_at = { x = st.mouse_x, y = st.mouse_y }
    if st.layer then close_layer() end
    local fh = st.mouse_in and fhit_at(st.mouse_x, st.mouse_y)
    local row = fh and tonumber(fh.id:match("^f:pl(%d+)$"))
    if row then PL.row_menu(row) return end                   -- right-click a playlist row
    open_list("menu")
end)
------------------------------------------------------------------
-- Shortcut bindings (rebindable in Tools > Shortcuts)
------------------------------------------------------------------
function KB.msg(name) return function() mp.commandv("script-message", name) end end
function KB.add_vol(d)
    local v = clamp((mp.get_property_number("volume") or 0) + d, 0, VOL_MAX)
    mp.set_property_number("volume", v)
end

KB.ACTION_FN = {
    play     = function() mp.commandv("cycle", "pause") end,
    next     = function() step_episode(1) end,
    prev     = function() step_episode(-1) end,
    fwd5     = function() mp.commandv("seek", "5") end,
    back5    = function() mp.commandv("seek", "-5") end,
    fwd60    = function() mp.commandv("seek", "60") end,
    back60   = function() mp.commandv("seek", "-60") end,
    faster   = function() mp.commandv("multiply", "speed", "1.1") end,
    slower   = function() mp.commandv("multiply", "speed", tostring(1 / 1.1)) end,
    volup    = function() KB.add_vol(2) end,
    voldown  = function() KB.add_vol(-2) end,
    mute     = function() mp.commandv("cycle", "mute") end,
    subnext  = function() mp.commandv("cycle", "sub") end,
    audnext  = function() mp.commandv("cycle", "audio") end,
    night    = cycle_night,
    fs       = function() mp.commandv("cycle", "fullscreen") end,
    shot     = function() mp.commandv("screenshot"); toast("Screenshot saved", 1.5) end,
    bookmark = add_bookmark,
    ab       = ab_cycle,
    stats    = toggle_stats,
    theme    = cycle_theme,
    minibar  = cycle_mini,
    playlist = function() PL.toggle() end,
    help     = function()
        if st.layer and st.layer.kind == "help" then close_layer() else set_layer({ kind = "help" }) end
    end,
    neural   = KB.msg("enhance-neural"),
    deband   = KB.msg("enhance-deband"),
    denoise  = KB.msg("enhance-denoise"),
    status   = KB.msg("enhance-status"),
    anime    = KB.msg("enhance-anime"),
    live     = KB.msg("enhance-live"),
}
KB.REPEAT = { fwd5 = true, back5 = true, fwd60 = true, back60 = true, volup = true, voldown = true,
              faster = true, slower = true }
KB.bound = {}

function KB.unbind()
    for _, name in ipairs(KB.bound) do mp.remove_key_binding(name) end
    KB.bound = {}
end

function KB.apply()
    KB.unbind()
    local used = {}
    for _, a in ipairs(SHORTCUTS) do
        local k = a.id and key_of(a)
        if k and KB.ACTION_FN[a.id] then
            local name = "sc-" .. a.id
            mp.add_forced_key_binding(k, name, KB.ACTION_FN[a.id], { repeatable = KB.REPEAT[a.id] or false })
            KB.bound[#KB.bound + 1] = name
            used[k] = true
        end
    end
    -- a default key that was moved away and is free now does nothing
    -- (otherwise mpv's built-in binding or input.conf would still react to it)
    for _, a in ipairs(SHORTCUTS) do
        if a.id and a.key and not used[a.key] then
            local name = "sc-off-" .. a.id
            mp.add_forced_key_binding(a.key, name, function() end)
            KB.bound[#KB.bound + 1] = name
            used[a.key] = true
        end
    end
end


-- ----- capturing a new key -----
KB.NAMED = { "SPACE", "ENTER", "TAB", "BS", "DEL", "INS", "HOME", "END", "PGUP", "PGDWN",
             "LEFT", "RIGHT", "UP", "DOWN", "KP_ADD", "KP_SUBTRACT", "KP_MULTIPLY", "KP_DIVIDE",
             "KP_DEC", "KP_ENTER" }
for i = 1, 12 do KB.NAMED[#KB.NAMED + 1] = "F" .. i end
for i = 0, 9 do KB.NAMED[#KB.NAMED + 1] = "KP" .. i end
-- mouse: middle, back / forward side buttons and extra buttons (left / right stay for the UI)
for _, m in ipairs({ "MBTN_MID", "MBTN_BACK", "MBTN_FORWARD" }) do KB.NAMED[#KB.NAMED + 1] = m end
for i = 9, 19 do KB.NAMED[#KB.NAMED + 1] = "MBTN" .. i end

function KB.set_key(id, key)
    local default
    for _, a in ipairs(SHORTCUTS) do if a.id == id then default = a.key end end
    if key == default then st.keys[id] = nil
    elseif key == nil then st.keys[id] = ""
    else st.keys[id] = key end
end

function KB.find_action(id)
    for _, a in ipairs(SHORTCUTS) do if a.id == id then return a end end
end

function KB.finish_capture(key)
    local id = st.capture
    if not id then return end
    if key == "TAB" or key == "`" then
        KB.stop_capture(true)
        toast(key_label(key) .. " is reserved", 1.6)
        return
    end
    local target = KB.find_action(id)
    if key_of(target) == key then                   -- same key again: nothing to do
        KB.stop_capture(true)
        return
    end
    for _, a in ipairs(SHORTCUTS) do
        if a.id and a.id ~= id and key_of(a) == key then
            KB.stop_capture(true)
            st.conflict = { id = id, key = key, other = a.id, old = key_of(target) }
            return                                  -- the panel asks: swap or cancel
        end
    end
    KB.set_key(id, key)
    save_state()
    KB.stop_capture(true)
    toast(KB.action_label(id) .. ": " .. key_label(key), 1.6)
end

function KB.stop_capture(rebind_esc)
    for _, name in ipairs(st.cap_names or {}) do mp.remove_key_binding(name) end
    st.cap_names = nil
    st.capture = nil
    KB.apply()
    if rebind_esc and st.layer then
        mp.add_forced_key_binding("ESC", "pill-esc", esc_layer)
    end
end

function KB.reset_action(id)
    local a = KB.find_action(id)
    if not a or key_of(a) == a.key then return end
    for _, o in ipairs(SHORTCUTS) do
        if o.id and o.id ~= id and key_of(o) == a.key then
            st.conflict = { id = id, key = a.key, other = o.id, old = key_of(a) }
            return
        end
    end
    KB.set_key(id, a.key)
    save_state()
    KB.apply()
    toast(a.label .. " reset to " .. key_label(a.key), 1.6)
end

function KB.reset_all()
    st.keys = {}
    st.conflict = nil
    save_state()
    KB.apply()
    toast("All shortcuts reset", 1.6)
end

function KB.resolve_conflict(swap)
    local cf = st.conflict
    st.conflict = nil
    if not cf or not swap then return end
    KB.set_key(cf.id, cf.key)
    KB.set_key(cf.other, cf.old)
    save_state()
    KB.apply()
    toast("Swapped: " .. KB.action_label(cf.id) .. " = " .. key_label(cf.key) .. ", "
          .. KB.action_label(cf.other) .. " = " .. (cf.old and key_label(cf.old) or "none"), 2.5)
end

function KB.start_capture(id)
    st.conflict = nil
    if st.capture then
        st.capture = id                             -- switch to another row
        return
    end
    st.capture = id
    KB.unbind()                                     -- so pressing a used key is caught, not run
    mp.remove_key_binding("pill-esc")
    st.cap_names = {}
    local n = 0
    local function cap(key)
        n = n + 1
        local name = "cap-" .. n
        mp.add_forced_key_binding(key, name, function() KB.finish_capture(key) end)
        st.cap_names[#st.cap_names + 1] = name
    end
    n = n + 1
    mp.add_forced_key_binding("ESC", "cap-esc", function() KB.stop_capture(true) end)
    st.cap_names[#st.cap_names + 1] = "cap-esc"
    mp.add_forced_key_binding("ANY_UNICODE", "cap-any", function(e)
        if e.event == "down" or e.event == "press" then
            local k = e.key_name or e.key_text
            if k and k ~= "" then KB.finish_capture(k) end
        end
    end, { complex = true })
    st.cap_names[#st.cap_names + 1] = "cap-any"
    for _, prefix in ipairs({ "", "Ctrl+", "Alt+", "Shift+", "Ctrl+Shift+", "Ctrl+Alt+" }) do
        for _, k in ipairs(KB.NAMED) do cap(prefix .. k) end
    end
    for _, prefix in ipairs({ "Ctrl+", "Alt+", "Ctrl+Shift+" }) do
        for c in ("abcdefghijklmnopqrstuvwxyz0123456789"):gmatch(".") do cap(prefix .. c) end
    end
end

KB.apply()
mp.add_periodic_timer(1, progress_tick)
mp.register_event("shutdown", function()
    record_progress()
    save_window()
end)
mp.observe_property("playlist-count", "number", function()
    st.next_ep_ready = false
    if st.pl and not st.pl.closing then PL.refresh(true) end  -- files added to / removed from the queue
end)
mp.register_script_message("thumbfast-info", function(json)
    local t = utils.parse_json(json or "")
    if type(t) == "table" then st.thumb_info = t end
end)
