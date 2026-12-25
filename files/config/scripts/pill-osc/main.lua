-- main.lua - Satori floating "pill" playback controls for mpv
-- Loaded automatically by mpv from scripts/pill-osc/main.lua
-- Modules: ctx.lua, draw.lua, features.lua, playlist.lua, panels.lua, settings.lua, updater.lua, shortcuts.lua

local C = require("ctx")
require("draw")
require("features")
require("playlist")
require("panels")
require("settings")
require("updater")
require("shortcuts")

local mp, utils, st, T, cfg = C.mp, C.utils, C.st, C.T, C.cfg
local D, F, PL, P, ED, KB = C.D, C.F, C.PL, C.P, C.ED, C.KB

------------------------------------------------------------------
-- Main render loop
------------------------------------------------------------------
local function render()
    local now = mp.get_time()
    local dt = now - C.last_render
    C.last_render = now

    if C.ticker then
        local animating = st.drag ~= nil or (st.fade > 0.001 and st.fade < 0.999)
            or (st.layer_t0 ~= nil and now - st.layer_t0 < 0.3)
            or (st.pl ~= nil and now - st.pl.t0 < PL.ANIM + 0.05)
            or (st.skip_a > 0.001 and st.skip_a < 0.999)
            or (st.up_a > 0.001 and st.up_a < 0.999)
            or (st.toast ~= nil and now < st.toast.t1)
            or (st.vol_hud ~= nil and now < st.vol_hud.t1)
            or st.resume_card ~= nil
        if animating then
            C.ticker.timeout = 1 / 60
        elseif st.idle then
            C.ticker.timeout = (now - st.last_activity < 1.0) and (1 / 30) or (1 / 8)
        elseif st.fade >= 0.999 or st.up_rect ~= nil or st.stats_on then
            C.ticker.timeout = 1 / 30
        elseif st.mini_mode == "always" or (st.mini_mode == "windowed" and not mp.get_property_bool("fullscreen")) then
            C.ticker.timeout = 0.25
        else
            C.ticker.timeout = 0.5
        end
    end

    st.fhits, st.fcards = st.fhits_new, st.fcards_new
    st.fhits_new, st.fcards_new = {}, {}

    local g = D.geometry()
    if not g then
        st.fade = 0
        st.skip_rect = nil
        if C.overlay_on then C.overlay:remove(); C.overlay_on = false end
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
        D.layout_top(g, 1)
        st.hover = nil
        local fh = st.mouse_in and D.fhit_at(st.mouse_x, st.mouse_y) or nil
        if fh then st.hover = fh.id elseif D.over_top() then st.hover = D.top_hit() or "top" end
        C.ev = {}
        C.AF = nil
        D.draw_topbar(g)

        local function card(r) st.fcards_new[#st.fcards_new + 1] = r end
        local function fbutton(id, r, run) st.fhits_new[#st.fhits_new + 1] = { id = id, r = r, run = run } end

        local recent = {}
        for _, rr in ipairs(st.recent or {}) do
            if type(rr) == "table" and rr.path and #recent < 6 then recent[#recent + 1] = rr end
        end
        st.idle_recent = recent
        local rw, rh, rg = 620 * sc, 50 * sc, 8 * sc
        local block_h = 150 * sc + (#recent > 0 and (40 * sc + #recent * (rh + rg)) or 0)
        local y0 = math.max(cfg.TOPBAR_H * sc + 30 * sc, (g.h - block_h) / 2)
        local cxm = g.w / 2
        D.text(cxm, y0 + 20 * sc, "Drop a video here", 30 * sc, T.text, 5, 0, true)
        D.text(cxm, y0 + 58 * sc, "or right-click for the menu", 16 * sc, T.dim, 5)
        local ob = { x = cxm - 166 * sc, y = y0 + 84 * sc, w = 176 * sc, h = 44 * sc }
        local oh = st.hover == "f:open"
        D.shape(D.path_rrect(ob.x, ob.y, ob.w, ob.h, ob.h / 2), T.accent, oh and 0 or 40)
        D.text(ob.x + ob.w / 2, ob.y + ob.h / 2, "Open file...", 18 * sc, T.bg, 5, 0, true)
        fbutton("f:open", ob, F.open_file_dialog)
        card(ob)
        local sb = { x = cxm + 22 * sc, y = y0 + 84 * sc, w = 144 * sc, h = 44 * sc }
        local shv = st.hover == "f:settings"
        D.shape(D.path_rrect(sb.x, sb.y, sb.w, sb.h, sb.h / 2), T.bg, shv and 0x08 or cfg.BG_ALPHA,
                { w = 1.4 * sc, color = shv and T.accent or T.line, alpha = shv and 0 or 120 })
        D.text(sb.x + sb.w / 2, sb.y + sb.h / 2, "Settings", 17 * sc, shv and T.accent or T.text, 5, 0, true)
        fbutton("f:settings", sb, function() C.S.open() end)
        card(sb)
        if #recent > 0 then
            local ly = y0 + 150 * sc
            D.text(cxm - rw / 2, ly + 12 * sc, "Continue watching", 15 * sc, T.dim, 4, 0, true)
            D.text(cxm + rw / 2, ly + 12 * sc, "right-click a card for options", 13 * sc, T.dim, 6)
            for i, rr in ipairs(recent) do
                local r = { x = cxm - rw / 2, y = ly + 34 * sc + (i - 1) * (rh + rg), w = rw, h = rh }
                local id = "f:recent" .. i
                local hv = st.hover == id
                D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 12 * sc), T.bg, hv and 0x10 or cfg.BG_ALPHA, D.outline_style(sc))
                D.text(r.x + 18 * sc, r.y + r.h / 2 - 2 * sc, C.trunc(rr.title or "?", 50), 17 * sc,
                       hv and T.accent or T.text, 4, 0, true)
                local info = rr.done and "watched" or (C.fmt_time(rr.pos) .. " / " .. C.fmt_time(rr.dur))
                D.text(r.x + r.w - 18 * sc, r.y + r.h / 2 - 2 * sc, info, 15 * sc, T.dim, 6)
                local f = rr.done and 1 or C.clamp((rr.pos or 0) / math.max(1, rr.dur or 1), 0, 1)
                D.shape(D.path_rect(r.x + 18 * sc, r.y + r.h - 8 * sc, (r.w - 36 * sc), 2 * sc), T.accent, 200)
                D.shape(D.path_rect(r.x + 18 * sc, r.y + r.h - 8 * sc, math.max(1, (r.w - 36 * sc) * f), 2 * sc), T.accent, 0)
                fbutton(id, r, function()
                    st.resume = { path = rr.path, pos = rr.done and 0 or rr.pos }
                    mp.commandv("loadfile", rr.path, "replace")
                end)
                card(r)
            end
        end
        PL.want = nil
        PL.thumb_sync()
        if C.UP.restart_prompt and not (st.layer and st.layer.kind == "settings") then
            local cw, ch = 480 * sc, 56 * sc
            local cx0, cy0 = (g.w - cw) / 2, g.h - ch - 24 * sc
            local r = { x = cx0, y = cy0, w = cw, h = ch }
            card(r)
            D.shape(D.path_rrect(cx0, cy0, cw, ch, ch / 2), T.bg, 0x18, D.outline_style(sc))
            local tag = (C.UP.latest and C.UP.latest.tag) or "latest"
            D.text(cx0 + 22 * sc, cy0 + ch / 2, "Updated to " .. tag, 16 * sc, T.text, 4, 0, true)
            local b1 = { x = cx0 + cw - 238 * sc, y = cy0 + 11 * sc, w = 92 * sc, h = 34 * sc }
            local b2 = { x = cx0 + cw - 138 * sc, y = cy0 + 11 * sc, w = 122 * sc, h = 34 * sc }
            local h1, h2b = st.hover == "f:upd_later", st.hover == "f:upd_restart"
            D.shape(D.path_rrect(b1.x, b1.y, b1.w, b1.h, b1.h / 2), T.accent, h1 and 200 or 228)
            D.text(b1.x + b1.w / 2, b1.y + b1.h / 2, "Later", 14 * sc, h1 and T.accent or T.text, 5, 0, true)
            D.shape(D.path_rrect(b2.x, b2.y, b2.w, b2.h, b2.h / 2), T.accent, h2b and 0 or 45)
            D.text(b2.x + b2.w / 2, b2.y + b2.h / 2, "Restart now", 14 * sc, T.bg, 5, 0, true)
            fbutton("f:upd_later", b1, C.UP.dismiss_restart)
            fbutton("f:upd_restart", b2, C.UP.restart_mpv)
        elseif C.UP.state == "available" and C.UP.latest then
            local utxt = "Update available: " .. C.UP.latest.tag .. "  -  click to install"
            local uw, uh = #utxt * 8.4 * sc + 34 * sc, 34 * sc
            local ur = { x = (g.w - uw) / 2, y = g.h - uh - 20 * sc, w = uw, h = uh }
            local uhv = st.hover == "f:update"
            D.shape(D.path_rrect(ur.x, ur.y, ur.w, ur.h, ur.h / 2), T.bg, uhv and 0x08 or 0x24,
                    { w = 1.4 * sc, color = T.accent, alpha = uhv and 0 or 70 })
            D.text(ur.x + ur.w / 2, ur.y + ur.h / 2, utxt, 14 * sc, T.accent, 5, 0, true)
            fbutton("f:update", ur, function() C.S.open("about") end)
            card(ur)
        end
        if st.layer then P.draw_layer(g, {}) end
        if st.toast and now < st.toast.t1 then
            local note = st.toast.text
            C.AF = C.clamp(math.min(now - st.toast.t0, st.toast.t1 - now) / 0.25, 0, 1)
            local nw, nh = #note * 10.5 * sc + 44 * sc, 40 * sc
            local ny = (cfg.TOPBAR_H + 20) * sc
            D.shape(D.path_rrect((g.w - nw) / 2, ny, nw, nh, nh / 2), T.bg, 0x30, D.outline_style(sc))
            D.text(g.w / 2, ny + nh / 2, note, 19 * sc, T.accent, 5, 0, true)
            C.AF = nil
        end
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
        C.overlay.res_x, C.overlay.res_y = g.w, g.h
        C.overlay.data = table.concat(C.ev, "\n")
        C.overlay:update()
        C.overlay_on = true
        return
    end
    st.idle = false

    -- visibility + animation
    local over_pl = st.pl_rect ~= nil and st.mouse_in and C.point_in(st.pl_rect, st.mouse_x, st.mouse_y)
    local show = (now - st.last_activity < cfg.HIDE_AFTER) or D.over_pill() or D.over_layer() or over_pl
        or st.drag ~= nil or st.layer ~= nil or D.over_skip() or D.over_top()
    local step = dt / cfg.FADE_TIME
    if show then st.fade = math.min(1, st.fade + step) else st.fade = math.max(0, st.fade - step) end
    local ease = st.fade * st.fade * (3 - 2 * st.fade)
    g.py = g.py + (1 - ease) * 18 * sc
    st.geo = g
    local E = D.layout(g)
    st.E = E
    D.layout_top(g, ease)

    -- skip button fade
    local sk_i = F.skip_info()
    if sk_i then st.skip_info = sk_i end
    local sk_target = (sk_i and show) and 1 or 0
    local sstep = dt / cfg.FADE_TIME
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
    local fh = st.mouse_in and D.fhit_at(st.mouse_x, st.mouse_y) or nil
    if fh then
        st.hover = fh.id
    elseif D.over_skip() then
        st.hover = "skip"
    elseif D.over_up() then
        st.hover = D.up_btn_at(st.mouse_x, st.mouse_y) or "up"
    elseif D.over_top() then
        st.hover = D.top_hit() or "top"
    elseif D.over_pill() and not D.over_layer() then
        for id, r in pairs(E) do
            if C.point_in(r, st.mouse_x, st.mouse_y) then st.hover = id break end
        end
    end
    if st.hover ~= st.hover_prev then
        st.hover_prev = st.hover
        st.hover_t = now
    end
    do
        local lock = st.drag ~= nil or D.over_pill() or D.over_layer() or D.over_skip() or D.over_up()
        if st.wd_orig ~= "no" and lock ~= st.wd_locked then
            st.wd_locked = lock
            mp.set_property("window-dragging", lock and "no" or (st.wd_orig or "yes"))
        end
    end
    local function hot(id) return st.hover == id or st.pressed == id end
    local function hl(id)
        if hot(id) then
            local r = E[id]
            D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, st.pressed == id and 214 or 230)
        end
    end
    local function col(id) return hot(id) and T.accent or T.text end

    C.ev = {}
    C.AF = nil
    st.thumb_frame = false

    local dur = mp.get_property_number("duration")
    local pos = mp.get_property_number("time-pos")
    local frac = 0
    if dur and dur > 0 and pos then frac = C.clamp(pos / dur, 0, 1) end
    if pos and st.pre_seek_pos == nil then st.last_pos = pos end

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

    -- ---------- playlist drawer ----------
    PL.draw(g, now)
    PL.thumb_sync()

    if st.fade > 0.001 then
        D.draw_topbar(g)

        do
            local nk = F.neural_kind()
            local mode = (F.current_mode() == "anime") and "ANIME" or "LIVE"
            local label = mode .. "  |  Upscale " .. (nk and "ON" or "OFF")
            local bw2 = #label * 9.6 * sc + 26 * sc
            local by0 = st.top_rect.y + st.top_rect.h + 12 * sc
            local bx0 = st.pl_edge and math.max(18 * sc, st.pl_edge + 14 * sc) or 18 * sc
            local br = { x = bx0, y = by0, w = bw2, h = 28 * sc }
            local bhv = st.hover == "f:mode_badge"
            D.shape(D.path_rrect(bx0, by0, bw2, 28 * sc, 14 * sc), T.bg, bhv and 0x10 or cfg.BG_ALPHA,
                    bhv and { w = 1.4 * sc, color = T.accent, alpha = 30 } or D.outline_style(sc))
            D.text(bx0 + bw2 / 2, by0 + 14 * sc, label, 14 * sc, (bhv or nk) and T.accent or T.dim, 5, 0, true)
            if st.fade > 0.5 then
                st.fcards_new[#st.fcards_new + 1] = br
                st.fhits_new[#st.fhits_new + 1] = {
                    id = "f:mode_badge", r = br,
                    run = function()
                        mp.commandv("script-message", (F.current_mode() == "anime") and "enhance-live" or "enhance-anime")
                    end,
                }
            end
        end

        -- pill background
        D.shape(D.path_rrect(g.px, g.py, g.pw, g.ph, 36 * sc), T.bg, cfg.BG_ALPHA, D.outline_style(sc))

        -- seek bar
        local seek_hot = (st.hover == "seek") or st.drag == "seek"
        local bh = (seek_hot and 6 or 4) * sc
        local bw = g.sx1 - g.sx0
        D.shape(D.path_rrect(g.sx0, g.rowy1 - bh / 2, bw, bh, bh / 2), T.accent, 200)
        if dfrac > 0.0005 then
            D.shape(D.path_rrect(g.sx0, g.rowy1 - bh / 2, math.max(bh, bw * dfrac), bh, bh / 2), T.accent, 0)
        end
        if dur and dur > 0 then
            for _, c in ipairs(st.chapters or {}) do
                if c.time > 1 and c.time < dur - 1 then
                    local cx = g.sx0 + bw * (c.time / dur)
                    D.shape(D.path_rect(cx - 1.2 * sc, g.rowy1 - bh / 2 - 2 * sc, 2.4 * sc, bh + 4 * sc), T.bg, 30)
                end
            end
        end
        do
            local a_t, b_t = F.ab_state()
            if dur and dur > 0 and a_t then
                local xa = g.sx0 + bw * C.clamp(a_t / dur, 0, 1)
                if b_t then
                    local xb = g.sx0 + bw * C.clamp(b_t / dur, 0, 1)
                    D.shape(D.path_rect(xa, g.rowy1 - bh / 2 - 1 * sc, math.max(1, xb - xa), bh + 2 * sc), T.accent, 110)
                    D.shape(D.path_rect(xb - 1.2 * sc, g.rowy1 - 9 * sc, 2.4 * sc, 18 * sc), T.accent, 0)
                    D.text(xb, g.rowy1 - 16 * sc, "B", 11 * sc, T.accent, 5, 0, true)
                end
                D.shape(D.path_rect(xa - 1.2 * sc, g.rowy1 - 9 * sc, 2.4 * sc, 18 * sc), T.accent, 0)
                D.text(xa, g.rowy1 - 16 * sc, "A", 11 * sc, T.accent, 5, 0, true)
            end
        end
        do
            local k = F.bm_key()
            local list = k and st.bm[k]
            if list and dur and dur > 0 then
                for _, t in ipairs(list) do
                    local bx = g.sx0 + bw * C.clamp(t / dur, 0, 1)
                    D.shape(D.path_circle(bx, g.rowy1 - 9 * sc, 2.6 * sc), T.accent, 0)
                end
            end
        end
        if seek_hot and dur then
            D.shape(D.path_circle(g.sx0 + bw * dfrac, g.rowy1, 7 * sc), T.accent, 0)
        end

        -- time
        local ttxt = D.time_text()
        hl("time")
        D.text(E.time.x + E.time.w / 2, E.time.y + E.time.h / 2, ttxt, 21 * sc, col("time"), 5)

        -- centre buttons
        local y = g.rowy2
        local paused = mp.get_property_bool("pause")

        hl("prev")
        do
            local r = E.prev; local c = col("prev"); local s = 9 * sc
            D.shape(D.path_rect(r.cx - s - 2 * sc, y - s, 3 * sc, 2 * s), c, 0)
            D.shape(D.path_poly({ { r.cx + s, y - s }, { r.cx + s, y + s }, { r.cx - s + 5 * sc, y } }), c, 0)
        end

        if E.back then
            hl("back")
            D.text(E.back.cx, y, "-10", 19 * sc, col("back"), 5)
        end

        hl("play")
        do
            local r = E.play; local c = col("play"); local s = 12 * sc
            if paused then
                D.shape(D.path_poly({ { r.cx - 8 * sc, y - s }, { r.cx - 8 * sc, y + s }, { r.cx + 12 * sc, y } }), c, 0)
            else
                D.shape(D.path_rrect(r.cx - 9 * sc, y - s, 7 * sc, 2 * s, 1.5 * sc), c, 0)
                D.shape(D.path_rrect(r.cx + 2 * sc, y - s, 7 * sc, 2 * s, 1.5 * sc), c, 0)
            end
        end

        if E.fwd then
            hl("fwd")
            D.text(E.fwd.cx, y, "+10", 19 * sc, col("fwd"), 5)
        end

        hl("next")
        do
            local r = E.next; local c = col("next"); local s = 9 * sc
            D.shape(D.path_poly({ { r.cx - s, y - s }, { r.cx - s, y + s }, { r.cx + s - 5 * sc, y } }), c, 0)
            D.shape(D.path_rect(r.cx + s - 1 * sc, y - s, 3 * sc, 2 * s), c, 0)
        end

        -- right cluster
        hl("fs")
        do
            local r = E.fs; local c = col("fs")
            local sz, l, t = 18 * sc, 6 * sc, 2 * sc
            local x0, y0 = r.cx - sz / 2, y - sz / 2
            D.shape(D.path_rect(x0, y0, l, t), c, 0);                   D.shape(D.path_rect(x0, y0, t, l), c, 0)
            D.shape(D.path_rect(x0 + sz - l, y0, l, t), c, 0);          D.shape(D.path_rect(x0 + sz - t, y0, t, l), c, 0)
            D.shape(D.path_rect(x0, y0 + sz - t, l, t), c, 0);          D.shape(D.path_rect(x0, y0 + sz - l, t, l), c, 0)
            D.shape(D.path_rect(x0 + sz - l, y0 + sz - t, l, t), c, 0); D.shape(D.path_rect(x0 + sz - t, y0 + sz - l, t, l), c, 0)
        end

        hl("more")
        do
            local r = E.more
            local c = (hot("more") or (st.layer and st.layer.kind ~= "list")) and T.accent or T.text
            for i = -1, 1 do D.shape(D.path_circle(r.cx + i * 7 * sc, y, 2.3 * sc), c, 0) end
            local ab_a = F.ab_state()
            if st.sleep ~= nil or st.night ~= "off" or ab_a ~= nil then
                D.shape(D.path_circle(r.cx + 11 * sc, y - 10 * sc, 2.5 * sc), T.accent, 0)
            end
        end

        hl("list")
        do
            local r = E.list
            local c = (hot("list") or (st.pl and not st.pl.closing)) and T.accent or T.text
            for i = -1, 1 do
                local yy = y + i * 6 * sc
                D.shape(D.path_circle(r.cx - 7 * sc, yy, 1.7 * sc), c, 0)
                D.shape(D.path_rect(r.cx - 3 * sc, yy - 1 * sc, 12 * sc, 2 * sc), c, 0)
            end
        end

        hl("speed")
        do
            local spd = mp.get_property_number("speed") or 1
            local c = (hot("speed") or math.abs(spd - 1) > 0.001) and T.accent or T.text
            D.text(E.speed.cx, y, C.fmt_speed(spd), 17 * sc, c, 5)
        end

        local sub_on = false
        for _, t in ipairs(st.tracks or {}) do
            if t.type == "sub" and t.selected then sub_on = true end
        end
        hl("audio")
        D.text(E.audio.cx, y, "AUDIO", 15 * sc, hot("audio") and T.accent or T.text, 5, 0, true)
        hl("sub")
        D.text(E.sub.cx, y, "SUB", 15 * sc, (hot("sub") or sub_on) and T.accent or T.dim, 5, 0, true)

        -- volume slider
        local vol = mp.get_property_number("volume") or 0
        local muted = mp.get_property_bool("mute")
        local vf = C.clamp(vol / cfg.VOL_MAX, 0, 1)
        local vtarget = muted and 0 or vf
        st.disp_vol = (st.drag == "vol") and vtarget or (st.disp_vol + (vtarget - st.disp_vol) * math.min(1, dt * 30))
        if math.abs(vtarget - st.disp_vol) < 0.002 then st.disp_vol = vtarget end
        local dvf = st.disp_vol
        local vw = g.vx1 - g.vx0
        local vhot = (st.hover == "vol") or st.drag == "vol"
        local vh = (vhot and 5 or 4) * sc
        D.shape(D.path_rrect(g.vx0, y - vh / 2, vw, vh, vh / 2), T.accent, 200)
        if dvf > 0.001 then
            D.shape(D.path_rrect(g.vx0, y - vh / 2, math.max(vh, vw * dvf), vh, vh / 2), T.accent, 0)
        end
        if cfg.VOL_MAX > 100 then
            D.shape(D.path_rect(g.vx0 + vw * (100 / cfg.VOL_MAX) - 0.8 * sc, y - 5 * sc, 1.6 * sc, 10 * sc), T.dim, 60)
        end
        if vhot then
            D.shape(D.path_circle(g.vx0 + vw * dvf, y, 6 * sc), T.accent, 0)
        end

        -- volume number
        do
            local r = E.volnum
            if st.edit and st.edit.prop == "volume" then
                D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
                local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
                D.text(r.cx, y, st.edit.buf .. caret, 15 * sc, T.accent, 5, 0, true)
            else
                D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 8 * sc), T.accent, hot("volnum") and 218 or 240)
                D.text(r.cx, y, string.format("%d", math.floor(vol + 0.5)), 15 * sc,
                       muted and T.dim or (vol > 100 and T.accent or T.text), 5, 0, hot("volnum"))
            end
        end

        hl("mute")
        do
            local r = E.mute; local c = muted and T.dim or col("mute")
            local cx = r.cx - 3 * sc
            D.shape(D.path_poly({
                { cx - 9 * sc, y - 3.5 * sc }, { cx - 5 * sc, y - 3.5 * sc }, { cx + 1 * sc, y - 8 * sc },
                { cx + 1 * sc, y + 8 * sc }, { cx - 5 * sc, y + 3.5 * sc }, { cx - 9 * sc, y + 3.5 * sc } }), c, 0)
            if muted then
                D.shape(D.path_poly({
                    { cx + 4 * sc, y - 6 * sc }, { cx + 6 * sc, y - 6 * sc },
                    { cx + 13 * sc, y + 6 * sc }, { cx + 11 * sc, y + 6 * sc } }), c, 0)
            else
                local function wave(x0, hh, bulge, th)
                    D.shape(string.format(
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

        -- seek tooltip (with chapter name & thumbfast)
        if seek_hot and dur and dur > 0 then
            local f = C.clamp((st.mouse_x - g.sx0) / bw, 0, 1)
            local ht = f * dur
            local ch = D.chapter_at(ht)
            local ctitle = (ch and ch.title and ch.title ~= "") and C.trunc(C.esc(ch.title), 34) or nil
            local tw = 72 * sc
            if ctitle then tw = math.max(tw, #ctitle * 8.8 * sc + 28 * sc) end
            local th = ctitle and 46 * sc or 26 * sc
            local tx = C.clamp(st.mouse_x, g.sx0 + tw / 2, g.sx1 - tw / 2)
            local ty = g.rowy1 - 22 * sc - th / 2
            local ti = st.thumb_info
            if ti and ti.available ~= false and not ti.disabled and (tonumber(ti.width) or 0) > 0
               and not st.layer and st.fade > 0.9 and st.drag ~= "seek" then
                local iw, ih = tonumber(ti.width), tonumber(ti.height) or 0
                local bx = math.floor(C.clamp(st.mouse_x - iw / 2, 8 * sc, g.w - iw - 8 * sc))
                local by = math.floor(math.max((cfg.TOPBAR_H + 8) * sc, ty - th / 2 - 10 * sc - ih))
                D.shape(D.path_rrect(bx - 4 * sc, by - 4 * sc, iw + 8 * sc, ih + 8 * sc, 10 * sc), T.bg, 0x10,
                        D.outline_style(sc))
                local key = string.format("%.1f|%d|%d", ht, bx, by)
                if key ~= st.thumb_key then
                    st.thumb_key = key
                    mp.commandv("script-message-to", "thumbfast", "thumb", tostring(ht), tostring(bx), tostring(by))
                end
                st.thumb_shown = true
                st.thumb_frame = true
            end
            D.shape(D.path_rrect(tx - tw / 2, ty - th / 2, tw, th, 10 * sc), T.bg, 20, D.outline_style(sc))
            if ctitle then
                D.text(tx, ty - 9 * sc, ctitle, 15 * sc, T.dim, 5)
                D.text(tx, ty + 10 * sc, C.fmt_time(ht), 17 * sc, T.accent, 5, 0, true)
            else
                D.text(tx, ty, C.fmt_time(ht), 17 * sc, T.accent, 5, 0, true)
            end
        end

        -- button tooltips
        if st.hover and st.hover ~= "seek" and st.hover ~= "skip" and st.drag == nil
           and not st.layer and (now - st.hover_t) > 0.5 and E[st.hover] then
            local tip = D.tip_text(st.hover)
            if tip then
                local r = E[st.hover]
                local tw = #tip * 8.8 * sc + 28 * sc
                local th = 28 * sc
                local tx = C.clamp(r.cx, g.px + tw / 2, g.px + g.pw - tw / 2)
                local ty = g.py - 26 * sc
                D.shape(D.path_rrect(tx - tw / 2, ty - th / 2, tw, th, 10 * sc), T.bg, 20, D.outline_style(sc))
                D.text(tx, ty, tip, 15 * sc, T.text, 5)
            end
        end

        if st.hover and st.TE and st.TE[st.hover] and not st.layer and (now - st.hover_t) > 0.5 then
            local tip = D.tip_text(st.hover)
            if tip then
                local r = st.TE[st.hover]
                local tw = #tip * 8.8 * sc + 28 * sc
                local th = 28 * sc
                local tx = C.clamp(r.cx, tw / 2 + 6 * sc, g.w - tw / 2 - 6 * sc)
                local ty = r.y + r.h + 22 * sc
                D.shape(D.path_rrect(tx - tw / 2, ty - th / 2, tw, th, 10 * sc), T.bg, 20, D.outline_style(sc))
                D.text(tx, ty, tip, 15 * sc, T.text, 5)
            end
        end

        if st.hover and st.hover:sub(1, 2) == "f:" and not st.layer and st.drag == nil and (now - st.hover_t) > 0.5 then
            local tip = D.tip_text(st.hover)
            if tip and fh and fh.r then
                local r = fh.r
                local tw = #tip * 8.4 * sc + 26 * sc
                local th = 26 * sc
                local tx = C.clamp(r.x + r.w / 2, tw / 2 + 8 * sc, g.w - tw / 2 - 8 * sc)
                local ty = r.y + r.h + 18 * sc
                D.shape(D.path_rrect(tx - tw / 2, ty - th / 2, tw, th, 9 * sc), T.bg, 20, D.outline_style(sc))
                D.text(tx, ty, tip, 14 * sc, T.text, 5)
            end
        end

        if st.layer then
            P.draw_layer(g, E)
        end
    end

    -- mini progress line
    local mini_ok = (st.mini_mode == "always")
        or (st.mini_mode == "windowed" and not mp.get_property_bool("fullscreen"))
    if mini_ok and st.fade < 0.999 and dur and dur > 0 then
        C.AF = 1 - st.fade
        local bw3 = g.w
        D.shape(D.path_rect(0, g.h - 3 * sc, bw3, 3 * sc), "FFFFFF", 150)
        D.shape(D.path_rect(0, g.h - 3 * sc, math.max(1, bw3 * dfrac), 3 * sc), T.accent, 0)
        C.AF = nil
    end

    -- skip button
    if st.skip_rect then
        C.AF = st.skip_a
        local r = st.skip_rect
        local hovr = (st.hover == "skip")
        D.shape(D.path_rrect(r.x, r.y, r.w, r.h, r.h / 2), T.bg, hovr and 0x10 or cfg.BG_ALPHA,
                { w = 1.8 * sc, color = T.accent, alpha = hovr and 0 or 70 })
        local ix = r.x + 30 * sc
        D.shape(D.path_poly({ { ix, r.y + r.h / 2 - 7 * sc }, { ix, r.y + r.h / 2 + 7 * sc }, { ix + 11 * sc, r.y + r.h / 2 } }), T.accent, 0)
        D.shape(D.path_poly({ { ix + 10 * sc, r.y + r.h / 2 - 7 * sc }, { ix + 10 * sc, r.y + r.h / 2 + 7 * sc }, { ix + 21 * sc, r.y + r.h / 2 } }), T.accent, 0)
        D.text(r.x + 60 * sc, r.y + r.h / 2, st.skip_info.label, 20 * sc, hovr and T.accent or T.text, 4, 0, true)
        C.AF = nil
    end

    -- Resume card (shifts to top-center when a popup layer is open so it never overlaps Quick Tools / menus)
    if st.resume_card and not (st.layer and st.layer.kind == "settings") then
        local rc = st.resume_card
        local left = rc.until_t - now
        if left <= 0 then
            st.resume_card = nil
        else
            C.AF = C.clamp(math.min(now - rc.t0, left) / 0.25, 0, 1)
            local cw, ch = 500 * sc, 58 * sc
            local cx0 = (g.w - cw) / 2
            local cy0 = st.layer and ((cfg.TOPBAR_H + 18) * sc) or (g.base_py - 18 * sc - ch)
            local r = { x = cx0, y = cy0, w = cw, h = ch }
            st.fcards_new[#st.fcards_new + 1] = r
            D.shape(D.path_rrect(cx0, cy0, cw, ch, ch / 2), T.bg, 0x20, D.outline_style(sc))
            D.text(cx0 + 24 * sc, cy0 + ch / 2, "Resumed at " .. C.fmt_time(rc.pos), 17 * sc, T.text, 4, 0, true)
            local b1 = { x = cx0 + cw - 290 * sc, y = cy0 + 12 * sc, w = 120 * sc, h = 34 * sc }
            local b2 = { x = cx0 + cw - 160 * sc, y = cy0 + 12 * sc, w = 140 * sc, h = 34 * sc }
            local h1, h2b = st.hover == "f:res_start", st.hover == "f:res_cont"
            D.shape(D.path_rrect(b1.x, b1.y, b1.w, b1.h, b1.h / 2), T.accent, h1 and 200 or 228)
            D.text(b1.x + b1.w / 2, b1.y + b1.h / 2, "Start over", 15 * sc, h1 and T.accent or T.text, 5, 0, true)
            D.shape(D.path_rrect(b2.x, b2.y, b2.w, b2.h, b2.h / 2), T.accent, h2b and 0 or 45)
            D.text(b2.x + b2.w / 2, b2.y + b2.h / 2, "Continue (" .. math.ceil(left) .. ")", 15 * sc, T.bg, 5, 0, true)
            st.fhits_new[#st.fhits_new + 1] = { id = "f:res_start", r = b1, run = function()
                st.resume_card = nil
                st.quiet_seek_until = mp.get_time() + 1.5
                mp.commandv("seek", "0", "absolute+exact")
            end }
            st.fhits_new[#st.fhits_new + 1] = { id = "f:res_cont", r = b2, run = function() st.resume_card = nil end }
            C.AF = nil
        end
    end

    -- Restart-after-update card (if Settings was closed while downloading)
    if C.UP.restart_prompt and not (st.layer and st.layer.kind == "settings") and not st.resume_card then
        C.AF = 1
        local cw, ch = 480 * sc, 56 * sc
        local cx0 = (g.w - cw) / 2
        local cy0 = st.layer and ((cfg.TOPBAR_H + 18) * sc) or (g.base_py - 18 * sc - ch)
        local r = { x = cx0, y = cy0, w = cw, h = ch }
        st.fcards_new[#st.fcards_new + 1] = r
        D.shape(D.path_rrect(cx0, cy0, cw, ch, ch / 2), T.bg, 0x18, D.outline_style(sc))
        local tag = (C.UP.latest and C.UP.latest.tag) or "latest"
        D.text(cx0 + 22 * sc, cy0 + ch / 2, "Updated to " .. tag, 16 * sc, T.text, 4, 0, true)
        local b1 = { x = cx0 + cw - 238 * sc, y = cy0 + 11 * sc, w = 92 * sc, h = 34 * sc }
        local b2 = { x = cx0 + cw - 138 * sc, y = cy0 + 11 * sc, w = 122 * sc, h = 34 * sc }
        local h1, h2b = st.hover == "f:upd_later", st.hover == "f:upd_restart"
        D.shape(D.path_rrect(b1.x, b1.y, b1.w, b1.h, b1.h / 2), T.accent, h1 and 200 or 228)
        D.text(b1.x + b1.w / 2, b1.y + b1.h / 2, "Later", 14 * sc, h1 and T.accent or T.text, 5, 0, true)
        D.shape(D.path_rrect(b2.x, b2.y, b2.w, b2.h, b2.h / 2), T.accent, h2b and 0 or 45)
        D.text(b2.x + b2.w / 2, b2.y + b2.h / 2, "Restart now", 14 * sc, T.bg, 5, 0, true)
        st.fhits_new[#st.fhits_new + 1] = { id = "f:upd_later", r = b1, run = C.UP.dismiss_restart }
        st.fhits_new[#st.fhits_new + 1] = { id = "f:upd_restart", r = b2, run = C.UP.restart_mpv }
        C.AF = nil
    end

    -- Up next card
    local up = nil
    local sleep_eof = st.sleep and st.sleep.mode == "eof"
    if st.autonext and not sleep_eof and not st.up_cancel and not st.up_fired and st.drag == nil and dur and dur > 120 and pos then
        local a_t, b_t = F.ab_state()
        local lf = mp.get_property("loop-file") or "no"
        local remaining = dur - pos
        if not (a_t and b_t) and (lf == "no" or lf == "false") and remaining <= cfg.UPNEXT_SECS and remaining >= -1 then
            local n = PL.next_episode()
            if n then up = { n = n, remaining = math.max(0, remaining) } end
        end
    end
    if up and (up.remaining <= 0.35 or mp.get_property_bool("eof-reached")) then
        PL.upnext_fire()
        up = nil
    end
    if up then
        st.up_a = math.min(1, st.up_a + dt / 0.3)
        C.AF = st.up_a
        local cw, ch = 380 * sc, 112 * sc
        local cx0 = g.w - 48 * sc - cw
        local cy0 = g.base_py + g.ph - ch
        st.up_rect = { x = cx0, y = cy0, w = cw, h = ch }
        D.shape(D.path_rrect(cx0, cy0, cw, ch, 20 * sc), T.bg, 0x20, D.outline_style(sc))
        D.text(cx0 + 20 * sc, cy0 + 22 * sc, "Up next  -  playing in " .. math.ceil(up.remaining) .. " s",
               14 * sc, T.dim, 4, 0, true)
        D.text(cx0 + 20 * sc, cy0 + 48 * sc, C.trunc(up.n.name or "", 30), 19 * sc, T.text, 4, 0, true)
        local by = cy0 + ch - 46 * sc
        st.up_play_r = { x = cx0 + 20 * sc, y = by, w = 150 * sc, h = 32 * sc }
        st.up_cancel_r = { x = cx0 + 182 * sc, y = by, w = 110 * sc, h = 32 * sc }
        local pr, cr = st.up_play_r, st.up_cancel_r
        local hp, hc = st.hover == "up_play", st.hover == "up_cancel"
        D.shape(D.path_rrect(pr.x, pr.y, pr.w, pr.h, 16 * sc), T.accent, hp and 0 or 45)
        D.text(pr.x + pr.w / 2, pr.y + pr.h / 2, "Play now", 16 * sc, T.bg, 5, 0, true)
        D.shape(D.path_rrect(cr.x, cr.y, cr.w, cr.h, 16 * sc), T.accent, hc and 200 or 228)
        D.text(cr.x + cr.w / 2, cr.y + cr.h / 2, "Cancel", 16 * sc, hc and T.accent or T.text, 5, 0, true)
        local f = C.clamp(1 - up.remaining / cfg.UPNEXT_SECS, 0, 1)
        local bw4 = cw - 40 * sc
        D.shape(D.path_rect(cx0 + 20 * sc, cy0 + ch - 8 * sc, bw4, 2.5 * sc), T.accent, 200)
        D.shape(D.path_rect(cx0 + 20 * sc, cy0 + ch - 8 * sc, math.max(1, bw4 * f), 2.5 * sc), T.accent, 0)
        C.AF = nil
    else
        st.up_a = 0
        st.up_rect, st.up_play_r, st.up_cancel_r = nil, nil, nil
    end

    -- toast + hold badge
    local note = nil
    local nf = 1
    if st.cmp_active then
        note = "ORIGINAL" .. (st.cmp_stay and "  (Tab to return)" or "")
    elseif st.holding then
        note = ">> " .. C.fmt_speed(cfg.HOLD_SPEED)
    elseif st.toast then
        if now < st.toast.t1 then
            note = st.toast.text
            nf = C.clamp(math.min(now - st.toast.t0, st.toast.t1 - now) / 0.25, 0, 1)
        else
            st.toast = nil
        end
    end
    if note then
        C.AF = nf
        local nw = #note * 10.5 * sc + 44 * sc
        local nh = 40 * sc
        local ny = (cfg.TOPBAR_H + 20) * sc
        D.shape(D.path_rrect((g.w - nw) / 2, ny, nw, nh, nh / 2), T.bg, 0x30, D.outline_style(sc))
        D.text(g.w / 2, ny + nh / 2, note, 19 * sc, T.accent, 5, 0, true)
        C.AF = nil
    end

    -- hide thumbfast when not hovering seek bar
    if st.thumb_shown and not st.thumb_frame then
        st.thumb_shown, st.thumb_key = false, nil
        mp.commandv("script-message-to", "thumbfast", "clear")
    end

    -- volume HUD
    local hud = false
    if st.vol_hud then
        if now < st.vol_hud.t1 then
            hud = true
            C.AF = C.clamp(math.min(now - st.vol_hud.t0, st.vol_hud.t1 - now) / 0.2, 0, 1)
            local vol = mp.get_property_number("volume") or 0
            local muted = mp.get_property_bool("mute")
            local hw, hh = 270 * sc, 44 * sc
            local hx, hy = g.w - 44 * sc - hw, (cfg.TOPBAR_H + 16) * sc
            D.shape(D.path_rrect(hx, hy, hw, hh, hh / 2), T.bg, 0x30, D.outline_style(sc))
            D.text(hx + 22 * sc, hy + hh / 2, muted and "Muted" or "Volume", 16 * sc,
                   muted and T.dim or T.text, 4, 0, true)
            local bx0, bx1 = hx + 112 * sc, hx + hw - 72 * sc
            local b5 = 5 * sc
            D.shape(D.path_rrect(bx0, hy + hh / 2 - b5 / 2, bx1 - bx0, b5, b5 / 2), T.accent, 200)
            local f = muted and 0 or C.clamp(vol / cfg.VOL_MAX, 0, 1)
            if f > 0.001 then
                D.shape(D.path_rrect(bx0, hy + hh / 2 - b5 / 2, math.max(b5, (bx1 - bx0) * f), b5, b5 / 2), T.accent, 0)
            end
            D.text(hx + hw - 20 * sc, hy + hh / 2, string.format("%d%%", math.floor(vol + 0.5)),
                   18 * sc, T.accent, 6, 0, true)
            C.AF = nil
        else
            st.vol_hud = nil
        end
    end

    -- stats badge
    if st.stats_on then
        C.AF = 1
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
        local nk = F.neural_kind()
        local lines = {
            string.format("%dx%d -> %dp   %s fps (rendering %s)", sw_, sh_, g.h,
                cfps and string.format("%.2f", cfps) or "-", rfps and string.format("%.1f", rfps) or "-"),
            string.format("Dropped: decoder %d, display %d   A/V sync: %s", dd, vd,
                avs and string.format("%+.3f s", avs) or "-"),
            string.format("Decoder: %s (%s)   Video bitrate: %s",
                (hw == "no" or hw == "") and "software" or ("hardware " .. hw), vfmt,
                vb and string.format("%.1f Mbps", vb / 1e6) or "-"),
            string.format("Mode: %s   Neural %s%s   Deband %s   Denoise %s",
                (F.current_mode() == "anime") and "ANIME" or "LIVE", nk and "ON" or "OFF",
                nk and ((nk == "anime") and " (ArtCNN)" or " (FSRCNNX)") or "",
                F.deband_on() and "ON" or "OFF", F.denoise_on() and "ON" or "OFF"),
        }
        local maxlen = 0
        for _, l in ipairs(lines) do maxlen = math.max(maxlen, #l) end
        local cw = maxlen * 8.4 * sc + 36 * sc
        local chh = #lines * 24 * sc + 22 * sc
        local cx0, cy0 = g.w - 44 * sc - cw, (cfg.TOPBAR_H + 76) * sc
        D.shape(D.path_rrect(cx0, cy0, cw, chh, 16 * sc), T.bg, 0x30, D.outline_style(sc))
        for i, l in ipairs(lines) do
            D.text(cx0 + 18 * sc, cy0 + 11 * sc + (i - 0.5) * 24 * sc, l, 15 * sc,
                   (i == 4) and T.accent or T.text, 4)
        end
        C.AF = nil
    end

    -- block mpv window dragging over controls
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

    -- push to screen
    if #C.ev == 0 then
        if C.overlay_on then C.overlay:remove(); C.overlay_on = false end
        return
    end
    local only_mini = st.fade <= 0.001 and not st.skip_rect and not note and not hud and not up
        and not st.resume_card
    if only_mini and C.overlay_on and now - st.last_mini < 0.2 then return end
    if only_mini then st.last_mini = now end

    C.overlay.res_x = g.w
    C.overlay.res_y = g.h
    C.overlay.data = table.concat(C.ev, "\n")
    C.overlay:update()
    C.overlay_on = true
end

------------------------------------------------------------------
-- Interaction
------------------------------------------------------------------
local function pill_hit()
    if not D.over_pill() then return nil end
    for id, r in pairs(st.E) do
        if C.point_in(r, st.mouse_x, st.mouse_y) then return id end
    end
    return nil
end

local function layer_hit(x, y)
    local L = st.layer
    if not L or not L.hits then return nil end
    for i = #L.hits, 1, -1 do
        if C.point_in(L.hits[i], x, y) then return L.hits[i] end
    end
    return nil
end

local function ui_over()
    return D.over_pill() or D.over_layer() or D.over_skip() or D.over_up() or D.over_top() or D.over_fcard()
end

local scrub
scrub = function(f)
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
    local f = C.clamp((st.mouse_x - g.sx0) / (g.sx1 - g.sx0), 0, 1)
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
    local f = C.clamp((st.mouse_x - g.vx0) / (g.vx1 - g.vx0), 0, 1)
    mp.commandv("set", "volume", tostring(math.floor(f * cfg.VOL_MAX + 0.5)))
    if mp.get_property_bool("mute") then mp.commandv("set", "mute", "no") end
end

local function apply_slider(h)
    local f = C.clamp((st.mouse_x - h.tx0) / (h.tx1 - h.tx0), 0, 1)
    local v = math.floor(h.min + f * (h.max - h.min) + 0.5)
    if math.abs(v) <= 3 then v = 0 end
    h.set(v)
end

local function do_skip()
    local info = st.skip_info
    st.quiet_seek_until = mp.get_time() + 1.5
    if info and info.abs then
        mp.commandv("seek", tostring(info.abs), "absolute+exact")
        C.toast("Skipped " .. info.label:sub(6), 1.4)
    else
        mp.commandv("seek", tostring(st.skip_secs), "relative+exact")
        C.toast("Skipped " .. st.skip_secs .. " s", 1.4)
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
        C.toast(on and "Always on top" or "Normal window", 1.2)
    end
end

local function activate(id)
    if id == "play" then mp.commandv("cycle", "pause")
    elseif id == "prev" then PL.step_episode(-1)
    elseif id == "next" then PL.step_episode(1)
    elseif id == "back" then mp.commandv("seek", "-10")
    elseif id == "fwd" then mp.commandv("seek", "10")
    elseif id == "mute" then mp.commandv("cycle", "mute")
    elseif id == "fs" then mp.commandv("cycle", "fullscreen")
    elseif id == "volnum" then ED.begin("volume", ED.VOL)
    elseif id == "time" then
        st.time_mode = (st.time_mode == "remaining") and "elapsed" or "remaining"
        C.save_state()
    elseif id == "more" then P.toggle_tools()
    elseif id == "list" then PL.toggle()
    elseif id == "sub" or id == "audio" or id == "speed" then P.open_list(id, id)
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
    st.hold_timer = mp.add_timeout(cfg.HOLD_DELAY, function()
        st.hold_timer = nil
        st.prev_speed = mp.get_property_number("speed") or 1
        st.holding = true
        mp.set_property_number("speed", cfg.HOLD_SPEED)
    end)
end

local function on_down()
    C.activity()
    local x, y = st.mouse_x, st.mouse_y
    st.pressed, st.press_hit, st.drag, st.drag_hit, st.swallow = nil, nil, nil, nil, false
    st.press_y = y

    if st.edit then
        local eh = layer_hit(x, y)
        if eh and eh.id == "val:" .. st.edit.prop then st.swallow = true return end
        if st.edit.prop == "volume" and pill_hit() == "volnum" then st.swallow = true return end
        ED.commit()
    end

    -- floating prompt cards (Resume / Restart) are drawn above popups, so they take click priority
    do
        local fh = D.fhit_at(x, y)
        if fh and (fh.id:sub(1, 6) == "f:res_" or fh.id:sub(1, 6) == "f:upd_") then
            st.on_ui = true
            st.pressed = fh.id
            st.fpress = fh
            return
        end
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
        if D.over_layer() then
            if st.layer.kind == "settings" and st.layer.rect then
                local r = st.layer.rect
                local now = mp.get_time()
                if y <= r.y + 58 * (st.geo and st.geo.sc or 1) and now - (st.settings_click or -10) < 0.35 then
                    st.settings_click = -10
                    st.layer.pos = nil
                    st.swallow = true
                    return
                end
                st.settings_click = now
                st.drag = "settings"
                st.drag_ox = x - r.x
                st.drag_oy = y - r.y
                st.layer.pos = { x = r.x, y = r.y }
                return
            end
            st.swallow = true
            return
        end
        local id = pill_hit()
        local was_anchor = (id ~= nil and (id == st.layer.anchor or id == st.layer.sub))
        P.close_layer()
        if was_anchor or not ui_over() then st.swallow = true return end
    end

    if D.over_skip() then
        st.pressed = "skip"; st.on_ui = true
        return
    end

    if D.over_up() then
        st.on_ui = true
        st.pressed = D.up_btn_at(x, y) or "up"
        return
    end

    do
        local fh = D.fhit_at(x, y)
        if fh then
            st.on_ui = true
            st.pressed = fh.id
            st.fpress = fh
            return
        end
        if D.over_fcard() then
            st.on_ui = true
            st.swallow = true
            return
        end
    end

    if D.over_top() then
        st.on_ui = true
        local id = D.top_hit()
        if id then st.pressed = id return end
        local now = mp.get_time()
        if now - (st.title_click or -10) < 0.35 then
            st.title_click = -10
            if mp.get_property_bool("fullscreen") then mp.set_property_bool("fullscreen", false) end
            mp.commandv("cycle", "window-maximized")
        else
            st.title_click = now
        end
        st.swallow = true
        return
    end

    if D.over_pill() then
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
            if cur.close then P.close_layer() end
            cur.run()
        end
        return
    end

    if st.pressed then
        local id = st.pressed
        st.pressed = nil
        if id == "skip" then
            if D.over_skip() then do_skip() end
        elseif id == "up_play" then
            if D.up_btn_at(st.mouse_x, st.mouse_y) == "up_play" then PL.upnext_fire() end
        elseif id == "up_cancel" then
            if D.up_btn_at(st.mouse_x, st.mouse_y) == "up_cancel" then
                st.up_cancel = true
                C.toast("Auto-next cancelled", 1.3)
            end
        elseif id == "up" then
            -- click on the card body: nothing
        elseif id:sub(1, 2) == "f:" then
            local fh = D.fhit_at(st.mouse_x, st.mouse_y)
            if fh and fh.id == id and fh.run then fh.run() end
            st.fpress = nil
        elseif id:sub(1, 3) == "tb_" then
            if D.top_hit() == id then activate_top(id) end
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
        C.activity()
        if st.drag == "seek" then
            seek_to_mouse(false)
        elseif st.drag == "vol" then
            vol_to_mouse()
        elseif st.drag == "slider" and st.drag_hit then
            apply_slider(st.drag_hit)
        elseif st.drag == "settings" and st.layer and st.layer.kind == "settings" then
            st.layer.pos = { x = pos.x - (st.drag_ox or 0), y = pos.y - (st.drag_oy or 0) }
        elseif not st.drag and st.pressed and st.pl and not st.pl.closing then
            local idx = tonumber(st.pressed:match("^f:pl(%d+)$"))
            if idx and math.abs(pos.y - (st.press_y or pos.y)) > 6 then
                st.drag, PL.drag = "pl", { from = idx }
                st.pressed, st.fpress = nil, nil
            end
        end
    end
end

local function on_wheel(dir)
    C.activity()
    if st.pl_rect and st.mouse_in and not D.over_layer() and C.point_in(st.pl_rect, st.mouse_x, st.mouse_y) then
        st.pl.scroll = (st.pl.scroll or 0) - dir * 3
        return
    end
    local L = st.layer
    if L and L.kind == "settings" and D.over_layer() then
        local h = layer_hit(st.mouse_x, st.mouse_y)
        if h and h.prop and h.o then
            local o = h.o
            local cur = ED.round_to((o.get and o.get()) or mp.get_property_number(h.prop) or 0, o.dec)
            local v = ED.round_to(C.clamp(cur + dir * o.step, o.min, o.max), o.dec)
            if o.set then o.set(v) else mp.set_property_number(h.prop, v) end
            if st.edit and st.edit.prop == h.prop then st.edit.buf, st.edit.fresh = ED.fmt(v, o.dec), false end
            return
        end
        if L.tab == "shortcuts" then
            L.scroll = (L.scroll or 0) - dir * 2
        end
        return
    end
    if L and L.kind == "delays" then
        local h = layer_hit(st.mouse_x, st.mouse_y)
        if h and h.prop and h.o then
            local o = h.o
            local cur = ED.round_to((o.get and o.get()) or mp.get_property_number(h.prop) or 0, o.dec)
            local v = ED.round_to(C.clamp(cur + dir * o.step, o.min, o.max), o.dec)
            if o.set then o.set(v) else mp.set_property_number(h.prop, v) end
            if st.edit and st.edit.prop == h.prop then st.edit.buf, st.edit.fresh = ED.fmt(v, o.dec), false end
            return
        end
    end
    if L and L.kind == "list" and D.over_layer() then
        L.scroll = (L.scroll or 0) - dir * 3
        return
    end
    if D.over_pill() and pill_hit() == "volnum" then
        local v = C.clamp(math.floor((mp.get_property_number("volume") or 0) + 0.5) + dir, 0, cfg.VOL_MAX)
        mp.set_property_number("volume", v)
        if st.edit and st.edit.prop == "volume" then st.edit.buf, st.edit.fresh = tostring(v), false end
        return
    end
    local v = C.clamp((mp.get_property_number("volume") or 0) + 2 * dir, 0, cfg.VOL_MAX)
    mp.set_property_number("volume", v)
end

------------------------------------------------------------------
-- Bindings, observers, and startup
------------------------------------------------------------------
mp.observe_property("mouse-pos", "native", on_mouse_pos)
mp.observe_property("track-list", "native", function(_, v) st.tracks = v or {} end)
mp.observe_property("chapter-list", "native", function(_, v) st.chapters = v or {} end)
mp.observe_property("pause", "bool", function(_, v)
    C.activity()
    if v == nil then return end
    if st.pause_notified == nil then st.pause_notified = v return end
    if st.pause_timer then st.pause_timer:kill() end
    st.pause_timer = mp.add_timeout(0.3, function()
        st.pause_timer = nil
        local cur = mp.get_property_bool("pause")
        if cur ~= st.pause_notified then
            st.pause_notified = cur
            if st.notify and mp.get_time() - st.loaded_at > 1.0 then
                C.toast(cur and "Paused" or "Playing", 1.0)
            end
        end
    end)
end)

mp.observe_property("volume", "number", function(_, v)
    if v == nil then return end
    if st.vol_seen == nil then st.vol_seen = v return end
    if v ~= st.vol_seen then
        st.vol_seen = v
        if mp.get_time() - st.loaded_at > 0.5 then C.show_vol() end
    end
end)

mp.observe_property("mute", "bool", function(_, v)
    if v == nil then return end
    if st.mute_seen == nil then st.mute_seen = v return end
    if v ~= st.mute_seen then
        st.mute_seen = v
        C.show_vol()
    end
end)

mp.observe_property("speed", "number", function(_, v)
    if v == nil then return end
    if st.speed_seen == nil then st.speed_seen = v return end
    if v == st.speed_seen then return end
    st.speed_seen = v
    if st.holding or mp.get_time() < st.speed_quiet then return end
    if st.notify and mp.get_time() - st.loaded_at > 1.0 then
        C.toast("Speed " .. C.fmt_speed(v), 1.2)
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
    C.toast(((d > 0) and "+" or "-") .. (a < 60 and string.format("%d s", math.floor(a + 0.5)) or C.fmt_time(a)), 1.2)
end)

mp.observe_property("fullscreen", "bool", function() C.activity() end)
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
    C.activity()
    P.close_layer()
    if st.pl and not st.pl.closing then PL.refresh() end
    st.skip_done = false
    st.drag_frac, st.hold_until, st.disp_seek = nil, nil, 0
    st.loaded_at = mp.get_time()
    st.pre_seek_pos, st.last_pos = nil, nil
    st.pause_notified = mp.get_property_bool("pause")
    end_hold()
    if st.night ~= "off" then F.apply_night() end
    st.mem_ready = false
    F.apply_memory()
    if st.mem_timer then st.mem_timer:kill() end
    st.mem_timer = mp.add_timeout(1.5, function() st.mem_ready = true end)

    st.resume_card = nil
    mp.add_timeout(0.7, function()
        local p = mp.get_property_number("time-pos")
        local d = mp.get_property_number("duration")
        if p and d and d > 60 and p > 10 and p < d - 30 then
            local t = mp.get_time()
            st.resume_card = { pos = p, t0 = t, until_t = t + 5 }
        end
    end)

    st.up_cancel, st.up_fired, st.next_ep_ready, st.next_ep = false, false, false, nil
    st.cur_file = { path = C.abs_path(mp.get_property("path")), title = mp.get_property("filename/no-ext") }
    st.prog_n = 0
    local rs = st.resume
    st.resume = nil
    if rs and rs.pos and rs.pos > 5 and st.cur_file.path and rs.path
       and (rs.path:lower():gsub("/", "\\")) == (st.cur_file.path:lower():gsub("/", "\\")) then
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
    F.record_progress()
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
        F.cmp_restore()
    end
end)

mp.observe_property("aid", "native", function() F.remember_tracks() end)
mp.observe_property("sid", "native", function() F.remember_tracks() end)

mp.add_forced_key_binding("mbtn_left", "pill-lmb", function(e)
    if e.event == "down" then on_down()
    elseif e.event == "up" then on_up()
    elseif e.event == "press" then on_down(); on_up() end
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
mp.add_key_binding("TAB", "pill-compare", F.cmp_key, { complex = true })

mp.set_key_bindings({ { "Ctrl+Alt+Shift+F24", function() end } }, "pill-area", "force")
mp.enable_key_bindings("pill-area")
mp.set_mouse_area(0, 0, 0, 0, "pill-area")

st.wd_orig = mp.get_property("window-dragging") or "yes"
st.wd_locked = false
C.ticker = mp.add_periodic_timer(1 / 30, render)

if st.night ~= "off" then F.apply_night() end

F.apply_subs()
mp.set_property_number("volume-max", cfg.VOL_MAX)
F.apply_ui()
mp.add_periodic_timer(1, F.sleep_tick)
mp.observe_property("glsl-shaders", "native", function() F.remap_shaders() end)
if st.win then
    if st.win.w and st.win.h then mp.set_property("geometry", string.format("%dx%d", st.win.w, st.win.h)) end
    if st.win.max then mp.set_property_bool("window-maximized", true) end
    if st.win.fs then mp.set_property_bool("fullscreen", true) end
end

mp.add_forced_key_binding("mbtn_right", "pill-menu", function()
    C.activity()
    st.menu_at = { x = st.mouse_x, y = st.mouse_y }
    if st.layer then P.close_layer() end
    local fh = st.mouse_in and D.fhit_at(st.mouse_x, st.mouse_y)
    local row = fh and tonumber(fh.id:match("^f:pl(%d+)$"))
    if row then PL.row_menu(row) return end
    local rec = fh and tonumber(fh.id:match("^f:recent(%d+)$"))
    if rec and st.idle_recent and st.idle_recent[rec] then P.recent_menu(st.idle_recent[rec]) return end
    P.open_list("menu")
end)

KB.apply()
C.UP.startup_check()
mp.add_periodic_timer(1, F.progress_tick)
mp.register_event("shutdown", function()
    F.record_progress()
    F.save_window()
end)
mp.observe_property("playlist-count", "number", function()
    st.next_ep_ready = false
    if st.pl and not st.pl.closing then PL.refresh(true) end
end)
mp.register_script_message("thumbfast-info", function(json)
    local t = utils.parse_json(json or "")
    if type(t) == "table" then st.thumb_info = t end
end)
