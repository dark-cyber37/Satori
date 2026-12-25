-- shortcuts.lua - Rebindable shortcut bindings and interactive key capture

local C = require("ctx")
local mp, st, cfg = C.mp, C.st, C.cfg
local F, PL, P, KB = C.F, C.PL, C.P, C.KB

function KB.action_label(id)
    for _, a in ipairs(cfg.SHORTCUTS) do if a.id == id then return a.label end end
    return id
end

function KB.msg(name) return function() mp.commandv("script-message", name) end end

function KB.add_vol(d)
    local v = C.clamp((mp.get_property_number("volume") or 0) + d, 0, cfg.VOL_MAX)
    mp.set_property_number("volume", v)
end

KB.ACTION_FN = {
    play     = function() mp.commandv("cycle", "pause") end,
    next     = function() PL.step_episode(1) end,
    prev     = function() PL.step_episode(-1) end,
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
    night    = function() F.cycle_night() end,
    fs       = function() mp.commandv("cycle", "fullscreen") end,
    shot     = function() mp.commandv("screenshot"); C.toast("Screenshot saved", 1.5) end,
    bookmark = function() F.add_bookmark() end,
    ab       = function() F.ab_cycle() end,
    stats    = function() F.toggle_stats() end,
    theme    = function() F.cycle_theme() end,
    minibar  = function() F.cycle_mini() end,
    playlist = function() PL.toggle() end,
    settings = function() C.S.open() end,
    help     = function()
        if st.layer and st.layer.kind == "help" then P.close_layer() else P.set_layer({ kind = "help" }) end
    end,
    neural   = KB.msg("enhance-neural"),
    deband   = KB.msg("enhance-deband"),
    denoise  = KB.msg("enhance-denoise"),
    status   = KB.msg("enhance-status"),
    anime    = KB.msg("enhance-anime"),
    live     = KB.msg("enhance-live"),
}

KB.REPEAT = {
    fwd5 = true, back5 = true, fwd60 = true, back60 = true,
    volup = true, voldown = true, faster = true, slower = true,
}
KB.bound = {}

function KB.unbind()
    for _, name in ipairs(KB.bound) do mp.remove_key_binding(name) end
    KB.bound = {}
end

function KB.apply()
    KB.unbind()
    local used = {}
    for _, a in ipairs(cfg.SHORTCUTS) do
        local k = a.id and C.key_of(a)
        if k and KB.ACTION_FN[a.id] then
            local name = "sc-" .. a.id
            mp.add_forced_key_binding(k, name, KB.ACTION_FN[a.id], { repeatable = KB.REPEAT[a.id] or false })
            KB.bound[#KB.bound + 1] = name
            used[k] = true
        end
    end
    for _, a in ipairs(cfg.SHORTCUTS) do
        if a.id and a.key and not used[a.key] then
            local name = "sc-off-" .. a.id
            mp.add_forced_key_binding(a.key, name, function() end)
            KB.bound[#KB.bound + 1] = name
            used[a.key] = true
        end
    end
end

KB.NAMED = {
    "SPACE", "ENTER", "TAB", "BS", "DEL", "INS", "HOME", "END", "PGUP", "PGDWN",
    "LEFT", "RIGHT", "UP", "DOWN", "KP_ADD", "KP_SUBTRACT", "KP_MULTIPLY", "KP_DIVIDE",
    "KP_DEC", "KP_ENTER",
}
for i = 1, 12 do KB.NAMED[#KB.NAMED + 1] = "F" .. i end
for i = 0, 9 do KB.NAMED[#KB.NAMED + 1] = "KP" .. i end
for _, m in ipairs({ "MBTN_MID", "MBTN_BACK", "MBTN_FORWARD" }) do KB.NAMED[#KB.NAMED + 1] = m end
for i = 9, 19 do KB.NAMED[#KB.NAMED + 1] = "MBTN" .. i end

function KB.set_key(id, key)
    local default
    for _, a in ipairs(cfg.SHORTCUTS) do if a.id == id then default = a.key end end
    if key == default then st.keys[id] = nil
    elseif key == nil then st.keys[id] = ""
    else st.keys[id] = key end
end

function KB.find_action(id)
    for _, a in ipairs(cfg.SHORTCUTS) do if a.id == id then return a end end
end

function KB.finish_capture(key)
    local id = st.capture
    if not id then return end
    if key == "TAB" or key == "`" then
        KB.stop_capture(true)
        C.toast(C.key_label(key) .. " is reserved", 1.6)
        return
    end
    local target = KB.find_action(id)
    if C.key_of(target) == key then
        KB.stop_capture(true)
        return
    end
    for _, a in ipairs(cfg.SHORTCUTS) do
        if a.id and a.id ~= id and C.key_of(a) == key then
            KB.stop_capture(true)
            st.conflict = { id = id, key = key, other = a.id, old = C.key_of(target) }
            return
        end
    end
    KB.set_key(id, key)
    C.save_state()
    KB.stop_capture(true)
    C.toast(KB.action_label(id) .. ": " .. C.key_label(key), 1.6)
end

function KB.stop_capture(rebind_esc)
    for _, name in ipairs(st.cap_names or {}) do mp.remove_key_binding(name) end
    st.cap_names = nil
    st.capture = nil
    KB.apply()
    if rebind_esc and st.layer then
        mp.add_forced_key_binding("ESC", "pill-esc", P.esc_layer)
    end
end

function KB.reset_action(id)
    local a = KB.find_action(id)
    if not a or C.key_of(a) == a.key then return end
    for _, o in ipairs(cfg.SHORTCUTS) do
        if o.id and o.id ~= id and C.key_of(o) == a.key then
            st.conflict = { id = id, key = a.key, other = o.id, old = C.key_of(a) }
            return
        end
    end
    KB.set_key(id, a.key)
    C.save_state()
    KB.apply()
    C.toast(a.label .. " reset to " .. C.key_label(a.key), 1.6)
end

function KB.reset_all()
    st.keys = {}
    st.conflict = nil
    C.save_state()
    KB.apply()
    C.toast("All shortcuts reset", 1.6)
end

function KB.resolve_conflict(swap)
    local cf = st.conflict
    st.conflict = nil
    if not cf or not swap then return end
    KB.set_key(cf.id, cf.key)
    KB.set_key(cf.other, cf.old)
    C.save_state()
    KB.apply()
    C.toast("Swapped: " .. KB.action_label(cf.id) .. " = " .. C.key_label(cf.key) .. ", "
            .. KB.action_label(cf.other) .. " = " .. (cf.old and C.key_label(cf.old) or "none"), 2.5)
end

function KB.start_capture(id)
    st.conflict = nil
    if st.capture then
        st.capture = id
        return
    end
    st.capture = id
    KB.unbind()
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

return KB
