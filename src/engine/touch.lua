require("src.engine.port")
-- Controles táctiles (port de touch_controls.gd)
local os_name = love.system.getOS()
if os_name ~= "Android" and os_name ~= "iOS" then return end

local CONFIG = "touchconfig.ini"
local atlas = love.graphics.newImage("assets/touch/controls.png")
atlas:setFilter("nearest", "nearest")
local font = love.graphics.newFont("assets/touch/determination.ttf", 24)
local AREA, BACK = 19.675, 45
local KEYS = { z = "confirm", x = "cancel", c = "menu", up = "up", down = "down", left = "left", right = "right", exit = "escape" }

local cfg, edit, fingers, held, sent = nil, false, {}, {}, {}
local stick_x, stick_y = 0, 0
local pending_open, menu_seen, menu_entry = false, nil, nil
local from_menu = false -- el idioma solo se cambia al entrar desde Opciones

local TEXT = {
    [0] = { title = "Config. Táctil", bs = "Tam. Botones", as = "Tam. Análogo", type = "Tipo de Joy.",
        alpha = "Opacidad", pad = "Usar Mando", reset = "REINICIAR", lang = "Idioma: Español",
        option = "Controles táctiles" },
    [1] = { title = "Touch Config", bs = "Button Size", as = "Stick Size", type = "Stick Type",
        alpha = "Opacity", pad = "Use Gamepad", reset = "RESET", lang = "Language: English",
        option = "Touch Controls" },
}

-- Si la imagen del mod no trae el botón de salir (zona 144,96 vacía), se le añade el normal
local function merged_atlas(path)
    local data = love.image.newImageData(path)
    local w, h = data:getDimensions()
    if w < 188 or h < 120 then
        local bigger = love.image.newImageData(math.max(w, 188), math.max(h, 120))
        bigger:paste(data, 0, 0, 0, 0, w, h)
        data = bigger
    end
    for y = 96, 119 do
        for x = 144, 187 do
            local _, _, _, alpha = data:getPixel(x, y)
            if alpha > 0 then return love.graphics.newImage(data) end
        end
    end
    data:paste(love.image.newImageData("assets/touch/controls.png"), 144, 96, 144, 96, 44, 24)
    return love.graphics.newImage(data)
end

-- Un mod puede traer sus botones en assets/touch/controls.png (mismo acomodo que la plantilla)
local default_atlas, atlas_path = atlas, nil
local function pick_atlas()
    local path = Mod and Mod.info and Mod.info.path and (Mod.info.path .. "/assets/touch/controls.png")
    if path == atlas_path then return end
    atlas_path, atlas = path, default_atlas
    if path and love.filesystem.getInfo(path) then
        local ok, image = pcall(merged_atlas, path)
        if ok then
            image:setFilter("nearest", "nearest")
            atlas = image
        end
    end
end

-- Pone la opción debajo de "Gamepad Controls"
local function add_menu_option()
    local menu = MainMenu and MainMenu.options
    if not menu or not menu.options or not menu.options.general then return end
    if menu ~= menu_seen then
        menu_seen = menu
        local list = menu.options.general.options
        local at = #list + 1
        for i, option in ipairs(list) do
            if option.name == "Gamepad Controls" then at = i + 1 end
        end
        menu_entry = { callback = function() pending_open = true end }
        table.insert(list, at, menu_entry)
    end
    menu_entry.name = "Touch Controls"
end

local function view()
    local w, h = love.graphics.getDimensions()
    local s = math.min(w / 640, h / 480)
    return s, (w - 640 * s) / 2, (h - 480 * s) / 2, w / h
end

local function defaults()
    local s, ox, _, aspect = view()
    local side = ox / s
    local r = 640 + side
    if aspect < 1.7 then
        return { zx = r - 165, zy = 412, xx = r - 110, xy = 370, cx = r - 55, cy = 328,
                 ax = 10 - side, ay = 330, bs = 1.8, as = 2.2, type = 0, alpha = 0.4, lang = 0 }
    end
    return { zx = r - 250, zy = 367, xx = r - 174, xy = 296, cx = r - 102, cy = 230,
             ax = 55 - side, ay = 260, bs = 2.5, as = 3.3, type = 0, alpha = 0.5, lang = 0 }
end

local function reset_stick()
    local o = (59 - 41) * cfg.as / 2
    stick_x, stick_y = cfg.ax + o, cfg.ay + o
end

local function load_config()
    if cfg then return end
    cfg = defaults()
    for k, v in (love.filesystem.read(CONFIG) or ""):gmatch("(%w+)=([%-%.%deE]+)") do
        if cfg[k] then cfg[k] = tonumber(v) or cfg[k] end
    end
    reset_stick()
end

local function save_config()
    local out = {}
    for k, v in pairs(cfg) do out[#out + 1] = k .. "=" .. v end
    love.filesystem.write(CONFIG, table.concat(out, "\n"))
end

local function inside(px, py, x, y, w, h)
    return px >= x and px < x + w and py >= y and py < y + h
end

local function rects()
    local s, bs = cfg.as, cfg.bs
    local x, y = cfg.ax, cfg.ay
    local back, area, base = BACK * s, AREA * s, 59 * s
    local full = back * 2 + base
    local r = {
        z = { cfg.zx, cfg.zy, 27 * bs, 29 * bs },
        x = { cfg.xx, cfg.xy, 27 * bs, 29 * bs },
        c = { cfg.cx, cfg.cy, 27 * bs, 29 * bs },
        settings = { 5, 5, 28.5, 37.5 },
        exit = { 606.5, 5, 28.5, 37.5 },
    }
    if edit then
        r.analogp = { x, y, base, base }
    else
        r.up = { x - back, y - back, full, area + back }
        r.down = { x - back, y + base - area, full, area + back }
        r.left = { x - back, y - back, area + back, full }
        r.right = { x + base - area, y - back, area + back, full }
        r.analog = { x - back, y - back, full, full }
    end
    return r
end

local function send(now)
    for key, action in pairs(KEYS) do
        local want = not edit and now[key] ~= nil
        if want and not sent[key] then
            local bind = action ~= "escape" and Input.getPrimaryBind(action, false)
            if type(bind) ~= "string" then bind = action == "confirm" and "z" or action end
            sent[key] = bind
            love.keypressed(bind, bind, false)
        elseif not want and sent[key] then
            love.keyreleased(sent[key], key == "exit" and "touch" or sent[key])
            sent[key] = nil
        end
    end
end

local function edit_tap(px, py)
    local function row(y, key, step, low, high)
        local dir = 0
        if inside(px, py, 451.5, y - 8, 26, 34) then dir = -1
        elseif inside(px, py, 523.5, y - 8, 26, 34) then dir = 1 end
        if dir ~= 0 then
            cfg[key] = math.max(low, math.min(high, math.floor((cfg[key] + dir * step) * 100 + 0.5) / 100))
        end
    end
    row(75, "bs", 0.1, 1, 3)
    row(121, "as", 0.1, 1, 4)
    row(167, "type", 1, 0, 1)
    row(213, "alpha", 0.05, 0, 1)
    if inside(px, py, 250, 274, 144, 28) then cfg.alpha = 0 end
    if inside(px, py, 250, 410, 144, 28) then
        local lang = cfg.lang
        cfg = defaults()
        cfg.lang = lang
    end
    if from_menu and inside(px, py, 220, 340, 200, 30) then cfg.lang = cfg.lang == 1 and 0 or 1 end
end

local function update(tx, ty)
    load_config()
    local now, sx, sy = {}, nil, nil
    local r = rects()
    for _, f in pairs(fingers) do
        for key, q in pairs(r) do
            if inside(f.x, f.y, q[1], q[2], q[3], q[4]) then
                now[key] = f
                if key == "analog" then sx, sy = f.x, f.y end
            end
        end
    end

    local tapped = now.settings and not held.settings
    send(now)
    held = now

    if sx then
        local s = cfg.as
        if sx >= cfg.ax and sx <= cfg.ax + 59 * s then stick_x = sx - 21 * s end
        if sy >= cfg.ay and sy <= cfg.ay + 59 * s then stick_y = sy - 21 * s end
    else
        reset_stick()
    end

    if tapped then
        if edit then save_config() end
        edit = not edit
        from_menu = false
        send(held)
    elseif edit then
        for _, b in ipairs({ { "z", "zx", "zy" }, { "x", "xx", "xy" }, { "c", "cx", "cy" } }) do
            local f = now[b[1]]
            if f then cfg[b[2]], cfg[b[3]] = f.x - 19.5 * cfg.bs, f.y - 18 * cfg.bs end
        end
        local f = now.analogp
        if f then cfg.ax, cfg.ay = f.x - 29.5 * cfg.as, f.y - 29.5 * cfg.as end
        if tx then edit_tap(tx, ty) end
        reset_stick()
    end
end

local function to_game(x, y)
    local s, ox, oy = view()
    return (x - ox) / s, (y - oy) / s
end

function love.touchpressed(id, x, y)
    local gx, gy = to_game(x, y)
    fingers[id] = { x = gx, y = gy }
    update(gx, gy)
end

function love.touchmoved(id, x, y)
    if not fingers[id] then return end
    local gx, gy = to_game(x, y)
    fingers[id] = { x = gx, y = gy }
    update()
end

function love.touchreleased(id)
    fingers[id] = nil
    update()
end

local old_focus = love.focus
function love.focus(focus, ...)
    if focus == false then
        fingers = {}
        if Input then update() end
    end
    if old_focus then return old_focus(focus, ...) end
end

local function sprite(qx, qy, qw, qh, x, y, scale)
    love.graphics.draw(atlas, love.graphics.newQuad(qx, qy, qw, qh, atlas:getDimensions()), x, y, 0, scale, scale)
end

local function label(text, cx, cy)
    love.graphics.print(text, math.floor(cx - font:getWidth(text) / 2), cy - 12)
end

local function draw()
    load_config()
    pick_atlas()
    add_menu_option()
    if pending_open then
        -- se abre aquí y no dentro de la pulsación que eligió la opción
        pending_open, edit, fingers, held = false, true, {}, {}
        from_menu = true
        send(held)
    end
    local text = TEXT[cfg.lang] or TEXT[0]
    local s, ox, oy = view()
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setCanvas()
    love.graphics.setShader()
    love.graphics.translate(ox, oy)
    love.graphics.scale(s)
    love.graphics.setFont(font)
    if edit then
        love.graphics.setColor(0, 0, 0, 0.4)
        love.graphics.rectangle("fill", 0, 0, 640, 480)
        love.graphics.setColor(1, 1, 1, 0.9)
        label(text.title, 320, 33)
        label(text.bs, 199, 84)
        label(text.as, 197, 130)
        label(text.type, 195, 176)
        label(text.alpha, 213, 222)
        label(text.pad, 322, 288)
        label(text.reset, 321, 424)
        if from_menu then label(text.lang, 320, 355) end
        for i, key in ipairs({ "bs", "as", "type", "alpha" }) do
            local y = 75 + (i - 1) * 46
            sprite(142, 83, 41, 9, 459.5, y, 2)
            love.graphics.print(tostring(cfg[key]), 477, y - 4)
        end
    end
    love.graphics.setColor(1, 1, 1, cfg.alpha)
    for _, b in ipairs({ { "z", cfg.zx, cfg.zy, 104 }, { "x", cfg.xx, cfg.xy, 133 }, { "c", cfg.cx, cfg.cy, 162 } }) do
        sprite(b[4], held[b[1]] and 31 or 0, 27, 29, b[2], b[3], cfg.bs)
    end
    sprite(0, 61 * cfg.type, 59, 59, cfg.ax, cfg.ay, cfg.as)
    if cfg.type == 0 then
        sprite(61, 0, 41, 41, stick_x, stick_y, cfg.as)
    else
        sprite(0, 122, 41, 41, stick_x, stick_y, cfg.as)
    end
    -- el botón se oculta para que se vea la animación de salida
    if not (Input and Input.keyDown("escape")) then
        sprite(held.settings and 83 or 61, 43, 19, 24, 5, 5, 1.5)
    end
    love.graphics.setColor(1, 1, 1, cfg.alpha)
    sprite(held.exit and 166 or 144, 96, 19, 24, 606.5, 5, 1.5)
    love.graphics.pop()
end

local old_draw = love.draw
function love.draw(...)
    old_draw(...)
    draw()
end
