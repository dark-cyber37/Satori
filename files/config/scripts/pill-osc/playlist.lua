-- playlist.lua - Folder scanning, season grouping, playlist drawer, duration probing, hover thumbnails, and episode stepping

local C = require("ctx")
local mp, utils, st, T, cfg = C.mp, C.utils, C.st, C.T, C.cfg
local D, PL = C.D, C.PL

------------------------------------------------------------------
-- Folder browsing & season folders
------------------------------------------------------------------
function PL.scan_dir()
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
        if ext and cfg.VIDEO_EXT[ext:lower()] then list[#list + 1] = f end
    end
    table.sort(list, function(a, b) return C.natkey(a) < C.natkey(b) end)
    return dir, file, list
end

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
    table.sort(subs, function(a, b) return C.natkey(a) < C.natkey(b) end)
    local out = {}
    for _, d in ipairs(subs) do
        if PL.is_season(d) then
            local full = utils.join_path(parent, d)
            local files = {}
            for _, f in ipairs(utils.readdir(full, "files") or {}) do
                local ext = f:match("%.([^.]+)$")
                if ext and cfg.VIDEO_EXT[ext:lower()] then files[#files + 1] = f end
            end
            if #files > 0 then
                table.sort(files, function(a, b) return C.natkey(a) < C.natkey(b) end)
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

function PL.step_episode(delta)
    local count = mp.get_property_number("playlist-count") or 1
    if count > 1 then
        mp.commandv(delta > 0 and "playlist-next" or "playlist-prev", "weak")
        return
    end
    local dir, file, list = PL.scan_dir()
    if not list then C.toast("No folder to browse"); return end
    for i, f in ipairs(list) do
        if f == file then
            local n = list[i + delta]
            local adj, sname = nil, nil
            if not n then adj, sname = PL.adjacent(dir, delta) end
            if n then
                mp.commandv("loadfile", utils.join_path(dir, n), "replace")
            elseif adj then
                C.toast(sname, 1.6)
                mp.commandv("loadfile", adj, "replace")
            else
                C.toast(delta > 0 and "Last episode" or "First episode")
            end
            return
        end
    end
end

function PL.next_episode()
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
    local dir, file, list = PL.scan_dir()
    if list then
        for i, f in ipairs(list) do
            if f == file and list[i + 1] then
                st.next_ep = { path = utils.join_path(dir, list[i + 1]), name = (list[i + 1]:gsub("%.[^.]+$", "")) }
            elseif f == file and i == #list then
                local adj, sname, af = PL.adjacent(dir, 1)
                if adj then st.next_ep = { path = adj, name = sname .. "  -  " .. (af:gsub("%.[^.]+$", "")) } end
            end
        end
    end
    return st.next_ep
end

function PL.upnext_fire()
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

-- Esc stays bound while a panel or the playlist drawer is open
function PL.sync_esc()
    if st.layer or (st.pl and not st.pl.closing) then
        mp.add_forced_key_binding("ESC", "pill-esc", C.P.esc_layer)
    else
        mp.remove_key_binding("pill-esc")
    end
end

------------------------------------------------------------------
-- Playlist drawer data, probing & hover thumbnails
------------------------------------------------------------------
function PL.refresh(keep)
    local P = st.pl
    if not P then return end
    P.items, P.cur, P.dir, P.seasons = {}, nil, nil, nil
    if (mp.get_property_number("playlist-count") or 0) > 1 then
        P.mode = "queue"
        for i, e in ipairs(mp.get_property_native("playlist") or {}) do
            local fn = e.filename or ""
            local name = e.title
            if not name or name == "" then
                name = (fn:match("([^/\\]+)$") or fn):gsub("%.[^.]+$", "")
            end
            local ap = C.abs_path(fn)
            P.items[i] = { name = name, index = i - 1, file = ap, key = ap and (ap:lower():gsub("/", "\\")) }
            if e.current or e.playing then P.cur = i end
        end
    else
        P.mode = "folder"
        local dir, file, list = PL.scan_dir()
        P.dir = dir
        local seasons, me = PL.seasons(dir)
        P.seasons = nil
        if seasons then
            P.seasons, P.open = {}, P.open or {}
            for si, sz in ipairs(seasons) do
                local mine = sz.name:lower() == me:lower()
                P.seasons[si] = { name = sz.name, count = #sz.files, mine = mine }
                for k, f in ipairs(sz.files) do
                    local fp = utils.join_path(sz.dir, f)
                    P.items[#P.items + 1] = {
                        name = (f:gsub("%.[^.]+$", "")), path = fp, file = fp, season = si,
                        num = k, key = (fp:lower():gsub("/", "\\")),
                    }
                    if mine and f == file then P.cur = #P.items end
                end
                if P.open[sz.name] == nil then P.open[sz.name] = mine end
            end
        else
            for i, f in ipairs(list or {}) do
                local fp = utils.join_path(dir, f)
                P.items[i] = { name = (f:gsub("%.[^.]+$", "")), path = fp, file = fp, key = (fp:lower():gsub("/", "\\")) }
                if f == file then P.cur = i end
            end
        end
    end
    if not keep then P.want_center = true end
    PL.probe_next()
end

function PL.mpv_exe()
    if PL._mpv == nil then
        local p = mp.get_property("process-path")
        PL._mpv = (type(p) == "string" and p ~= "") and p or "mpv"
    end
    return PL._mpv
end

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
    if PL.dirty then PL.dirty = false; C.save_state() end
end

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

function PL.icon(name, cx, cy, size, color, alpha)
    local k = size / 24
    local parts = {}
    for _, sub in ipairs(PL.ICONS[name]) do
        for i = 1, #sub, 2 do
            parts[#parts + 1] = string.format("%s %.1f %.1f", (i == 1) and "m" or "l",
                cx + (sub[i] - 12) * k, cy + (sub[i + 1] - 12) * k)
        end
    end
    D.shape(table.concat(parts, " "), color, alpha or 0)
end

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
            mp.command_native({
                name = "subprocess", playback_only = false,
                args = is_win and { "cmd", "/c", "mkdir", sub } or { "mkdir", "-p", sub },
            })
        end
        PL.th_dir = utils.file_info(sub) and sub or base
        PL.th_prune()
    end
    return utils.join_path(PL.th_dir, string.format("satori-thumb-%08x.bgra", hsh))
end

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
        local x = math.floor(C.clamp(want.edge + 12 * sc, 8 * sc, math.max(8 * sc, g.w - W - 12 * sc)))
        local y = math.floor(C.clamp(want.r.y + want.r.h / 2 - H / 2, (cfg.TOPBAR_H + 14) * sc, g.h - H - 20 * sc))
        local sig = path .. x .. "," .. y
        if PL.th_shown ~= sig then
            mp.commandv("overlay-add", tostring(PL.TH_ID), tostring(x), tostring(y), path, "0", "bgra",
                        tostring(W), tostring(H), tostring(4 * W))
            PL.th_shown = sig
        end
        PL.th_rect = { x = x, y = y, w = W, h = H }
        return
    end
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

------------------------------------------------------------------
-- Queue actions
------------------------------------------------------------------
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
        C.toast("Plays next", 1.2)
    elseif kind == "up" and qi > 0 then
        mp.commandv("playlist-move", tostring(qi), tostring(qi - 1))
    elseif kind == "down" and qi < n - 1 then
        mp.commandv("playlist-move", tostring(qi), tostring(qi + 2))
    elseif kind == "remove" and qi ~= cur then
        mp.commandv("playlist-remove", tostring(qi))
    end
    PL.refresh(true)
end

function PL.drop()
    local d, P = PL.drag, st.pl
    PL.drag = nil
    if not d or not P or not d.slot then return end
    local f, s2 = d.from, d.slot
    if s2 == f - 1 or s2 == f then return end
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
    C.P.set_layer({
        kind = "list", sub = "plrow", items = items, title = C.trunc(it.name, 34), scroll = 0,
        max_vis = 8, at = { x = st.mouse_x + 6, y = st.mouse_y },
    })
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
        C.toast("Loop: whole list", 1.3)
    elseif s0 == "all" then
        mp.set_property("loop-playlist", "no"); mp.set_property("loop-file", "inf")
        C.toast("Loop: this file", 1.3)
    else
        mp.set_property("loop-file", "no"); mp.set_property("loop-playlist", "no")
        C.toast("Loop: off", 1.3)
    end
end

function PL.shuffle()
    if not PL.to_queue() then return end
    mp.commandv("playlist-shuffle")
    PL.refresh()
    C.toast("Shuffled", 1.2)
end

function PL.toggle()
    local now = mp.get_time()
    if st.pl and not st.pl.closing then
        st.pl.closing, st.pl.t0 = true, now
    elseif mp.get_property_bool("idle-active") then
        C.toast("Open a video first", 1.4)
        return
    else
        st.pl = { t0 = now, scroll = 0 }
        PL.refresh()
    end
    PL.sync_esc()
end

------------------------------------------------------------------
-- Playlist drawer rendering
------------------------------------------------------------------
function PL.draw(g, now)
    local P = st.pl
    st.pl_edge = nil
    PL.want = nil
    if not P then st.pl_rect = nil return end
    local sc = g.sc
    local p = C.clamp((now - P.t0) / PL.ANIM, 0, 1)
    local e = 1 - (1 - p) ^ 3
    if P.closing and p >= 1 then st.pl, st.pl_rect = nil, nil return end
    local a = P.closing and (1 - e) or e
    a = a * st.fade * st.fade * (3 - 2 * st.fade)
    if a < 0.002 then st.pl_rect = nil return end
    local live = not P.closing and a > 0.5
    if live and PL.paused_probe and not PL.busy then PL.probe_next() end
    local w = PL.W * sc
    local x = 14 * sc - (1 - a) * 40 * sc
    local y = (cfg.TOPBAR_H + 14) * sc
    local h = math.max(220 * sc, g.base_py - 16 * sc - y)
    local box = { x = x, y = y, w = w, h = h }
    st.pl_edge = x + w
    st.pl_rect = live and box or nil
    if live then st.fcards_new[#st.fcards_new + 1] = box end
    local function button(id, r, run)
        if live then st.fhits_new[#st.fhits_new + 1] = { id = id, r = r, run = run } end
    end
    C.AF = a
    D.shape(D.path_rrect(x, y, w, h, 20 * sc), T.bg, 0x28, D.outline_style(sc))

    -- header: title, "4 / 12", shuffle/loop/close
    local pad = 20 * sc
    local n = #P.items
    D.text(x + pad, y + 32 * sc, "Playlist", 19 * sc, T.text, 4, 0, true)
    if n > 0 then
        D.text(x + w - 132 * sc, y + 32 * sc, (P.cur and (P.cur .. " / ") or "") .. n, 15 * sc, T.dim, 6)
    end
    local function hbtn(id, bx, icon, on, run)
        local r = { x = bx, y = y + 16 * sc, w = 32 * sc, h = 32 * sc }
        local hv = st.hover == id
        if hv then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 9 * sc), T.accent, 215) end
        local c = (hv or on) and T.accent or T.dim
        PL.icon(icon, r.x + r.w / 2, r.y + r.h / 2 - (on and 1.5 * sc or 0), 18 * sc, c, 0)
        if on then D.shape(D.path_circle(r.x + r.w / 2, r.y + r.h - 3 * sc, 1.8 * sc), T.accent, 0) end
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
        if P.seasons then d0 = (utils.split_path(d0) or ""):gsub("[/\\]+$", "") end
        sub = d0:match("([^/\\]+)$") or ""
    end
    local left, unknown = 0, false
    for i, it in ipairs(P.items) do
        if i == P.cur then
            local d = mp.get_property_number("duration")
            if d then left = left + math.max(0, d - (mp.get_property_number("time-pos") or 0)) end
        else
            local e2 = it.key and st.seen[it.key]
            if type(e2) == "table" and (e2.d or 0) > 0 then
                if not e2.done then left = left + math.max(0, e2.d - (((e2.p or 0) >= 30) and e2.p or 0)) end
            else
                unknown = true
            end
        end
    end
    local ltxt = nil
    if n > 0 then
        ltxt = (left < 1 and not unknown) and "All watched"
            or (PL.hm(left) .. (unknown and "+" or "") .. " left")
        D.text(x + w - pad, y + 58 * sc, ltxt, 13 * sc, T.dim, 6)
    end
    D.text(x + pad, y + 58 * sc, C.trunc(sub, ltxt and 26 or 40), 14 * sc, T.dim, 4)
    D.shape(D.path_rect(x + pad, y + 76 * sc, w - 2 * pad, 1 * sc), T.line, 160)

    -- rows
    local ly0 = y + 84 * sc
    local rh = PL.ROW * sc
    local vis = math.max(1, math.floor((y + h - 12 * sc - ly0) / rh))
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
    P.scroll = C.clamp(math.floor(P.scroll or 0), 0, math.max(0, nr - vis))
    local drag = live and PL.drag or nil
    if drag then
        local my = st.mouse_y
        if now - (drag.as or 0) > 0.07 then
            if my < ly0 + rh * 0.5 and P.scroll > 0 then
                P.scroll, drag.as = P.scroll - 1, now
            elseif my > ly0 + vis * rh - rh * 0.5 and P.scroll + vis < nr then
                P.scroll, drag.as = P.scroll + 1, now
            end
        end
        drag.rslot = C.clamp(math.floor((my - ly0) / rh + 0.5) + P.scroll, 0, nr)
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
        D.text(x + w / 2, ly0 + 40 * sc, P.dir and "No videos in this folder" or "Not a file on this PC",
               16 * sc, T.dim, 5)
    end
    local maxch = math.max(8, math.floor((w - 2 * pad - 92 * sc) / (8.4 * sc)))
    for i = 1, math.min(vis, nr - P.scroll) do
        local rw = rows[P.scroll + i]
        local r = { x = x + 8 * sc, y = ly0 + (i - 1) * rh, w = w - 16 * sc, h = rh - 2 * sc }
        if rw.head then
            local sz = P.seasons[rw.head]
            local id = "f:plS" .. rw.head
            local hv = st.hover == id
            local open = P.open[sz.name]
            if hv then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 215) end
            local cy = r.y + r.h / 2
            local ix = x + pad + 3 * sc
            local c = (hv or sz.mine) and T.accent or T.dim
            if open then
                D.shape(D.path_poly({ { ix, cy - 3 * sc }, { ix + 10 * sc, cy - 3 * sc }, { ix + 5 * sc, cy + 3 * sc } }), c, 0)
            else
                D.shape(D.path_poly({ { ix + 2 * sc, cy - 5 * sc }, { ix + 2 * sc, cy + 5 * sc }, { ix + 8 * sc, cy } }), c, 0)
            end
            D.text(x + pad + 30 * sc, cy, C.trunc(sz.name, maxch), 15 * sc, (hv or sz.mine) and T.accent or T.text, 4, 0, true)
            local dn = 0
            for _, it in ipairs(P.items) do
                local e2 = it.season == rw.head and it.key and st.seen[it.key]
                if type(e2) == "table" and e2.done then dn = dn + 1 end
            end
            D.text(r.x + r.w - 16 * sc, cy, dn .. " / " .. sz.count, 13 * sc, T.dim, 6)
            button(id, r, function() P.open[sz.name] = not P.open[sz.name] end)
            goto continue
        end
        local idx = rw.idx
        local it = P.items[idx]
        local id = "f:pl" .. idx
        local hv = st.hover == id and not drag
        local saved_af = C.AF
        if drag and drag.from == idx then C.AF = a * 0.3 end
        local cur = (idx == P.cur)
        if hv then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 215)
        elseif cur then D.shape(D.path_rrect(r.x, r.y, r.w, r.h, 10 * sc), T.accent, 234) end
        if hv and not cur and live and it.key and not drag then
            if PL.hov_id ~= id then PL.hov_id, PL.hov_t = id, now end
            if now - PL.hov_t > 0.35 then PL.want = { it = it, r = r, edge = x + w, g = g } end
        end
        local cy = r.y + r.h / 2
        if cur then
            local ix = x + pad + 3 * sc
            D.shape(D.path_poly({ { ix, cy - 6 * sc }, { ix, cy + 6 * sc }, { ix + 10 * sc, cy } }), T.accent, 0)
        else
            D.text(x + pad + 8 * sc, cy, tostring(it.num or idx), 13 * sc, T.dim, 5)
        end
        local sn = it.key and st.seen[it.key] or nil
        if type(sn) ~= "table" then sn = nil end
        local done = (not cur) and sn and sn.done
        local part = (not cur) and sn and not done and (sn.p or 0) >= 30 and (sn.d or 0) > 0
        D.text(x + pad + 30 * sc, cy, C.trunc(it.name, maxch), 16 * sc,
               (cur or hv) and T.accent or (done and T.dim or T.text), 4, 0, cur)
        local mx = r.x + r.w - 16 * sc
        if done then
            local c, t = T.accent, 1.3 * sc
            D.shape(D.path_poly({ { mx - 14 * sc, cy - 1 * sc }, { mx - 14 * sc + t, cy - 1 * sc - t },
                                  { mx - 9 * sc, cy + 3 * sc }, { mx - 9 * sc, cy + 3 * sc + 2 * t } }), c, 40)
            D.shape(D.path_poly({ { mx - 9 * sc, cy + 3 * sc }, { mx, cy - 6 * sc }, { mx + t, cy - 6 * sc + t },
                                  { mx - 9 * sc, cy + 3 * sc + 2 * t } }), c, 40)
        elseif part then
            local f = C.clamp(sn.p / sn.d, 0, 1)
            D.text(mx, cy, math.floor(f * 100 + 0.5) .. "%", 13 * sc, T.dim, 6)
            local bx, bw = x + pad + 30 * sc, r.w - 30 * sc - 92 * sc
            D.shape(D.path_rect(bx, r.y + r.h - 7 * sc, bw, 2 * sc), T.accent, 205)
            D.shape(D.path_rect(bx, r.y + r.h - 7 * sc, math.max(1, bw * f), 2 * sc), T.accent, 60)
        else
            local d = cur and mp.get_property_number("duration") or (sn and sn.d)
            if d and d > 0 then
                D.text(mx, cy, C.fmt_time(d), 13 * sc, cur and T.accent or T.dim, 6)
            end
        end
        button(id, r, function() PL.play(idx) end)
        C.AF = saved_af
        ::continue::
    end
    if drag and drag.slot then
        local ly = ly0 + (drag.rslot - P.scroll) * rh - 1 * sc
        if ly >= ly0 - 2 * sc and ly <= ly0 + vis * rh then
            D.shape(D.path_rect(x + pad, ly - 1 * sc, w - 2 * pad, 2 * sc), T.accent, 0)
            D.shape(D.path_circle(x + pad, ly, 3.5 * sc), T.accent, 0)
        end
        local it = P.items[drag.from]
        if it then
            local gy = C.clamp(st.mouse_y - rh / 2, ly0 - rh / 2, ly0 + vis * rh - rh / 2)
            D.shape(D.path_rrect(x + 8 * sc, gy, w - 16 * sc, rh - 2 * sc, 10 * sc), T.bg, 0x08,
                    { w = 1.4 * sc, color = T.accent, alpha = 40 })
            D.text(x + pad + 30 * sc, gy + rh / 2 - 1 * sc, C.trunc(it.name, maxch), 16 * sc, T.accent, 4, 0, true)
        end
    end
    if nr > vis then
        local tx = x + w - 7 * sc
        local th_all = vis * rh
        local thumb_h = math.max(24 * sc, th_all * (vis / nr))
        local max_scr = math.max(1, nr - vis)
        local thumb_y = ly0 + (th_all - thumb_h) * (P.scroll / max_scr)
        D.shape(D.path_rrect(tx, ly0, 3.5 * sc, th_all, 1.8 * sc), T.line, 200)
        D.shape(D.path_rrect(tx, thumb_y, 3.5 * sc, thumb_h, 1.8 * sc), T.accent, 90)
    end
    if PL.want and PL.th_rect then
        local tr = PL.th_rect
        D.shape(D.path_rrect(tr.x - 4 * sc, tr.y - 4 * sc, tr.w + 8 * sc, tr.h + 8 * sc, 10 * sc), T.bg, 0x10, D.outline_style(sc))
    end
    C.AF = nil
end

return PL
