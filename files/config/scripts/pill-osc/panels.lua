-- panels.lua - Popup lists, tools/picture/delays/ui/keys/help/subs panels, and inline numeric editor

local C = require("ctx")
local mp, st, T, cfg = C.mp, C.st, C.T, C.cfg
local D, F, PL, P, ED, KB = C.D, C.F, C.PL, C.P, C.ED, C.KB

------------------------------------------------------------------
-- Inline numeric editor (Picture / Sync / UI / Subs / Volume)
------------------------------------------------------------------
ED.SCALE  = { min = 0.3,  max = 3,           step = 0.05, dec = 2, maxdigits = 3 }
ED.SUBPOS = { min = 0,    max = 150,         step = 1,    dec = 0, maxdigits = 3 }
ED.PIC    = { min = -100, max = 100,         step = 1,    dec = 0, maxdigits = 3 }
ED.DELAY  = { min = -60,  max = 60,          step = 0.1,  dec = 1, maxdigits = 4 }
ED.VOL    = { min = 0,    max = cfg.VOL_MAX, step = 1,    dec = 0, maxdigits = 3 }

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
    local val = ED.round_to(C.clamp(v, e.o.min, e.o.max), e.o.dec)
    if e.o.set then e.o.set(val) else mp.set_property_number(e.prop, val) end
    if e.prop == "volume" and val > 0 and mp.get_property_bool("mute") then
        mp.set_property_bool("mute", false)
    end
end

function ED.finish(rebind_esc)
    if not st.edit then return end
    st.edit = nil
    for _, name in ipairs(st.edit_keys or {}) do mp.remove_key_binding(name) end
    st.edit_keys = nil
    if rebind_esc and st.layer then
        mp.add_forced_key_binding("ESC", "pill-esc", P.esc_layer)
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
    if e.fresh then e.buf, e.fresh = d, false; return end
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
    local v = ED.round_to(C.clamp((tonumber(e.buf) or 0) + d * e.o.step, e.o.min, e.o.max), e.o.dec)
    e.buf, e.fresh = ED.fmt(v, e.o.dec), false
    ED.apply(v)
end

function ED.begin(prop, opts)
    if st.edit then ED.finish(true) end
    local o = opts or ED.PIC
    local cur = ED.round_to((o.get and o.get()) or mp.get_property_number(prop) or 0, o.dec)
    st.edit = { prop = prop, o = o, buf = ED.fmt(cur, o.dec), fresh = true, orig = cur }
    st.edit_keys = {}
    mp.remove_key_binding("pill-esc")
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
-- Layer navigation
------------------------------------------------------------------
function P.close_layer()
    st.conflict = nil
    st.confirm_reset = nil
    if st.capture and KB.stop_capture then KB.stop_capture(false) end
    if st.layer and (st.layer.kind == "subs" or (st.layer.kind == "settings" and st.layer.tab == "subtitles")) then
        F.capture_subs()
    end
    if st.edit then ED.finish(false) end
    if st.layer then
        st.layer = nil
        PL.sync_esc()
    end
end

function P.set_layer(L)
    if st.layer and (st.layer.kind == "subs" or (st.layer.kind == "settings" and st.layer.tab == "subtitles")) and L.kind ~= st.layer.kind then
        F.capture_subs()
    end
    if st.edit then ED.finish(false) end
    if st.capture and KB.stop_capture then KB.stop_capture(false) end
    st.conflict = nil
    st.confirm_reset = nil
    st.layer_dir = 0
    if st.layer and st.layer ~= L and L.kind ~= "settings" then
        L.prev = st.layer
        st.layer_dir = 1
    end
    st.layer_t0 = mp.get_time()
    mp.add_forced_key_binding("ESC", "pill-esc", P.esc_layer)
    L.hits = {}
    st.layer = L
end

function P.go_back()
    local L = st.layer
    if not L or not L.prev then P.close_layer() return end
    local p = L.prev
    P.close_layer()
    P.set_layer(p)
    st.layer_dir = -1
end

function P.esc_layer()
    if st.layer then
        if st.layer.prev then P.go_back() else P.close_layer() end
    elseif st.pl and not st.pl.closing then
        if st.fade > 0.5 then
            PL.toggle()
        else
            mp.set_property_bool("fullscreen", false)
        end
    end
end

------------------------------------------------------------------
-- Popup lists & tools
------------------------------------------------------------------
function P.open_list(kind, anchor)
    if st.layer and st.layer.kind == "list" and st.layer.sub == kind then
        P.close_layer()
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
                items[#items + 1] = { label = C.track_label(t), active = t.selected and true or false,
                    run = function() mp.commandv("set", "sid", tostring(t.id)) end }
            end
        end
    elseif kind == "audio" then
        title = "Audio"
        for _, t in ipairs(tracks) do
            if t.type == "audio" then
                items[#items + 1] = { label = C.track_label(t), active = t.selected and true or false,
                    run = function() mp.commandv("set", "aid", tostring(t.id)) end }
            end
        end
        if #items == 0 then
            items[1] = { label = "No audio tracks", active = false, run = function() end }
        end
        items[#items + 1] = { sep = true }
        items[#items + 1] = { label = "Output device...", active = false,
            run = function() P.open_list("audiodev", anchor) end }
    elseif kind == "audiodev" then
        title = "Audio output device"
        local cur = mp.get_property("audio-device") or "auto"
        for _, d in ipairs(mp.get_property_native("audio-device-list") or {}) do
            local name = d.name or ""
            local desc = (d.description and d.description ~= "") and d.description or name
            items[#items + 1] = {
                label = C.trunc(desc, 48),
                active = (cur == name),
                run = function()
                    mp.set_property("audio-device", name)
                    C.toast("Audio: " .. C.trunc(desc, 34), 1.6)
                end,
            }
        end
        if #items == 0 then
            items[1] = { label = "No audio devices found", active = false, run = function() end }
        end
    elseif kind == "chapters" then
        title = "Chapters"
        local pos = mp.get_property_number("time-pos") or 0
        local cur_idx = nil
        for i, c in ipairs(st.chapters or {}) do
            if (c.time or 0) <= pos + 0.5 then cur_idx = i end
        end
        for i, c in ipairs(st.chapters or {}) do
            local lbl = C.fmt_time(c.time or 0) .. "   " .. C.trunc((c.title and c.title ~= "") and c.title or ("Chapter " .. i), 38)
            items[#items + 1] = {
                label = lbl,
                active = (i == cur_idx),
                run = function()
                    st.quiet_seek_until = mp.get_time() + 1.5
                    mp.commandv("seek", tostring(c.time or 0), "absolute+exact")
                end,
            }
        end
        if #items == 0 then
            items[1] = { label = "No chapters in this video", active = false, run = function() end }
        end
    elseif kind == "speed" then
        title = "Speed"
        local cur = mp.get_property_number("speed") or 1
        for _, v in ipairs({ 0.5, 0.75, 1.0, 1.25, 1.5, 2.0 }) do
            items[#items + 1] = { label = C.fmt_speed(v), active = math.abs(cur - v) < 0.001,
                run = function() mp.commandv("set", "speed", tostring(v)) end }
        end
    elseif kind == "menu" then
        local idle = mp.get_property_bool("idle-active")
        local function add(label, run, active) items[#items + 1] = { label = label, run = run, active = active } end
        local function sep() items[#items + 1] = { sep = true } end
        if not idle then
            add(mp.get_property_bool("pause") and "Play" or "Pause", function() mp.commandv("cycle", "pause") end)
        end
        add("Open file...", F.open_file_dialog)
        if not idle then
            sep()
            add("Audio track", function() P.open_list("audio", "audio") end)
            add("Audio device", function() P.open_list("audiodev", "audio") end)
            add("Subtitles", function() P.open_list("sub", "sub") end)
            add("Second subtitle", function() P.open_list("sub2", "sub") end)
            add("Chapters", function() P.open_list("chapters", "more") end)
            add("Speed", function() P.open_list("speed", "speed") end)
            sep()
            add("Playlist", function() PL.toggle() end, st.pl ~= nil and not st.pl.closing)
            add("Sleep timer  (" .. F.sleep_status() .. ")", function() P.open_list("sleep", "more") end)
            add("Add bookmark", F.add_bookmark)
            add("Bookmarks", function() P.open_list("bookmarks", "more") end)
            add("Screenshot", function() mp.commandv("screenshot"); C.toast("Screenshot saved", 1.5) end)
            add("Quick tools", function() P.set_layer({ kind = "tools", anchor = "more" }) end)
        end
        sep()
        add("Continue watching", function() P.open_list("recent", "more") end)
        add("Settings...", function() C.S.open() end)
        add("Keyboard shortcuts", function() P.set_layer({ kind = "help" }) end)
        sep()
        add("Always on top", function()
            local on = not mp.get_property_bool("ontop")
            mp.set_property_bool("ontop", on)
            C.toast(on and "Always on top" or "Normal window", 1.2)
        end, mp.get_property_bool("ontop"))
        add(mp.get_property_bool("fullscreen") and "Exit fullscreen" or "Fullscreen",
            function() mp.commandv("cycle", "fullscreen") end)
        add("Close", function() mp.commandv("quit") end)
        P.set_layer({ kind = "list", sub = kind, items = items, title = nil, scroll = 0, max_vis = 24, at = st.menu_at })
        return
    elseif kind == "sub2" then
        title = "Second subtitle (top)"
        local cur = mp.get_property("secondary-sid") or "no"
        items[#items + 1] = { label = "Off", active = (cur == "no" or cur == "auto" or cur == ""),
            run = function() mp.set_property("secondary-sid", "no") end }
        for _, t in ipairs(tracks) do
            if t.type == "sub" then
                items[#items + 1] = { label = C.track_label(t), active = (cur == tostring(t.id)),
                    run = function() mp.set_property("secondary-sid", tostring(t.id)) end }
            end
        end
    elseif kind == "sleep" then
        title = "Sleep timer"
        local s = st.sleep
        items[#items + 1] = { label = "Off", active = s == nil, run = function() F.set_sleep(nil) end }
        items[#items + 1] = { label = "End of this episode", active = (s and s.mode == "eof") or false,
            run = function() F.set_sleep("eof") end }
        for _, m in ipairs({ 15, 30, 45, 60, 90 }) do
            items[#items + 1] = { label = m .. " minutes", active = false, run = function() F.set_sleep(m) end }
        end
    elseif kind == "bookmarks" then
        title = "Bookmarks"
        local k = F.bm_key()
        local list = (k and st.bm[k]) or {}
        for _, t in ipairs(list) do
            items[#items + 1] = { label = C.fmt_time(t), active = false, run = function()
                st.quiet_seek_until = mp.get_time() + 1.5
                mp.commandv("seek", tostring(t), "absolute+exact")
            end }
        end
        if #list == 0 then
            items[1] = { label = "No bookmarks yet (press B)", active = false, run = function() end }
        else
            items[#items + 1] = { sep = true }
            items[#items + 1] = { label = "Clear all bookmarks", active = false, run = function()
                st.bm[k] = nil
                C.save_state()
                C.toast("Bookmarks cleared", 1.3)
            end }
        end
    elseif kind == "recent" then
        title = "Continue watching"
        local curk = st.cur_file and st.cur_file.path and (st.cur_file.path:lower():gsub("/", "\\"))
        for _, r in ipairs(st.recent or {}) do
            if type(r) == "table" and r.path then
                local lbl = C.trunc(r.title or "?", 34) .. "   "
                    .. (r.done and "watched" or (C.fmt_time(r.pos) .. " / " .. C.fmt_time(r.dur)))
                items[#items + 1] = {
                    label = lbl,
                    active = (curk ~= nil and (r.path:lower():gsub("/", "\\")) == curk),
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

    P.set_layer({ kind = "list", sub = kind, anchor = anchor, items = items, title = title, scroll = scroll, max_vis = 12 })
end

function P.recent_menu(rr)
    if not rr or not rr.path then return end
    local items = {
        { label = "Play from start", run = function()
            st.resume = { path = rr.path, pos = 0 }
            mp.commandv("loadfile", rr.path, "replace")
        end },
        { label = "Open folder", run = function() F.open_folder(rr.path) end },
        { label = "Remove from history", run = function()
            local k = (rr.path:lower():gsub("/", "\\"))
            for i = #st.recent, 1, -1 do
                if type(st.recent[i]) == "table" and ((st.recent[i].path or ""):lower():gsub("/", "\\")) == k then
                    table.remove(st.recent, i)
                end
            end
            st.seen[k] = nil
            C.save_state()
            C.toast("Removed from history", 1.3)
        end },
    }
    P.set_layer({
        kind = "list", sub = "recrow", items = items, title = C.trunc(rr.title or "?", 34),
        scroll = 0, max_vis = 6, at = st.menu_at,
    })
end

function P.toggle_tools()
    if st.layer and st.layer.kind == "tools" then
        P.close_layer()
    else
        P.set_layer({ kind = "tools", anchor = "more" })
    end
end

local function tools_tiles()
    local mode = F.current_mode()
    local ab_a, ab_b = F.ab_state()
    return {
        { label = "Mode", status = (mode == "anime") and "ANIME" or "LIVE", on = true,
          run = function() mp.commandv("script-message", (mode == "anime") and "enhance-live" or "enhance-anime") end },
        { label = "Original", status = st.cmp_active and "ON" or "OFF", on = st.cmp_active, run = F.cmp_toggle_stay },
        { label = "Night mode", status = cfg.NIGHT_LABEL[st.night], on = st.night ~= "off", run = F.cycle_night },
        { label = "Sync delays", status = "adjust",
          run = function() P.set_layer({ kind = "delays", anchor = "more" }) end },
        { label = "Sleep timer", status = F.sleep_status(), on = st.sleep ~= nil,
          run = function() P.open_list("sleep", "more") end },
        { label = "A-B loop", status = (ab_a and ab_b) and "A-B" or (ab_a and "A set" or "OFF"), on = ab_a ~= nil,
          run = F.ab_cycle },
        { label = "Screenshot", status = "save",
          run = function() mp.commandv("screenshot"); C.toast("Screenshot saved", 1.5) end },
        { label = "Stats", status = st.stats_on and "ON" or "OFF", on = st.stats_on, run = F.toggle_stats },
    }
end

local function nudge(prop, d)
    local v = mp.get_property_number(prop) or 0
    v = math.floor((v + d) * 10 + 0.5) / 10
    mp.set_property_number(prop, v)
end

------------------------------------------------------------------
-- Layer drawing (list popups + panels)
------------------------------------------------------------------
local PANEL_ANIM = 0.16
local draw_layer_inner

function P.draw_layer(g, E)
    local t0 = st.layer_t0
    local p = t0 and C.clamp((mp.get_time() - t0) / PANEL_ANIM, 0, 1) or 1
    if p >= 1 then
        draw_layer_inner(g, E)
        return
    end
    local e = 1 - (1 - p) ^ 3
    local sc = g.sc
    local dir = st.layer_dir or 0
    local is_modal = st.layer and st.layer.kind == "settings"
    local dx = is_modal and 0 or ((dir == 0) and 0 or (dir * 26 * sc * (1 - e)))
    local dy = is_modal and 0 or ((dir == 0) and (10 * sc * (1 - e)) or 0)
    local first = #C.ev + 1
    local saved = C.AF
    C.AF = (C.AF or st.fade) * e
    draw_layer_inner(g, E)
    C.AF = saved
    for i = first, #C.ev do
        C.ev[i] = C.ev[i]:gsub("\\pos%(([%-%d%.]+),([%-%d%.]+)%)", function(a, b)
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
    local function hov(r) return st.mouse_in and C.point_in(r, mx, my) end
    local anchor = E[L.anchor]
    local bk = L.prev and 30 * sc or 0

    local function parent_name(PR)
        if PR.kind == "tools" then return "Tools" end
        if PR.kind == "list" then return PR.title or ((PR.sub == "menu") and "Menu" or "Back") end
        local names = { picture = "Picture", delays = "Sync delays", ui = "Interface", keys = "Shortcuts",
                        subs = "Subtitle style", help = "Shortcuts" }
        return names[PR.kind] or "Back"
    end
    local function title(tx, ty, label, size)
        if not L.prev then
            D.text(tx, ty, label, size, T.dim, 4, 0, true)
            return
        end
        local ptxt = parent_name(L.prev) .. "  \226\128\186  "
        local w = D.text_width(ptxt, size, true, g.w, g.h)
        local r = { x = tx - 4 * sc, y = ty - 13 * sc, w = w + 4 * sc, h = 26 * sc,
                    kind = "button", id = "crumb", close = false, run = P.go_back }
        addhit(r)
        D.text(tx, ty, ptxt, size, hov(r) and T.accent or T.dim, 4, 0, true)
        D.text(tx + w, ty, label, size, T.text, 4, 0, true)
    end

    local function button(r, label, size, run, close, id)
        r.kind = "button"; r.run = run; r.close = close
        r.id = id or (L.kind .. ":" .. label)
        addhit(r)
        if hov(r) then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 9 * sc), T.accent, 215) end
        D.text(r.x + r.w / 2, r.y + r.h / 2, label, size, hov(r) and T.accent or T.text, 5, 0, true)
    end

    if L.kind == "list" then
        local n_all = #L.items
        local vis = math.min(n_all, L.max_vis or 12)
        L.scroll = C.clamp(math.floor(L.scroll or 0), 0, math.max(0, n_all - vis))
        local item_h, sep_h, padv = 34 * sc, 10 * sc, 8 * sc
        local title_h = L.title and 32 * sc or 0
        local maxc = 10
        for i = 1, n_all do
            if L.items[i].label then maxc = math.max(maxc, #L.items[i].label) end
        end
        maxc = math.min(maxc, 52)
        local w2 = maxc * 9.4 * sc + 64 * sc
        local list_h = 0
        for i = 1, vis do
            list_h = list_h + (L.items[L.scroll + i].sep and sep_h or item_h)
        end
        local h2 = list_h + 2 * padv + title_h
        local ax = anchor and anchor.cx or (g.px + g.pw / 2)
        local x = C.clamp(ax - w2 / 2, g.px, math.max(g.px, g.px + g.pw - w2))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        if L.at then
            x = C.clamp(L.at.x, 8 * sc, math.max(8 * sc, g.w - w2 - 8 * sc))
            y = C.clamp(L.at.y, 8 * sc, math.max(8 * sc, g.h - h2 - 8 * sc))
        end
        L.rect = { x = x, y = y, w = w2, h = h2 }
        D.shape(D.path_rrect(x, y, w2, h2, 18 * sc), T.bg, 0x28, D.outline_style(sc))
        if L.title then
            title(x + 22 * sc + bk, y + padv + 14 * sc, L.title, 15 * sc)
        end
        local cy_l = y + padv + title_h
        for i = 1, vis do
            local it = L.items[L.scroll + i]
            if it.sep then
                D.shape(D.path_rect(x + 16 * sc, cy_l + sep_h / 2, w2 - 32 * sc, 1 * sc), T.line, 165)
                cy_l = cy_l + sep_h
            else
                local r = { x = x + 6 * sc, y = cy_l, w = w2 - 12 * sc, h = item_h,
                            kind = "button", run = it.run, close = true, id = "item" .. (L.scroll + i) }
                addhit(r)
                if hov(r) then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 9 * sc), T.accent, 225) end
                if it.active then D.shape(D.path_circle(x + 24 * sc, r.y + item_h / 2, 4 * sc), T.accent, 0) end
                D.text(x + 40 * sc, r.y + item_h / 2, it.label, 19 * sc, it.active and T.accent or T.text, 4)
                cy_l = cy_l + item_h
            end
        end
        if L.scroll > 0 then
            local cx2 = x + w2 - 22 * sc
            D.shape(D.path_poly({ { cx2 - 6 * sc, y + padv + 20 * sc }, { cx2 + 6 * sc, y + padv + 20 * sc },
                                  { cx2, y + padv + 12 * sc } }), T.dim, 0)
        end
        if L.scroll + vis < n_all then
            local cx2 = x + w2 - 22 * sc
            D.shape(D.path_poly({ { cx2 - 6 * sc, y + h2 - padv - 20 * sc }, { cx2 + 6 * sc, y + h2 - padv - 20 * sc },
                                  { cx2, y + h2 - padv - 12 * sc } }), T.dim, 0)
        end

    elseif L.kind == "tools" then
        local tiles = tools_tiles()
        local cols, tw, th, gap, marg = 4, 150 * sc, 58 * sc, 10 * sc, 16 * sc
        local title_h = 38 * sc
        local rows = math.ceil(#tiles / cols)
        local w2 = cols * tw + (cols - 1) * gap + 2 * marg
        local h2 = title_h + rows * th + (rows - 1) * gap + 2 * marg
        local x = C.clamp(g.px + g.pw - w2, 12 * sc, math.max(12 * sc, g.w - w2 - 12 * sc))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        D.shape(D.path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x28, D.outline_style(sc))
        title(x + marg + 4 * sc + bk, y + marg + 12 * sc, "Quick tools", 16 * sc)
        do
            local sr = { x = x + w2 - marg - 116 * sc, y = y + marg - 2 * sc, w = 116 * sc, h = 28 * sc,
                         kind = "button", run = function() C.S.open() end, close = false, id = "tools-settings" }
            addhit(sr)
            local hs = hov(sr)
            D.shape(D.path_rrect(sr.x, sr.y, sr.w, sr.h, 9 * sc), T.accent, hs and 205 or 234,
                    { w = 1 * sc, color = hs and T.accent or T.line, alpha = hs and 40 or 140 })
            D.text(sr.x + sr.w / 2, sr.y + sr.h / 2, "Settings...", 14 * sc, hs and T.accent or T.text, 5, 0, true)
        end
        local cy = y + marg + title_h
        for i, t in ipairs(tiles) do
            local c = (i - 1) % cols
            local r0 = math.floor((i - 1) / cols)
            local r = { x = x + marg + c * (tw + gap), y = cy + r0 * (th + gap), w = tw, h = th,
                        kind = "button", run = t.run, close = false, id = "tile:" .. t.label }
            addhit(r)
            D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 12 * sc), T.accent, hov(r) and 214 or 238)
            D.text(r.x + 14 * sc, r.y + 17 * sc, t.label, 14 * sc, T.dim, 4)
            D.text(r.x + 14 * sc, r.y + 40 * sc, t.status, 19 * sc, t.on and T.accent or T.text, 4, 0, true)
        end

    elseif L.kind == "settings" then
        C.S.draw(g, L)

    elseif L.kind == "delays" then
        local w2, pad = 470 * sc, 20 * sc
        local row_h = 54 * sc
        local title_h = 36 * sc
        local h2 = title_h + 2 * row_h + 2 * pad
        local x = C.clamp(g.px + g.pw - w2, 12 * sc, math.max(12 * sc, g.w - w2 - 12 * sc))
        local y = math.max(10 * sc, g.py - 12 * sc - h2)
        L.rect = { x = x, y = y, w = w2, h = h2 }
        D.shape(D.path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x28, D.outline_style(sc))
        title(x + pad + bk, y + pad + 8 * sc, "Sync delays (+ = later)", 16 * sc)
        D.text(x + w2 - pad, y + pad + 8 * sc, "click a value to type", 13 * sc, T.dim, 6)
        local rows = { { "sub-delay", "Subtitles" }, { "audio-delay", "Audio" } }
        for i, rw in ipairs(rows) do
            local prop, label = rw[1], rw[2]
            local ry = y + pad + title_h + (i - 1) * row_h + row_h / 2
            local val = mp.get_property_number(prop) or 0
            D.text(x + pad, ry, label, 17 * sc, T.text, 4)
            local bx = x + pad + 120 * sc
            button({ x = bx, y = ry - 17 * sc, w = 38 * sc, h = 34 * sc }, "-", 22 * sc,
                function() nudge(prop, -0.1) end, false, prop .. "-minus")
            local fr = { x = bx + 38 * sc + 6 * sc, y = ry - 15 * sc, w = 88 * sc, h = 30 * sc,
                         kind = "button", id = "val:" .. prop, prop = prop, o = ED.DELAY, close = false,
                         run = function() ED.begin(prop, ED.DELAY) end }
            addhit(fr)
            if st.edit and st.edit.prop == prop then
                D.shape(D.path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.bg, 0, { w = 1.6 * sc, color = T.accent, alpha = 0 })
                local caret = (math.floor(mp.get_time() * 2) % 2 == 0) and "|" or " "
                D.text(fr.x + fr.w / 2, ry, st.edit.buf .. caret, 18 * sc, T.accent, 5, 0, true)
            else
                D.shape(D.path_rrect(fr.x, fr.y, fr.w, fr.h, 8 * sc), T.accent, hov(fr) and 218 or 238)
                D.text(fr.x + fr.w / 2, ry, string.format("%+.1f s", val), 18 * sc, T.text, 5, 0, true)
            end
            button({ x = bx + 38 * sc + 100 * sc, y = ry - 17 * sc, w = 38 * sc, h = 34 * sc }, "+", 22 * sc,
                function() nudge(prop, 0.1) end, false, prop .. "-plus")
            button({ x = x + w2 - pad - 80 * sc, y = ry - 17 * sc, w = 80 * sc, h = 34 * sc }, "Reset", 15 * sc,
                function() mp.set_property_number(prop, 0) end, false, prop .. "-reset")
        end

    elseif L.kind == "help" then
        local keys = {}
        for _, a in ipairs(cfg.SHORTCUTS) do
            if a.id then
                local k = C.key_of(a)
                if k then keys[#keys + 1] = { C.key_label(k), a.label } end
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
        D.shape(D.path_rrect(x, y, w2, h2, 22 * sc), T.bg, 0x18, D.outline_style(sc))
        title(x + pad + bk, y + pad + 6 * sc, "Keyboard shortcuts", 17 * sc)
        D.text(x + w2 - pad, y + pad + 6 * sc, "Esc or click outside to close", 13 * sc, T.dim, 6)
        for i, kv in ipairs(keys) do
            local c = (i <= per) and 0 or 1
            local r = (i <= per) and (i - 1) or (i - 1 - per)
            local kx = x + pad + c * colw
            local ky = y + pad + 40 * sc + r * row_h + row_h / 2
            local kw = math.min(138 * sc, math.max(30 * sc, #kv[1] * 8.4 * sc + 16 * sc))
            D.shape(D.path_rrect(kx, ky - 10 * sc, kw, 20 * sc, 5 * sc), T.accent, 232,
                    { w = 1 * sc, color = T.line, alpha = 140 })
            D.text(kx + kw / 2, ky, kv[1], 13 * sc, T.accent, 5, 0, true)
            D.text(kx + 150 * sc, ky, kv[2], 14 * sc, T.text, 4)
        end
    end

    if L.prev and L.rect and L.kind ~= "settings" then
        local r0 = L.rect
        local lx = (L.kind == "list") and 22 * sc or ((L.kind == "help") and 24 * sc or 20 * sc)
        local cy = r0.y + ((L.kind == "list") and 22 * sc or ((L.kind == "help") and 30 * sc or 28 * sc))
        local br = { x = r0.x + lx - 8 * sc, y = cy - 14 * sc, w = 32 * sc, h = 28 * sc,
                     kind = "button", id = "back", close = false, run = P.go_back }
        addhit(br)
        local hb = hov(br)
        if hb then D.shape(D.path_rrect(br.x, br.y, br.w, br.h, 8 * sc), T.accent, 215) end
        local c = hb and T.accent or T.text
        local ax, t = br.x + 12 * sc, 2 * sc
        D.shape(D.path_poly({ { ax + 7 * sc, cy - 8 * sc }, { ax + 7 * sc + t, cy - 8 * sc + t },
                              { ax + t * 1.4, cy }, { ax + 7 * sc + t, cy + 8 * sc - t }, { ax + 7 * sc, cy + 8 * sc },
                              { ax - 0.5 * sc, cy } }), c, 0)
    end
end

return P
