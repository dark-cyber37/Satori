-- enhance-toggles.lua
-- Toggles the upscaling chain and shows the REAL state (ON / OFF) on screen.
-- Works with both profiles: live action (FSRCNNX) and anime (ArtCNN).
-- Place in:  your mpv config folder\scripts\enhance-toggles.lua
-- Keys are bound in input.conf (F1 - F6).

local mp = require 'mp'

local SEP = (package.config:sub(1, 1) == "\\") and ";" or ":"

local SHADERS = {
    live  = { "~~/shaders/FSRCNNX_x2_16-0-4-1.glsl", "~~/shaders/KrigBilateral.glsl" },
    anime = { "~~/shaders/ArtCNN_C4F32_DS.glsl",     "~~/shaders/KrigBilateral.glsl" },
}

local DENOISE = {
    live  = "lavfi=[hqdn3d=1.5:1.0:3:2]",
    anime = "lavfi=[hqdn3d=2.0:1.5:4:3]",
}

local saved_shaders = nil   -- shader list remembered while neural upscale is OFF
local off_kind = nil        -- "live" / "anime" remembered while neural upscale is OFF

local function state(b)
    return b and "ON" or "OFF"
end

local function is_anime_path()
    local p = (mp.get_property("path") or ""):lower()
    return p:find("anime", 1, true) or p:find("animation", 1, true) or p:find("cartoon", 1, true)
end

-- ----- state readers (read the real player state, not a guess) -----

-- returns "anime", "live" or nil (no neural shader loaded)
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

local function current_mode()
    return neural_kind() or off_kind or (is_anime_path() and "anime" or "live")
end

local function deband_on()
    return mp.get_property_bool("deband") == true
end

local function denoise_on()
    local vf = mp.get_property_native("vf")
    if type(vf) ~= "table" then return false end
    for _, f in ipairs(vf) do
        if type(f) == "table" and f.name == "lavfi" and f.enabled ~= false then
            local g = (f.params and f.params.graph) or "hqdn3d"
            if g:find("hqdn3d", 1, true) then
                return true
            end
        end
    end
    return false
end

-- The neural shader only runs when the picture is enlarged by more than ~1.2x
local function upscale_note()
    local sh = mp.get_property_number("height")
    local oh = mp.get_property_number("osd-height")
    if sh and oh and sh > 0 and (oh / sh) > 1.2 then
        return "active"
    end
    return "idle, no upscaling needed"
end

local function neural_text()
    local kind = neural_kind()
    if kind then
        local name = (kind == "anime") and "ArtCNN" or "FSRCNNX"
        return "ON (" .. name .. ", " .. upscale_note() .. ")"
    end
    return "OFF"
end

local function lines()
    return "Neural upscale: " .. neural_text()
        .. "\nDeband: " .. state(deband_on())
        .. "\nDenoise: " .. state(denoise_on())
end

-- ----- key handlers -----

mp.register_script_message("enhance-neural", function()
    if neural_kind() then
        off_kind = neural_kind()
        saved_shaders = mp.get_property_native("glsl-shaders")
        mp.set_property("glsl-shaders", "")
    else
        local list = saved_shaders
        if type(list) ~= "table" or #list == 0 then
            list = SHADERS[current_mode()]
        end
        mp.set_property("glsl-shaders", table.concat(list, SEP))
        off_kind = nil
    end
    mp.osd_message("Neural upscale: " .. neural_text(), 2)
end)

mp.register_script_message("enhance-deband", function()
    mp.commandv("cycle", "deband")
    mp.osd_message("Deband: " .. state(deband_on()), 2)
end)

mp.register_script_message("enhance-denoise", function()
    if denoise_on() then
        mp.commandv("vf", "clr", "")
    else
        mp.commandv("vf", "add", DENOISE[current_mode()])
    end
    mp.osd_message("Denoise: " .. state(denoise_on()), 2)
end)

mp.register_script_message("enhance-anime", function()
    saved_shaders, off_kind = nil, nil
    mp.commandv("apply-profile", "mode-anime")
    mp.osd_message("Mode: ANIME (manual)\n" .. lines(), 4)
end)

mp.register_script_message("enhance-live", function()
    saved_shaders, off_kind = nil, nil
    mp.commandv("apply-profile", "mode-live")
    mp.osd_message("Mode: LIVE ACTION (manual)\n" .. lines(), 4)
end)

mp.register_script_message("enhance-status", function()
    local w  = mp.get_property_number("width") or 0
    local h  = mp.get_property_number("height") or 0
    local oh = mp.get_property_number("osd-height") or 0
    local mode = (current_mode() == "anime") and "ANIME" or "LIVE ACTION"
    mp.osd_message(string.format("Mode: %s\nSource %dx%d  ->  Output height %d\n%s",
        mode, w, h, oh, lines()), 5)
end)

-- new file: forget remembered state
mp.register_event("file-loaded", function()
    saved_shaders, off_kind = nil, nil
end)
