-- settings.lua - Centered modal Settings window with left sidebar tabs

local C = require("ctx")
local mp, utils, st, T, cfg = C.mp, C.utils, C.st, C.T, C.cfg
local D, F, PL, P, ED, KB = C.D, C.F, C.PL, C.P, C.ED, C.KB

local S = {}
C.S = S

local TABS = {
    { id = "playback",   label = "Playback" },
    { id = "video",      label = "Video" },
    { id = "subtitles",  label = "Subtitles" },
    { id = "appearance", label = "Appearance" },
    { id = "shortcuts",  label = "Shortcuts" },
    { id = "about",      label = "About" },
}

local PIC = {
    { "brightness", "Brightness" },
    { "contrast",   "Contrast" },
    { "saturation", "Saturation" },
    { "gamma",      "Gamma" },
}

function S.open(tab)
    if st.layer and st.layer.kind == "settings" and (not tab or st.layer.tab == tab) then
        P.close_layer()
        return
    end
    st.confirm_reset = nil
    P.set_layer({ kind = "settings", tab = tab or "playback", scroll = 0 })
end

function S.clear_thumb_cache()
    local removed = 0
    local dirs = {}
    if PL.th_dir then dirs[PL.th_dir] = true end
    local c1 = mp.command_native({ "expand-path", "~~cache/" })
    if type(c1) == "string" and c1 ~= "" and not c1:find("~~", 1, true) then
        dirs[utils.join_path(c1, "satori-thumbs")] = true
    end
    local tmp = os.getenv("TEMP") or os.getenv("TMP")
    if tmp and tmp ~= "" then dirs[utils.join_path(tmp, "satori-thumbs")] = true end
    for dir in pairs(dirs) do
        for _, f in ipairs(utils.readdir(dir, "files") or {}) do
            if f:match("^satori%-thumb%-.+%.bgra$") then
                if os.remove(utils.join_path(dir, f)) then removed = removed + 1 end
            end
        end
    end
    PL.th_ok, PL.th_fail, PL.th_made = {}, {}, 0
    if PL.th_shown then
        mp.commandv("overlay-remove", tostring(PL.TH_ID))
        PL.th_shown = nil
    end
    C.toast(removed > 0 and ("Cleared " .. removed .. " cached thumbnails") or "Thumbnail cache is already empty", 1.8)
end

function S.clear_history()
    st.recent = {}
    st.seen = {}
    st.series = {}
    C.save_state()
    if st.pl and not st.pl.closing then PL.refresh(true) end
    C.toast("Watch history cleared", 1.6)
end

function S.reset_all_settings()
    st.theme = 1
    C.apply_theme(1)
    st.skip_secs = 85
    st.mini_mode = "windowed"
    st.notify = true
    st.time_mode = "elapsed"
    st.stats_on = false
    st.night = "off"
    F.apply_night()
    st.autonext = true
    st.perf = "balanced"
    F.remap_shaders()
    st.lightscrub = true
    st.ui = { hide = 3, trans = 23, width = 55 }
    F.apply_ui()
    st.subs = { scale = 1, pos = 100, color = "White", outline = "Normal", box = false, override = false, font = "Default" }
    F.apply_subs()
    for _, p in ipairs(PIC) do mp.set_property_number(p[1], 0) end
    st.update_freq = "daily"
    st.keys = {}
    st.conflict = nil
    KB.apply()
    st.confirm_reset = nil
    C.save_state()
    C.toast("All settings reset to defaults", 2.0)
end

------------------------------------------------------------------
-- Drawing
------------------------------------------------------------------
function S.draw(g, L)
    local sc = g.sc
    local mx, my = st.mouse_x, st.mouse_y
    local function addhit(h) L.hits[#L.hits + 1] = h end
    local function hov(r) return st.mouse_in and C.point_in(r, mx, my) end

    -- subtle backdrop scrim (lighter on Video / Subtitles so live changes stay visible)
    local scrim_a = (L.tab == "video" or L.tab == "subtitles") and 215 or 165
    D.shape(D.path_rect(0, 0, g.w, g.h), "000000", scrim_a)

    local w2 = math.min(920 * sc, g.w - 48 * sc)
    local h2 = math.min(600 * sc, g.h - 80 * sc)
    local min_x, max_x = 8 * sc, math.max(8 * sc, g.w - w2 - 8 * sc)
    local min_y, max_y = (cfg.TOPBAR_H + 6) * sc, math.max((cfg.TOPBAR_H + 6) * sc, g.h - h2 - 8 * sc)
    local x, y
    if L.pos then
        x = C.clamp(L.pos.x, min_x, max_x)
        y = C.clamp(L.pos.y, min_y, max_y)
        L.pos.x, L.pos.y = x, y
    else
        x = (g.w - w2) / 2
        y = math.max((cfg.TOPBAR_H + 12) * sc, (g.h - h2) / 2)
    end
    L.rect = { x = x, y = y, w = w2, h = h2 }

    D.shape(D.path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x14, D.outline_style(sc))
    -- subtle top drag grip
    D.shape(D.path_rrect(x + w2 / 2 - 18 * sc, y + 7 * sc, 36 * sc, 3.5 * sc, 2 * sc), T.line, 110)

    -- left sidebar
    local sw = 196 * sc
    local pad = 20 * sc
    D.shape(D.path_rect(x + sw, y + 16 * sc, 1 * sc, h2 - 32 * sc), T.line, 165)
    D.text(x + pad + 4 * sc, y + 34 * sc, "Settings", 20 * sc, T.text, 4, 0, true)

    local ty0 = y + 66 * sc
    local tab_h = 40 * sc
    for i, tb in ipairs(TABS) do
        local r = {
            x = x + 12 * sc, y = ty0 + (i - 1) * (tab_h + 4 * sc),
            w = sw - 24 * sc, h = tab_h,
            kind = "button", id = "stab:" .. tb.id, close = false,
            run = function()
                if st.edit then ED.finish(true) end
                if st.capture and KB.stop_capture then KB.stop_capture(true) end
                st.conflict = nil
                st.confirm_reset = nil
                L.tab = tb.id
                L.scroll = 0
            end,
        }
        addhit(r)
        local act = (L.tab == tb.id)
        local hv = hov(r)
        if act then
            D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 210)
            D.shape(D.path_rrect(r.x, r.y + 8 * sc, 3 * sc, r.h - 16 * sc, 1.5 * sc), T.accent, 0)
        elseif hv then
            D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 232)
        end
        D.text(r.x + 16 * sc, r.y + r.h / 2, tb.label, 16 * sc, (act or hv) and T.accent or T.text, 4, 0, act)
        if tb.id == "about" and C.UP and C.UP.state == "available" then
            D.shape(D.path_circle(r.x + r.w - 16 * sc, r.y + r.h / 2, 4 * sc), T.accent, 0)
        end
    end

    -- right pane header + close button
    local px = x + sw + 24 * sc
    local pw = w2 - sw - 48 * sc
    local tab_title = "Settings"
    for _, tb in ipairs(TABS) do if tb.id == L.tab then tab_title = tb.label end end
    D.text(px, y + 34 * sc, tab_title, 19 * sc, T.text, 4, 0, true)

    do
        local cr = {
            x = x + w2 - 46 * sc, y = y + 18 * sc, w = 32 * sc, h = 32 * sc,
            kind = "button", id = "settings-close", close = false, run = P.close_layer,
        }
        addhit(cr)
        local hc = hov(cr)
        if hc then D.shape(D.path_rrect(cr.x, cr.y, cr.w, cr.h, 9 * sc), T.accent, 215) end
        PL.icon("close", cr.x + cr.w / 2, cr.y + cr.h / 2, 18 * sc, hc and T.accent or T.dim, 0)
    end
    D.shape(D.path_rect(px, y + 58 * sc, pw, 1 * sc), T.line, 165)

    -- reusable control helpers for the right pane
    local cy = y + 72 * sc

    local function btn(r, label, size, run, id, accent_fill)
        r.kind = "button"; r.run = run; r.close = false; r.id = id
        addhit(r)
        local hv = hov(r)
        if accent_fill then
            D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 9 * sc), T.accent, hv and 0 or 45)
            D.text(r.x + r.w / 2, r.y + r.h / 2, label, size, T.bg, 5, 0, true)
        else
            D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 9 * sc), T.accent, hv and 212 or 236)
            D.text(r.x + r.w / 2, r.y + r.h / 2, label, size, hv and T.accent or T.text, 5, 0, true)
        end
    end

    local function section(label)
        D.text(px, cy + 8 * sc, label:upper(), 12 * sc, T.accent, 4, 0, true)
        local lw = #label * 8.0 * sc + 12 * sc
        D.shape(D.path_rect(px + lw, cy + 8 * sc, math.max(0, pw - lw), 1 * sc), T.line, 175)
        cy = cy + 24 * sc
    end

    local function toggle_row(label, desc, on, run, id)
        local rh = desc and 50 * sc or 40 * sc
        local r = { x = px - 8 * sc, y = cy, w = pw + 16 * sc, h = rh, kind = "button", id = id, close = false, run = run }
        addhit(r)
        if hov(r) then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 236) end
        if desc then
            D.text(px, cy + 16 * sc, label, 16 * sc, T.text, 4)
            D.text(px, cy + 36 * sc, desc, 13 * sc, T.dim, 4)
        else
            D.text(px, cy + rh / 2, label, 16 * sc, T.text, 4)
        end
        local tw, th = 44 * sc, 24 * sc
        local tx, ty = px + pw - tw, cy + (rh - th) / 2
        if on then
            D.shape(D.path_rrect(tx, ty, tw, th, th / 2), T.accent, 35)
            D.shape(D.path_circle(tx + tw - th / 2, ty + th / 2, 8.5 * sc), T.bg, 0)
        else
            D.shape(D.path_rrect(tx, ty, tw, th, th / 2), T.bg, 0x10, { w = 1.2 * sc, color = T.line, alpha = 90 })
            D.shape(D.path_circle(tx + th / 2, ty + th / 2, 8.0 * sc), T.dim, 0)
        end
        cy = cy + rh + 4 * sc
    end

    local function chips_row(label, opts, cx_off)
        local rh = 42 * sc
        local ry = cy + rh / 2
        D.text(px, ry, label, 16 * sc, T.text, 4)
        local cx = px + (cx_off or 165 * sc)
        for _, c in ipairs(opts) do
            local cw = (#c[1] * 8.6 + 26) * sc
            local r = { x = cx, y = ry - 15 * sc, w = cw, h = 30 * sc,
                        kind = "button", run = c[3], close = false, id = "schip:" .. label .. ":" .. c[1] }
            addhit(r)
            if c[2] then
                D.shape(D.path_rrect(r.x, r.y, r.w, r.h, r.h / 2), T.accent, 205,
                        { w = 1.4 * sc, color = T.accent, alpha = 0 })
            else
                D.shape(D.path_rrect(r.x, r.y, r.w, r.h, r.h / 2), T.accent, hov(r) and 215 or 238)
            end
            D.text(r.x + r.w / 2, r.y + r.h / 2, c[1], 14 * sc, (c[2] or hov(r)) and T.accent or T.text, 5, 0, c[2])
            cx = cx + cw + 8 * sc
        end
        cy = cy + rh + 4 * sc
    end

    local function stepper_row(label, prop, o, disp, note)
        local rh = 44 * sc
        local ry = cy + rh / 2
        local cx0 = px + 165 * sc
        D.text(px, ry, label, 16 * sc, T.text, 4)
        local function stepv(d)
            local cur = ED.round_to((o.get and o.get()) or mp.get_property_number(prop) or 0, o.dec)
            local nv = ED.round_to(C.clamp(cur + d * o.step, o.min, o.max), o.dec)
            if o.set then o.set(nv) else mp.set_property_number(prop, nv) end
        end
        btn({ x = cx0, y = ry - 15 * sc, w = 34 * sc, h = 30 * sc }, "-", 20 * sc, function() stepv(-1) end, "st:" .. prop .. "-m")
        local fr = { x = cx0 + 42 * sc, y = ry - 15 * sc, w = 92 * sc, h = 30 * sc,
                     kind = "button", id = "val:" .. prop, prop = prop, o = o, close = false,
                     run = function() ED.begin(prop, o) end }
        addhit(fr)
        if st.edit and st.edit.prop == prop then
            D.shape(D.path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
            local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
            D.text(fr.x + fr.w / 2, ry, st.edit.buf .. caret, 16 * sc, T.accent, 5, 0, true)
        else
            D.shape(D.path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.accent, hov(fr) and 218 or 238)
            local cur = (o.get and o.get()) or mp.get_property_number(prop) or 0
            D.text(fr.x + fr.w / 2, ry, disp(cur), 16 * sc, T.text, 5, 0, true)
        end
        btn({ x = cx0 + 142 * sc, y = ry - 15 * sc, w = 34 * sc, h = 30 * sc }, "+", 20 * sc, function() stepv(1) end, "st:" .. prop .. "-p")
        if note then D.text(cx0 + 190 * sc, ry, note, 13 * sc, T.dim, 4) end
        cy = cy + rh + 4 * sc
    end

    local function action_row(label, desc, btn_label, run, id, accent_fill)
        local rh = 52 * sc
        D.text(px, cy + 16 * sc, label, 16 * sc, T.text, 4)
        D.text(px, cy + 36 * sc, desc, 13 * sc, T.dim, 4)
        local bw = math.max(120 * sc, #btn_label * 9 * sc + 32 * sc)
        btn({ x = px + pw - bw, y = cy + 9 * sc, w = bw, h = 34 * sc }, btn_label, 14 * sc, run, id, accent_fill)
        cy = cy + rh + 6 * sc
    end

    ------------------------------------------------------------------
    -- Tab contents
    ------------------------------------------------------------------
    if L.tab == "playback" then
        section("Automation")
        toggle_row("Auto-next episode", "Show Up next countdown and continue into the next season", st.autonext, function()
            st.autonext = not st.autonext; C.save_state()
        end, "st:autonext")
        toggle_row("Skip Opening button", "Offer one-click skip inside Opening / Intro chapters", st.skip_secs > 0, function()
            st.skip_secs = (st.skip_secs > 0) and 0 or 85; C.save_state()
        end, "st:skip")
        toggle_row("On-screen notifications", "Show volume, pause, speed, and seek toasts", st.notify, function()
            st.notify = not st.notify; C.save_state()
        end, "st:notify")

        cy = cy + 12 * sc
        section("History & cache")
        action_row("Clear watch history", "Removes Continue watching, watched marks, and remembered series tracks",
            "Clear history", S.clear_history, "st:clear-hist")
        action_row("Clear thumbnail cache", "Deletes cached playlist hover thumbnails from disk",
            "Clear cache", S.clear_thumb_cache, "st:clear-thumbs")

    elseif L.tab == "video" then
        section("Enhancements")
        chips_row("Quality", {
            { "Balanced", st.perf == "balanced", function() if st.perf ~= "balanced" then F.toggle_perf() end end },
            { "Max",      st.perf ~= "balanced", function() if st.perf == "balanced" then F.toggle_perf() end end },
        })
        local nk = F.neural_kind()
        toggle_row("Neural upscale", nil, nk ~= nil, function() mp.commandv("script-message", "enhance-neural") end, "st:neural")
        toggle_row("Deband", nil, F.deband_on(), function() mp.commandv("script-message", "enhance-deband") end, "st:deband")
        toggle_row("Denoise", nil, F.denoise_on(), function() mp.commandv("script-message", "enhance-denoise") end, "st:denoise")
        toggle_row("Light scrubbing", "Temporarily bypass shaders while dragging the seek bar", st.lightscrub, function()
            st.lightscrub = not st.lightscrub; C.save_state()
        end, "st:lightscrub")

        cy = cy + 8 * sc
        section("Picture  (click a number to type  |  wheel = +/-1)")
        local tx0, tx1 = px + 115 * sc, px + pw - 68 * sc
        for _, p in ipairs(PIC) do
            local prop, label = p[1], p[2]
            local ry = cy + 18 * sc
            local val = mp.get_property_number(prop) or 0
            local f = C.clamp((val + 100) / 200, 0, 1)
            local hit = { x = tx0 - 8 * sc, y = ry - 15 * sc, w = (tx1 - tx0) + 16 * sc, h = 30 * sc,
                          kind = "slider", tx0 = tx0, tx1 = tx1, min = -100, max = 100, prop = prop, o = ED.PIC,
                          set = function(v) mp.set_property_number(prop, v) end }
            addhit(hit)
            local hot_s = hov(hit) or (st.drag == "slider" and st.drag_hit and st.drag_hit.tx0 == tx0 and st.drag_hit.y == hit.y)
            local bh = (hot_s and 6 or 4) * sc
            D.text(px, ry, label, 15 * sc, T.text, 4)
            D.shape(D.path_rrect(tx0, ry - bh / 2, tx1 - tx0, bh, bh / 2), T.accent, 200)
            D.shape(D.path_rect((tx0 + tx1) / 2 - 1 * sc, ry - 6 * sc, 2 * sc, 12 * sc), T.dim, 60)
            local fx = tx0 + (tx1 - tx0) * f
            local mid = (tx0 + tx1) / 2
            D.shape(D.path_rrect(math.min(mid, fx), ry - bh / 2, math.max(bh, math.abs(fx - mid)), bh, bh / 2), T.accent, 0)
            D.shape(D.path_circle(fx, ry, 6.5 * sc), T.accent, 0)
            local fr = { x = px + pw - 56 * sc, y = ry - 14 * sc, w = 56 * sc, h = 28 * sc,
                         kind = "button", id = "val:" .. prop, prop = prop, o = ED.PIC, close = false,
                         run = function() ED.begin(prop, ED.PIC) end }
            addhit(fr)
            if st.edit and st.edit.prop == prop then
                D.shape(D.path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
                local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
                D.text(fr.x + fr.w - 8 * sc, ry, st.edit.buf .. caret, 15 * sc, T.accent, 6, 0, true)
            else
                D.shape(D.path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.accent, hov(fr) and 218 or 238)
                D.text(fr.x + fr.w - 8 * sc, ry, string.format("%d", val), 15 * sc, T.text, 6)
            end
            cy = cy + 36 * sc
        end
        btn({ x = px + pw - 110 * sc, y = y + h2 - 50 * sc, w = 110 * sc, h = 32 * sc }, "Reset picture", 14 * sc, function()
            for _, p in ipairs(PIC) do mp.set_property_number(p[1], 0) end
        end, "st:pic-reset")

    elseif L.tab == "subtitles" then
        local s = st.subs
        local function setsub(k, v)
            s[k] = v
            local ok = F.apply_subs_style()
            if k == "box" and v and not ok then C.toast("Background box needs a newer mpv", 2) end
            C.save_state()
        end
        section("Typography & layout")
        stepper_row("Size", "sub-scale", ED.SCALE, function(v) return string.format("%.2fx", v) end, "wheel = +/-0.05")
        stepper_row("Position", "sub-pos", ED.SUBPOS, function(v) return string.format("%d", math.floor(v + 0.5)) end, "100 = bottom")
        local sf = s.font or "Default"
        chips_row("Font", {
            { "Default",   sf == "Default",   function() setsub("font", "Default") end },
            { "Segoe UI",  sf == "Segoe UI",  function() setsub("font", "Segoe UI") end },
            { "Trebuchet", sf == "Trebuchet", function() setsub("font", "Trebuchet") end },
            { "Arial",     sf == "Arial",     function() setsub("font", "Arial") end },
            { "Verdana",   sf == "Verdana",   function() setsub("font", "Verdana") end },
        }, 135 * sc)
        chips_row("Color", {
            { "White",  s.color == "White",  function() setsub("color", "White") end },
            { "Yellow", s.color == "Yellow", function() setsub("color", "Yellow") end },
            { "Gray",   s.color == "Gray",   function() setsub("color", "Gray") end },
        })
        chips_row("Outline", {
            { "Thin",   s.outline == "Thin",   function() setsub("outline", "Thin") end },
            { "Normal", s.outline == "Normal", function() setsub("outline", "Normal") end },
            { "Thick",  s.outline == "Thick",  function() setsub("outline", "Thick") end },
        })
        chips_row("Background", {
            { "Off", not s.box,     function() setsub("box", false) end },
            { "Box", s.box == true, function() setsub("box", true) end },
        })
        chips_row("Styled subs", {
            { "Keep look", not s.override,     function() setsub("override", false) end },
            { "Override",  s.override == true, function() setsub("override", true) end },
        })
        D.text(px, y + h2 - 34 * sc, "Override also restyles ASS (anime) subtitles", 13 * sc, T.dim, 4)
        btn({ x = px + pw - 110 * sc, y = y + h2 - 50 * sc, w = 110 * sc, h = 32 * sc }, "Reset", 14 * sc, function()
            st.subs = { scale = 1, pos = 100, color = "White", outline = "Normal", box = false, override = false, font = "Default" }
            F.apply_subs(); C.save_state()
        end, "st:subs-reset")

    elseif L.tab == "appearance" then
        section("Theme")
        local gap = 10 * sc
        local cw = (pw - (#cfg.THEMES - 1) * gap) / #cfg.THEMES
        local ch = 54 * sc
        for i, th in ipairs(cfg.THEMES) do
            local r = {
                x = px + (i - 1) * (cw + gap), y = cy, w = cw, h = ch,
                kind = "button", id = "st:theme:" .. i, close = false,
                run = function() st.theme = i; C.apply_theme(i); C.save_state() end,
            }
            addhit(r)
            local act = (st.theme == i)
            local hv = hov(r)
            D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 12 * sc), C.bgr(th.bg), 0x10,
                    act and { w = 1.8 * sc, color = T.accent, alpha = 0 }
                        or { w = 1 * sc, color = hv and T.accent or T.line, alpha = hv and 40 or 140 })
            D.shape(D.path_circle(r.x + 22 * sc, r.y + r.h / 2, 8 * sc), C.bgr(th.accent), 0)
            D.text(r.x + 40 * sc, r.y + r.h / 2, th.name, 15 * sc, C.bgr(th.text), 4, 0, act)
        end
        cy = cy + ch + 18 * sc

        section("Controls & bar")
        chips_row("Mini bar", {
            { "Windowed", st.mini_mode == "windowed", function() st.mini_mode = "windowed"; C.save_state() end },
            { "Always",   st.mini_mode == "always",   function() st.mini_mode = "always";   C.save_state() end },
            { "Off",      st.mini_mode == "off",      function() st.mini_mode = "off";      C.save_state() end },
        })
        local function setter(k) return function(v) st.ui[k] = v; F.apply_ui(); C.save_state() end end
        stepper_row("Hide after", "ui:hide",
            { min = 1, max = 10, step = 0.5, dec = 1, maxdigits = 3, get = function() return st.ui.hide end, set = setter("hide") },
            function(v) return string.format("%.1f s", v) end)
        stepper_row("Transparency", "ui:trans",
            { min = 0, max = 90, step = 5, dec = 0, maxdigits = 2, get = function() return st.ui.trans end, set = setter("trans") },
            function(v) return string.format("%d %%", v) end)
        stepper_row("Pill width", "ui:width",
            { min = 55, max = 90, step = 1, dec = 0, maxdigits = 2, get = function() return st.ui.width end, set = setter("width") },
            function(v) return string.format("%d %%", v) end, "min ensures buttons fit")

        btn({ x = px + pw - 110 * sc, y = y + h2 - 50 * sc, w = 110 * sc, h = 32 * sc }, "Reset", 14 * sc, function()
            st.ui = { hide = 3, trans = 23, width = 55 }
            st.mini_mode = "windowed"
            F.apply_ui(); C.save_state()
        end, "st:ui-reset")

    elseif L.tab == "shortcuts" then
        D.text(px + pw - 36 * sc, y + 34 * sc,
               st.capture and "Esc cancels" or "click an action to change its key  |  wheel to scroll",
               13 * sc, T.dim, 6)
        local row_h = 31 * sc
        local cf = st.conflict
        local strip_h = cf and 80 * sc or 0
        local foot_h = 46 * sc
        local avail = (y + h2 - foot_h - strip_h - 10 * sc) - cy
        local vis = math.max(5, math.floor(avail / row_h))
        vis = math.min(vis, #cfg.SHORTCUTS)
        L.scroll = C.clamp(math.floor(L.scroll or 0), 0, math.max(0, #cfg.SHORTCUTS - vis))
        local y0 = cy
        for i = 1, vis do
            local a = cfg.SHORTCUTS[L.scroll + i]
            local ry = y0 + (i - 1) * row_h + row_h / 2
            if a.group then
                D.text(px, ry + 3 * sc, a.group:upper(), 12 * sc, T.accent, 4, 0, true)
            else
                local r = { x = px - 8 * sc, y = ry - row_h / 2 + 2 * sc, w = pw + 16 * sc, h = row_h - 4 * sc,
                            kind = "button", id = "key:" .. a.id, close = false,
                            run = function() if KB.start_capture then KB.start_capture(a.id) end end }
                addhit(r)
                local capt = st.capture == a.id
                if capt then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 8 * sc), T.accent, 215)
                elseif hov(r) then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 8 * sc), T.accent, 232) end
                D.text(px, ry, a.label, 15 * sc, capt and T.accent or T.text, 4, 0, capt)
                local kl = capt and "Press a key..." or C.key_label(C.key_of(a))
                local kw = math.max(44 * sc, #kl * 9.2 * sc + 20 * sc)
                local kx = px + pw - kw
                if capt then
                    D.shape(D.path_rrect(kx, ry - 11 * sc, kw, 22 * sc, 6 * sc), T.bg, 0,
                            { w = 1.6 * sc, color = T.accent, alpha = 0 })
                else
                    D.shape(D.path_rrect(kx, ry - 11 * sc, kw, 22 * sc, 6 * sc), T.accent, 225,
                            { w = 1 * sc, color = T.line, alpha = 120 })
                end
                D.text(kx + kw / 2, ry, kl, 13 * sc, capt and T.accent or T.text, 5, 0, true)
                if not capt and C.key_of(a) ~= a.key then
                    D.shape(D.path_circle(px + #a.label * 8.2 * sc + 10 * sc, ry, 3 * sc), T.accent, 0)
                    local rr = { x = kx - 32 * sc, y = ry - 12 * sc, w = 24 * sc, h = 24 * sc,
                                 kind = "button", id = "rst:" .. a.id, close = false,
                                 run = function() KB.reset_action(a.id) end }
                    addhit(rr)
                    local hr = hov(rr)
                    if hr then D.shape(D.path_rrect(rr.x, rr.y, rr.w, rr.h, 6 * sc), T.accent, 215) end
                    D.text(rr.x + rr.w / 2, ry, "x", 13 * sc, hr and T.accent or T.dim, 5, 0, true)
                end
            end
        end
        if L.scroll > 0 then
            local cx2 = px + pw / 2
            D.shape(D.path_poly({ { cx2 - 6 * sc, y0 - 2 * sc }, { cx2 + 6 * sc, y0 - 2 * sc }, { cx2, y0 - 9 * sc } }), T.dim, 0)
        end
        if L.scroll + vis < #cfg.SHORTCUTS then
            local cx2 = px + pw / 2
            local yb = y + h2 - foot_h - strip_h - 4 * sc
            D.shape(D.path_poly({ { cx2 - 6 * sc, yb - 7 * sc }, { cx2 + 6 * sc, yb - 7 * sc }, { cx2, yb } }), T.dim, 0)
        end
        if cf then
            local sy = y + h2 - foot_h - strip_h + 6 * sc
            D.shape(D.path_rect(px, sy - 6 * sc, pw, 1 * sc), T.line, 120)
            D.text(px, sy + 14 * sc, C.key_label(cf.key) .. " is already used by " .. KB.action_label(cf.other) .. ".",
                   15 * sc, T.text, 4, 0, true)
            local old = cf.old and C.key_label(cf.old) or "no key"
            D.text(px, sy + 38 * sc, "Swap: " .. KB.action_label(cf.other) .. " gets " .. old, 13 * sc, T.dim, 4)
            btn({ x = px + pw - 196 * sc, y = sy + 20 * sc, w = 92 * sc, h = 32 * sc }, "Swap", 14 * sc,
                function() KB.resolve_conflict(true) end, "cf-swap", true)
            btn({ x = px + pw - 96 * sc, y = sy + 20 * sc, w = 96 * sc, h = 32 * sc }, "Cancel", 14 * sc,
                function() KB.resolve_conflict(false) end, "cf-cancel")
        end
        do
            local fy = y + h2 - 44 * sc
            local changed = 0
            for _, a in ipairs(cfg.SHORTCUTS) do if a.id and C.key_of(a) ~= a.key then changed = changed + 1 end end
            D.text(px, fy + 14 * sc,
                   changed > 0 and (changed .. " changed  |  x resets one") or "All keys are default", 13 * sc, T.dim, 4)
            if changed > 0 then
                btn({ x = px + pw - 110 * sc, y = fy - 2 * sc, w = 110 * sc, h = 32 * sc }, "Reset all", 14 * sc,
                    function() KB.reset_all() end, "keys-reset-all")
            end
        end

    elseif L.tab == "about" then
        local UP = C.UP
        section("Satori")
        D.text(px, cy + 14 * sc, "Satori  " .. cfg.VERSION, 18 * sc, T.text, 4, 0, true)
        D.text(px, cy + 36 * sc, "Floating controls, neural upscaling, and playlist drawer for mpv on Windows.", 13 * sc, T.dim, 4)
        cy = cy + 56 * sc

        section("Updates")
        local uf = st.update_freq or "daily"
        local function set_uf(v) st.update_freq = v; C.save_state() end
        chips_row("Auto-check", {
            { "Off",      uf == "off",    function() set_uf("off") end },
            { "Daily",    uf == "daily",  function() set_uf("daily") end },
            { "Weekly",   uf == "weekly", function() set_uf("weekly") end },
            { "5 opens",  uf == "5",      function() set_uf("5") end },
            { "10 opens", uf == "10",     function() set_uf("10") end },
        }, 125 * sc)
        local ustat = "Current version: " .. cfg.VERSION
        if UP.state == "checking" then ustat = "Checking GitHub for updates..."
        elseif UP.state == "up_to_date" then ustat = "Up to date (" .. cfg.VERSION .. ")"
        elseif UP.state == "available" and UP.latest then ustat = "Update available: " .. UP.latest.tag
        elseif UP.state == "updating" then ustat = "Downloading & installing update..."
        elseif UP.state == "updated" and UP.latest then ustat = "Updated to " .. UP.latest.tag .. " - restart mpv to apply"
        elseif UP.state == "error" then ustat = UP.err or "Could not check for updates" end
        D.text(px, cy + 16 * sc, ustat, 14 * sc,
               (UP.state == "available" or UP.state == "updated") and T.accent or T.dim, 4, 0, UP.state == "available")
        if UP.state == "available" then
            btn({ x = px + pw - 238 * sc, y = cy, w = 114 * sc, h = 32 * sc }, "Release notes", 13 * sc,
                UP.open_notes, "st:upd-notes")
            btn({ x = px + pw - 116 * sc, y = cy, w = 116 * sc, h = 32 * sc }, "Update now", 13 * sc,
                UP.install_now, "st:upd-install", true)
        elseif UP.state == "updated" then
            btn({ x = px + pw - 224 * sc, y = cy, w = 96 * sc, h = 32 * sc }, "Later", 13 * sc,
                UP.dismiss_restart, "st:upd-later")
            btn({ x = px + pw - 120 * sc, y = cy, w = 120 * sc, h = 32 * sc }, "Restart now", 13 * sc,
                UP.restart_mpv, "st:upd-restart", true)
        elseif UP.state ~= "checking" and UP.state ~= "updating" then
            btn({ x = px + pw - 116 * sc, y = cy, w = 116 * sc, h = 32 * sc }, "Check now", 13 * sc,
                function() UP.check(true) end, "st:upd-check")
        end
        cy = cy + 48 * sc

        section("Environment")
        local mpv_ver = mp.get_property("mpv-version") or "unknown"
        local vo = mp.get_property("current-vo") or mp.get_property("vo") or "-"
        local hw = mp.get_property("hwdec-current") or mp.get_property("hwdec") or "-"
        D.text(px, cy + 12 * sc, "Player: " .. mpv_ver, 14 * sc, T.text, 4)
        D.text(px, cy + 34 * sc, "Video output: " .. vo .. "   |   Hardware decode: " .. hw, 13 * sc, T.dim, 4)
        cy = cy + 56 * sc

        section("Reset")
        if st.confirm_reset then
            local confirm_lbl = "Yes, reset all"
            local confirm_w = math.max(120 * sc, #confirm_lbl * 9 * sc + 32 * sc)
            action_row("Confirm reset all settings?",
                "Resets theme, UI, subtitles, picture, quality, and shortcuts (keeps watch history)",
                confirm_lbl, S.reset_all_settings, "st:reset-confirm", true)
            btn({ x = px + pw - confirm_w - 106 * sc, y = cy - 49 * sc, w = 96 * sc, h = 34 * sc }, "Cancel", 14 * sc,
                function() st.confirm_reset = nil end, "st:reset-cancel")
        else
            action_row("Reset all settings",
                "Restores Satori defaults for theme, UI, subtitles, picture, quality, and shortcuts",
                "Reset defaults", function() st.confirm_reset = true end, "st:reset-ask")
        end
    end
end

return S
