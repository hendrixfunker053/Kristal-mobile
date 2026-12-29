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

-- Borde extra "Wide": pantalla completa con el arte dinámico a los lados
local function baseBorder()
    return Kristal.Config and Kristal.Config["borders"] == "wide" and "dynamic" or nil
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

local get_border = Kristal.getBorder
function Kristal.getBorder()
    local base = baseBorder()
    if not base then return get_border() end
    local id = Kristal.Config["borders"]
    Kristal.Config["borders"] = base
    local ok, border = pcall(get_border)
    Kristal.Config["borders"] = id
    return ok and border or nil
end

-- "None" y "Wide" usan todo el alto; el resto se ve como siempre
local enabled = Kristal.bordersEnabled
function Kristal.bordersEnabled()
    local id = Kristal.Config and Kristal.Config["borders"]
    if id == "none" or id == "off" or baseBorder() then return false end
    return enabled()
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

local canvas, quads

local function drawSides()
    if not baseBorder() then return end
    local border = Kristal.getBorder()
    if not border then return end

    local w, h = love.graphics.getDimensions()
    local side = (w - h * 4 / 3) / 2
    if side <= 0 then return end

    local cw, ch = BORDER_WIDTH * BORDER_SCALE, BORDER_HEIGHT * BORDER_SCALE
    local column, top = (cw - SCREEN_WIDTH) / 2, (ch - SCREEN_HEIGHT) / 2
    if not canvas then
        canvas = love.graphics.newCanvas(cw, ch)
        canvas:setFilter("nearest", "nearest")
        quads = {
            love.graphics.newQuad(0, top, column, SCREEN_HEIGHT, cw, ch),
            love.graphics.newQuad(cw - column, top, column, SCREEN_HEIGHT, cw, ch)
        }
    end

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setShader()
    love.graphics.setScissor()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 1)
    love.graphics.setColor(1, 1, 1, 1)
    if type(border) == "string" then
        love.graphics.draw(Assets.getTexture("borders/" .. border), 0, 0, 0, BORDER_SCALE)
    else
        border:draw()
    end
    love.graphics.setCanvas()
    love.graphics.origin()
    love.graphics.setColor(1, 1, 1, 1)
    local sx, sy = side / column, h / SCREEN_HEIGHT
    love.graphics.draw(canvas, quads[1], 0, 0, 0, sx, sy)
    love.graphics.draw(canvas, quads[2], w - side, 0, 0, sx, sy)
    love.graphics.pop()
end

local draw = love.draw
function love.draw(...)
    draw(...)
    drawSides()
end
