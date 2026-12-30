-- Ajustes de Kristal Port para Android
if love.system.getOS() ~= "Android" then return end

-- "Open folder" abre la carpeta de la app en Archivos
local open_url = love.system.openURL
local check_mods = false
function love.system.openURL(url, ...)
    if url:sub(1, 5) == "file:" then
        url = "content://org.kristal.port.documents/root/kristal"
        check_mods = true
    end
    return open_url(url, ...)
end

-- Borde extra "Wide": el borde se estira a toda la pantalla y el juego
-- ocupa todo el alto por encima, en 4:3
local function isWide()
    return Kristal.Config and Kristal.Config["borders"] == "wide"
end

local get_types = Kristal.getBorderTypes
function Kristal.getBorderTypes(...)
    local out = {}
    for _, border in ipairs(get_types(...)) do
        out[#out + 1] = border
    end
    out[#out + 1] = { "wide", "Wide" }
    return out
end

-- "Wide" usa el borde dinámico
local get_border = Kristal.getBorder
function Kristal.getBorder()
    if not isWide() then return get_border() end
    Kristal.Config["borders"] = "dynamic"
    local ok, border = pcall(get_border)
    Kristal.Config["borders"] = "wide"
    return ok and border or nil
end

-- "None" y "Wide" escalan el juego a todo el alto
local enabled = Kristal.bordersEnabled
function Kristal.bordersEnabled()
    local id = Kristal.Config and Kristal.Config["borders"]
    if id == "none" or id == "off" or id == "wide" then return false end
    return enabled()
end

local draw_borders = Kristal.drawBorders
function Kristal.drawBorders()
    if not isWide() then return draw_borders() end

    local border = Kristal.getBorder()
    if BORDER_FADING == "OUT" and BORDER_FADE_FROM then
        border = BORDER_FADE_FROM
    end
    LAST_BORDER = border
    if not border then return end

    local w, h = love.graphics.getDimensions()
    local texture
    if not isClass(border) then
        texture = Assets.getTexture("borders/" .. border)
    end

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.scale(w / (BORDER_WIDTH * BORDER_SCALE), h / (BORDER_HEIGHT * BORDER_SCALE))
    Draw.setColor(1, 1, 1, BORDER_ALPHA)
    if texture then
        Draw.draw(texture, 0, 0, 0, BORDER_SCALE)
    else
        border:draw()
    end
    Kristal.callEvent(KRISTAL_EVENT.onBorderDraw, border.id, texture)
    love.graphics.pop()
    Draw.setColor(1, 1, 1, 1)
end

-- Al volver de la carpeta se recargan los mods para detectar los nuevos
local old_focus = love.focus
function love.focus(focus, ...)
    if focus and check_mods and MainMenu and Kristal.getState() == MainMenu and MainMenu.mod_list then
        check_mods = false
        MainMenu.mod_list:reloadMods()
    end
    if old_focus then return old_focus(focus, ...) end
end

-- Mantener "atrás" cierra igual que mantener Escape: Android debe entregarle la tecla al juego
pcall(function()
    local ffi = require("ffi")
    ffi.cdef("int SDL_SetHint(const char *name, const char *value);")
    ffi.load("SDL2").SDL_SetHint("SDL_ANDROID_TRAP_BACK_BUTTON", "1")
end)

local pressed, released = love.keypressed, love.keyreleased
-- Android suelta "atrás" al detectar una pulsación larga (antes de que termine la salida)
local back_since
function love.keypressed(key, ...)
    if key == "appback" then key = "escape" end
    if key == "escape" and not select(2, ...) then back_since = love.timer.getTime() end
    if pressed then return pressed(key, ...) end
end
function love.keyreleased(key, ...)
    if key == "appback" then key = "escape" end
    if key == "escape" and back_since and (...) ~= "touch" then
        local held = love.timer.getTime() - back_since
        back_since = nil
        -- se ignora esa suelta: la salida se completa sola; un toque corto aún cancela
        if held >= 0.3 then return end
    end
    if released then return released(key, ...) end
end
