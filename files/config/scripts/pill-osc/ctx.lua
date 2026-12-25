-- ctx.lua - Shared configuration, state, theme, persistence, and core helpers for Satori pill-osc

local mp = require 'mp'
local utils = require 'mp.utils'

local C = {
    mp = mp,
    utils = utils,
    D = {},   -- draw.lua
    F = {},   -- features.lua
    PL = { W = 380, ANIM = 0.18, ROW = 40 },   -- playlist.lua
    P = {},   -- panels.lua
    S = {},   -- settings.lua
    UP = {},  -- updater.lua
    ED = {},  -- inline numeric editor (panels.lua)
    KB = {},  -- shortcuts.lua
}

------------------------------------------------------------------
-- Settings (safe to tweak)
------------------------------------------------------------------
local cfg = {
    VERSION     = "v1.2.2",
    WIDTH_FRAC  = 0.55,     -- pill width as a fraction of window width
    HIDE_AFTER  = 3.0,      -- seconds of mouse inactivity before hiding
    FADE_TIME   = 0.22,
    BG_ALPHA    = 0x3A,     -- pill background: 0 = solid, 255 = invisible
    FONT        = "Segoe UI",
    HOLD_SPEED  = 2.0,      -- hold-to-speed rate
    HOLD_DELAY  = 0.30,     -- seconds to hold before speed kicks in
    VOL_MAX     = 130,      -- highest volume the slider / number allows
    TOPBAR_H    = 40,       -- top window bar height (at 1080p)
    UPNEXT_SECS = 20,       -- "Up next" card appears this many seconds before the end
    THEMES = {
        { name = "Neutral", bg = "181818", line = "6A6A6A", text = "F0F0F0", dim = "8C8C8C", accent = "FFFFFF" },
        { name = "Amber",   bg = "1C1712", line = "7A6247", text = "F5EBDD", dim = "9A8B78", accent = "FFB454" },
        { name = "Anime",   bg = "1D1626", line = "7B5C94", text = "F6E9FA", dim = "9A87A8", accent = "F27BC4" },
        { name = "Blue",    bg = "121821", line = "4A6580", text = "E6EEF7", dim = "8497AA", accent = "5AB4FF" },
    },
    VIDEO_EXT = {
        mkv = true, mp4 = true, avi = true, webm = true, mov = true, m4v = true,
        ts = true, m2ts = true, flv = true, wmv = true, mpg = true, mpeg = true,
    },
    MINI_LABEL = { always = "Always", windowed = "Windowed only", off = "Off" },
    NIGHT_LABEL = { off = "Off", light = "Light", strong = "Strong" },
    SHORTCUTS = {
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
        { id = "settings", label = "Settings",            key = "," },
        { id = "help",     label = "Shortcut help",       key = "?" },
        { group = "Picture" },
        { id = "neural",   label = "Neural upscale",      key = "F1" },
        { id = "deband",   label = "Deband",              key = "F2" },
        { id = "denoise",  label = "Denoise",             key = "F3" },
        { id = "status",   label = "Picture status",      key = "F4" },
        { id = "anime",    label = "Anime mode",          key = "F5" },
        { id = "live",     label = "Live-action mode",    key = "F6" },
    },
}
C.cfg = cfg

------------------------------------------------------------------
-- Shared runtime state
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
    subs = { scale = 1, pos = 100, color = "White", outline = "Normal", box = false, override = false, font = "Default" },
    seen = {},                            -- per-file progress for the playlist marks (path -> p, d, done, t)
    recent = {}, autonext = true, cur_file = nil, resume = nil, prog_n = 0,
    update_freq = "daily", update_checked_at = 0, launch_count = 0,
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
C.st = st
C.T = {}                                  -- active theme colours (BGR for ASS)
C.ev = {}                                 -- ASS events built each frame
C.AF = nil                                -- alpha factor override (nil = pill fade)
C.overlay = mp.create_osd_overlay("ass-events")
C.overlay_on = false
C.last_render = mp.get_time()
C.ticker = nil

------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------
function C.clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

function C.hex2(n)
    return string.format("%02X", math.floor(C.clamp(n, 0, 255) + 0.5))
end

function C.alf(base, f)
    return C.hex2(255 - (255 - base) * f)
end

function C.al(base)
    return C.alf(base, C.AF or st.fade)
end

function C.bgr(rgb)
    return rgb:sub(5, 6) .. rgb:sub(3, 4) .. rgb:sub(1, 2)
end

function C.esc(s)
    s = tostring(s or "")
    s = s:gsub("\\", "/"):gsub("{", "("):gsub("}", ")")
    return s
end

function C.trunc(s, n)
    if #s <= n then return s end
    s = s:sub(1, n - 1)
    s = s:gsub("[\192-\255][\128-\191]*$", "")
    return s .. "..."
end

function C.point_in(r, x, y)
    return r ~= nil and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

function C.fmt_time(t)
    if not t or t < 0 then t = 0 end
    t = math.floor(t)
    local h = math.floor(t / 3600)
    local m = math.floor((t % 3600) / 60)
    local s = t % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%02d:%02d", m, s)
end

function C.fmt_speed(s)
    local t = string.format("%.2f", s)
    t = t:gsub("0+$", ""):gsub("%.$", "")
    return t .. "x"
end

function C.track_label(t)
    local label = tostring(t.id) .. ". " .. (t.lang and t.lang:upper() or "UND")
    if t.title and t.title ~= "" then
        label = label .. " - " .. t.title
    end
    return C.trunc(label, 44)
end

function C.natkey(s)
    return (s:lower():gsub("%d+", function(d) return string.format("%012d", tonumber(d) or 0) end))
end

function C.abs_path(p)
    if not p or p:find("^%a[%w+.-]*://") then return nil end
    if not (p:match("^%a:[/\\]") or p:match("^[/\\]")) then
        p = utils.join_path(mp.get_property("working-directory") or "", p)
    end
    return p
end

function C.key_of(a)
    local k = st.keys[a.id]
    if k == nil then return a.key end
    if k == "" then return nil end
    return k
end

function C.key_label(k)
    if not k or k == "" then return "none" end
    local names = {
        SPACE = "Space", RIGHT = "Right", LEFT = "Left", UP = "Up", DOWN = "Down",
        ENTER = "Enter", ESC = "Esc", BS = "Backspace", TAB = "Tab",
        MBTN_MID = "Middle click", MBTN_BACK = "Mouse back", MBTN_FORWARD = "Mouse forward",
    }
    local mod, base = k:match("^(.*%+)(.+)$")
    if not base then mod, base = "", k end
    local nb = names[base] or (base:match("^MBTN(%d+)$") and ("Mouse " .. base:sub(5))) or base
    return mod .. nb
end

------------------------------------------------------------------
-- Theme + saved settings
------------------------------------------------------------------
function C.apply_theme(i)
    local th = cfg.THEMES[i] or cfg.THEMES[1]
    local T = C.T
    T.bg, T.line, T.text, T.dim, T.accent = C.bgr(th.bg), C.bgr(th.line), C.bgr(th.text), C.bgr(th.dim), C.bgr(th.accent)
    T.name = th.name
end

local STATE_FILE = mp.command_native({ "expand-path", "~~/pill-osc-state.json" })

function C.load_state()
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
        if type(t.theme) == "number" and cfg.THEMES[t.theme] then st.theme = t.theme end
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
        if t.update_freq == "off" or t.update_freq == "daily" or t.update_freq == "weekly"
           or t.update_freq == "5" or t.update_freq == "10" then
            st.update_freq = t.update_freq
        end
        if type(t.update_checked_at) == "number" then st.update_checked_at = t.update_checked_at end
        if type(t.launch_count) == "number" then st.launch_count = t.launch_count end
    end
end

function C.save_state()
    if not STATE_FILE then return end
    local payload = utils.format_json({
        theme = st.theme, skip = st.skip_secs, mini = st.mini_mode,
        notify = st.notify, time = st.time_mode,
        stats = st.stats_on, night = st.night, series = st.series,
        recent = st.recent, autonext = st.autonext, subs = st.subs,
        bm = st.bm, perf = st.perf, lightscrub = st.lightscrub,
        ui = st.ui, win = st.win, keys = st.keys, seen = st.seen,
        update_freq = st.update_freq, update_checked_at = st.update_checked_at,
        launch_count = st.launch_count,
    })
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

function C.toast(msg, secs)
    local now = mp.get_time()
    st.toast = { text = msg, t0 = now, t1 = now + (secs or 1.6) }
    if C.ticker then C.ticker.timeout = 1 / 60 end
end

function C.show_vol()
    if not st.notify then return end
    local now = mp.get_time()
    st.vol_hud = { t0 = now, t1 = now + 1.5 }
    if C.ticker then C.ticker.timeout = 1 / 60 end
end

function C.activity()
    st.last_activity = mp.get_time()
    if C.ticker and C.ticker.timeout > (1 / 30) then C.ticker.timeout = 1 / 60 end
end

C.load_state()
C.apply_theme(st.theme)

return C
