-- draw.lua - ASS drawing primitives, geometry, layout, hit-testing, and top bar

local C = require("ctx")
local mp, st, T, cfg = C.mp, C.st, C.T, C.cfg
local D = C.D

local KAPPA = 0.5523

function D.path_rect(x, y, w, h)
    return string.format("m %.1f %.1f l %.1f %.1f %.1f %.1f %.1f %.1f",
        x, y, x + w, y, x + w, y + h, x, y + h)
end

function D.path_rrect(x, y, w, h, r)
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

function D.path_circle(cx, cy, r)
    return D.path_rrect(cx - r, cy - r, 2 * r, 2 * r, r)
end

function D.path_poly(pts)
    local parts = { string.format("m %.1f %.1f", pts[1][1], pts[1][2]) }
    for i = 2, #pts do
        parts[#parts + 1] = string.format("l %.1f %.1f", pts[i][1], pts[i][2])
    end
    return table.concat(parts, " ")
end

-- filled shape; outline = {w=, color=, alpha=} optional
function D.shape(path, color, base_alpha, outline)
    local b = "\\bord0"
    if outline then
        b = string.format("\\bord%.1f\\3c&H%s&\\3a&H%s&", outline.w, outline.color, C.al(outline.alpha))
    end
    C.ev[#C.ev + 1] = string.format("{\\an7\\pos(0,0)%s\\shad0\\1c&H%s&\\1a&H%s&\\p1}%s{\\p0}",
        b, color, C.al(base_alpha), path)
end

function D.text(x, y, str, size, color, an, base_alpha, bold, shadow)
    local sh = "\\shad0"
    if shadow then
        sh = string.format("\\shad1.5\\4c&H000000&\\4a&H%s&", C.al(110))
    end
    C.ev[#C.ev + 1] = string.format("{\\an%d\\pos(%.1f,%.1f)\\fn%s\\fs%.1f\\b%d\\bord0%s\\1c&H%s&\\1a&H%s&}%s",
        an or 5, x, y, cfg.FONT, size, bold and 1 or 0, sh, color, C.al(base_alpha or 0), C.esc(str))
end

function D.outline_style(sc)
    return { w = 1.2 * sc, color = T.line, alpha = 150 }
end

------------------------------------------------------------------
-- Geometry / hit-testing / layout
------------------------------------------------------------------
function D.geometry()
    local w, h = mp.get_osd_size()
    if not w or w <= 0 or not h or h <= 0 then return nil end
    local sc = h / 1080
    local pw = math.min(math.max(w * cfg.WIDTH_FRAC, 1120 * sc), w - 24 * sc)
    local ph = 100 * sc
    return {
        w = w, h = h, sc = sc,
        pw = pw, ph = ph,
        px = (w - pw) / 2,
        py = h - ph - 34 * sc,
        base_py = h - ph - 34 * sc,
    }
end

function D.over_pill()
    local g = st.geo
    if st.idle or not g or not st.mouse_in then return false end
    return C.point_in({ x = g.px - 6, y = g.py - 6, w = g.pw + 12, h = g.ph + 12 }, st.mouse_x, st.mouse_y)
end

function D.over_layer()
    return st.mouse_in and st.layer ~= nil and st.layer.rect ~= nil
        and C.point_in(st.layer.rect, st.mouse_x, st.mouse_y)
end

function D.over_skip()
    return st.mouse_in and st.skip_rect ~= nil and C.point_in(st.skip_rect, st.mouse_x, st.mouse_y)
end

function D.over_top()
    return st.mouse_in and st.top_rect ~= nil and st.fade > 0.5
        and C.point_in(st.top_rect, st.mouse_x, st.mouse_y)
end

function D.top_hit()
    if not D.over_top() then return nil end
    for id, r in pairs(st.TE or {}) do
        if C.point_in(r, st.mouse_x, st.mouse_y) then return id end
    end
    return nil
end

function D.fhit_at(x, y)
    for i = #st.fhits, 1, -1 do
        local h = st.fhits[i]
        if C.point_in(h.r, x, y) then return h end
    end
    return nil
end

function D.over_fcard()
    if not st.mouse_in then return false end
    for _, r in ipairs(st.fcards) do
        if C.point_in(r, st.mouse_x, st.mouse_y) then return true end
    end
    return false
end

function D.over_up()
    return st.mouse_in and st.up_rect ~= nil and C.point_in(st.up_rect, st.mouse_x, st.mouse_y)
end

function D.up_btn_at(x, y)
    if st.up_play_r and C.point_in(st.up_play_r, x, y) then return "up_play" end
    if st.up_cancel_r and C.point_in(st.up_cancel_r, x, y) then return "up_cancel" end
    return nil
end

function D.time_text()
    local dur = mp.get_property_number("duration")
    local pos = mp.get_property_number("time-pos")
    if dur and dur > 0 then
        if st.time_mode == "remaining" then
            return "-" .. C.fmt_time(math.max(0, dur - (pos or 0))) .. " / " .. C.fmt_time(dur)
        end
        return C.fmt_time(pos) .. " / " .. C.fmt_time(dur)
    end
    return C.fmt_time(pos)
end

local measurer = mp.create_osd_overlay("ass-events")
measurer.hidden = true
measurer.compute_bounds = true
local width_cache = {}

-- width in OSD pixels of a text drawn with text(); digits share one width, so the
-- cache key replaces them with 0 and the result is reused while the time ticks
function D.text_width(str, size, bold, res_w, res_h)
    local key = str:gsub("%d", "0") .. "|" .. string.format("%.1f", size) .. "|" .. (bold and 1 or 0) .. "|" .. res_w
    local w = width_cache[key]
    if w then return w end
    measurer.res_x, measurer.res_y = res_w, res_h
    measurer.data = string.format("{\\an7\\pos(0,0)\\fn%s\\fs%.1f\\b%d\\bord0\\shad0}%s",
        cfg.FONT, size, bold and 1 or 0, (str:gsub("%d", "0")))
    local ok, r = pcall(function() return measurer:update() end)
    if ok and type(r) == "table" and r.x0 and r.x1 then
        w = r.x1 - r.x0
    else
        w = #str * size * 0.48              -- fallback estimate
    end
    width_cache[key] = w
    return w
end

function D.layout(g)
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
    local L = #C.fmt_time(dur or 0)
    local nch = (dur and dur > 0) and (2 * L + 4) or 6      -- widest form: "-00:00 / 00:00"
    local tw = nch * 11.2 * sc
    do
        local w = D.text_width(D.time_text(), 21 * sc, false, g.w, g.h)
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
    local gap_c = GROUP_GAP
    local cw = (#ids - 1) * step + bsz
    if (right_start - left_end) - 2 * gap_c < cw then
        gap_c = 16 * sc                            -- compact gap on narrow windows first
    end
    local free0, free1 = left_end + gap_c, right_start - gap_c
    if free1 - free0 < cw then                     -- still tight: drop -10 / +10
        ids = { "prev", "play", "next" }
        cw = (#ids - 1) * step + bsz
    end
    local cx = g.px + g.pw / 2
    if free1 - free0 >= cw then
        cx = C.clamp(cx, free0 + cw / 2, free1 - cw / 2)
    else
        cx = (free0 + free1) / 2
    end
    for i, id in ipairs(ids) do
        add(id, cx + (i - (#ids + 1) / 2) * step, g.rowy2, bsz, bsz)
    end

    return E
end

function D.chapter_at(t)
    local found = nil
    for _, c in ipairs(st.chapters or {}) do
        if c.time <= t + 0.01 then found = c end
    end
    return found
end

local TIP_TEXT = {
    tb_close = "Close", tb_min = "Minimize", tb_pin = "Always on top", volnum = "Click to type the volume",
    prev = "Previous episode", next = "Next episode", back = "Back 10 seconds", fwd = "Forward 10 seconds",
    more = "Quick tools", list = "Playlist", speed = "Playback speed", audio = "Audio tracks & device", sub = "Subtitles",
    time = "Click: elapsed / time left", vol = "Volume (wheel to adjust)",
    ["f:pl_shuffle"] = "Shuffle queue", ["f:pl_close"] = "Close playlist",
    ["f:mode_badge"] = "Click to switch Anime / Live mode",
}

function D.tip_text(id)
    if id == "tb_max" then return mp.get_property_bool("window-maximized") and "Restore" or "Maximize" end
    if id == "tb_fs" then return mp.get_property_bool("fullscreen") and "Exit fullscreen" or "Fullscreen" end
    if id == "play" then return mp.get_property_bool("pause") and "Play" or "Pause" end
    if id == "mute" then return mp.get_property_bool("mute") and "Unmute" or "Mute" end
    if id == "fs" then return mp.get_property_bool("fullscreen") and "Exit fullscreen" or "Fullscreen" end
    if id == "f:pl_loop" then
        local ls = C.PL.loop_state()
        return (ls == "one") and "Loop: this file" or ((ls == "all") and "Loop: whole list" or "Loop: off")
    end
    return TIP_TEXT[id]
end

function D.layout_top(g, ease)
    local sc = g.sc
    local tbh = cfg.TOPBAR_H * sc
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

function D.draw_topbar(g)
    local sc = g.sc
    local tr = st.top_rect
    local tbh = tr.h
    D.shape(D.path_rect(0, tr.y, g.w, tbh), T.bg, cfg.BG_ALPHA)
    D.shape(D.path_rect(0, tr.y + tbh - 1 * sc, g.w, 1 * sc), T.line, 150)
    local title = mp.get_property("filename/no-ext") or mp.get_property("media-title") or ""
    local max_w = math.max(80 * sc, st.title_x1 - 36 * sc)
    local disp_title = title
    if D.text_width(disp_title, 16 * sc, true, g.w, g.h) > max_w then
        local lo, hi = 4, #title
        while lo < hi do
            local mid = math.floor((lo + hi + 1) / 2)
            if D.text_width(C.trunc(title, mid), 16 * sc, true, g.w, g.h) <= max_w then lo = mid else hi = mid - 1 end
        end
        disp_title = C.trunc(title, lo)
    end
    D.text(18 * sc, tr.y + tbh / 2, disp_title, 16 * sc, T.text, 4, 0, true)
    local cy = tr.y + tbh / 2
    for id, r in pairs(st.TE) do
        local h = st.hover == id or st.pressed == id
        if h then
            if id == "tb_close" then
                D.shape(D.path_rect(r.x, r.y, r.w, r.h), "2311E8", st.pressed == id and 40 or 0)
            else
                D.shape(D.path_rect(r.x, r.y, r.w, r.h), T.accent, st.pressed == id and 205 or 225)
            end
        end
        local c = h and (id == "tb_close" and "FFFFFF" or T.accent) or T.text
        local cx = r.cx
        if id == "tb_close" then
            local d, t = 6 * sc, 1.6 * sc
            D.shape(D.path_poly({ { cx - d, cy - d + t }, { cx - d + t, cy - d }, { cx + d, cy + d - t }, { cx + d - t, cy + d } }), c, 0)
            D.shape(D.path_poly({ { cx + d - t, cy - d }, { cx + d, cy - d + t }, { cx - d + t, cy + d }, { cx - d, cy + d - t } }), c, 0)
        elseif id == "tb_min" then
            D.shape(D.path_rect(cx - 6 * sc, cy, 12 * sc, 1.6 * sc), c, 0)
        elseif id == "tb_max" then
            local t = 1.5 * sc
            local function box(x0, y0, sz)
                D.shape(D.path_rect(x0, y0, sz, t), c, 0)
                D.shape(D.path_rect(x0, y0 + sz - t, sz, t), c, 0)
                D.shape(D.path_rect(x0, y0, t, sz), c, 0)
                D.shape(D.path_rect(x0 + sz - t, y0, t, sz), c, 0)
            end
            if mp.get_property_bool("window-maximized") then
                box(cx - 3 * sc, cy - 7 * sc, 9 * sc)
                D.shape(D.path_rect(cx - 7 * sc, cy - 3 * sc, 9 * sc, 9 * sc), T.bg, cfg.BG_ALPHA)
                box(cx - 7 * sc, cy - 3 * sc, 9 * sc)
            else
                box(cx - 6 * sc, cy - 6 * sc, 12 * sc)
            end
        elseif id == "tb_fs" then
            local sz, l, t = 13 * sc, 4.5 * sc, 1.6 * sc
            local x0, y0 = cx - sz / 2, cy - sz / 2
            D.shape(D.path_rect(x0, y0, l, t), c, 0);                   D.shape(D.path_rect(x0, y0, t, l), c, 0)
            D.shape(D.path_rect(x0 + sz - l, y0, l, t), c, 0);          D.shape(D.path_rect(x0 + sz - t, y0, t, l), c, 0)
            D.shape(D.path_rect(x0, y0 + sz - t, l, t), c, 0);          D.shape(D.path_rect(x0, y0 + sz - l, t, l), c, 0)
            D.shape(D.path_rect(x0 + sz - l, y0 + sz - t, l, t), c, 0); D.shape(D.path_rect(x0 + sz - t, y0 + sz - l, t, l), c, 0)
        elseif id == "tb_pin" then
            local on = mp.get_property_bool("ontop")
            local pc = on and T.accent or c
            D.shape(D.path_rrect(cx - 4 * sc, cy - 8 * sc, 8 * sc, 6 * sc, 1.5 * sc), pc, 0)
            D.shape(D.path_poly({ { cx - 7 * sc, cy - 2 * sc }, { cx + 7 * sc, cy - 2 * sc },
                                  { cx + 3 * sc, cy + 2 * sc }, { cx - 3 * sc, cy + 2 * sc } }), pc, 0)
            D.shape(D.path_rect(cx - 0.8 * sc, cy + 2 * sc, 1.6 * sc, 7 * sc), pc, 0)
            if on then D.shape(D.path_circle(cx, cy + 12 * sc, 1.6 * sc), T.accent, 0) end
        end
    end
end

return D
