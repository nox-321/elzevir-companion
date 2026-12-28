--[[
Blocs qui composent les pages de la fenêtre (`elzevirwindow.lua`) et les boîtes de dialogue (`elzevirdialog.lua`).

Un bloc : { height, paint(bb, x, y, width, touch), rule, keep, space }.
  · `touch(x, y, largeur, hauteur, action)` déclare une zone d'appui.
  · `rule` : un trait le sépare du bloc suivant, s'il en a un aussi ; `keep` : reste sur la même page que le suivant ;
    `space` : simple espace, inutile en haut d'une page.
Chaque bloc est mesuré à sa création, pour la largeur `width` de `Blocks.new(width)`. Un titre trop long passe à la ligne :
aucun texte n'est coupé, sauf les noms de livres et de fichiers quand la page le demande (`title_lines`).
]]

local Draw = require("elzevirdraw")

local px = Draw.px

local TITLE = 42
local VALUE = 38
local SUB = 34

local Blocks = {}
Blocks.__index = Blocks

function Blocks.new(width)
    return setmetatable({ width = width }, Blocks)
end

function Blocks:space(height) -- luacheck: ignore self
    return { height = px(height), space = true, paint = function() end }
end

--- Intertitre.
function Blocks:section(title)
    local style = { size = 33, bold = true, color = Draw.DARK }
    local text_height = Draw.boxHeight(title, self.width, style)
    local height = px(46) + text_height
    return { height = height, keep = true, paint = function(bb, x, y, width)
        Draw.paintBox(bb, x, y + height - text_height - px(10), title, width, style)
    end }
end

--- Paragraphe. `options` : { small, before, after, bold, align }.
function Blocks:text(text, options)
    options = options or {}
    local style = { size = options.small and SUB or 36, color = options.small and Draw.DARK or nil, bold = options.bold,
        align = options.align }
    local before = px(options.before or (options.small and 24 or 10))
    local text_height = Draw.boxHeight(text, self.width, style)
    return { height = before + text_height + px(options.after or 20), paint = function(bb, x, y, width)
        Draw.paintBox(bb, x, y + before, text, width, style)
    end }
end

--- Ligne : { icon, title, sub, value, nav, toggle, radio, check, dim, tap, title_lines, height, compact, control, control_width }.
--- `check` : vrai, faux, ou « no » s'il est impossible. `control(bb, droite, milieu, touch)` dessine ce qui est à droite.
function Blocks:row(options)
    local left = options.icon and px(142) or (options.radio ~= nil or options.check ~= nil) and px(88) or 0
    local right = options.nav and px(58) or 0
    if options.toggle ~= nil then right = right + px(150) end
    if options.control_width then right = right + options.control_width + px(24) end
    local color = options.dim and Draw.GRAY or Draw.BLACK
    local value_style = { size = VALUE, color = color, align = "right" }
    local value_width = options.value and math.min(Draw.width(options.value, value_style), math.floor(self.width * 0.45)) or 0
    if value_width > 0 then right = right + value_width + px(28) end
    local text_width = self.width - left - right

    local title_style = { size = options.title_size or TITLE, bold = true, color = color, line_height = 0.15 }
    local sub_style = { size = SUB, color = options.dim and Draw.GRAY or Draw.DARK, line_height = 0.2 }
    local title_limit
    local title_height = Draw.boxHeight(options.title, text_width, title_style)
    if options.title_lines then
        title_limit = options.title_lines * Draw.boxHeight("A", text_width, title_style)
        title_height = math.min(title_height, title_limit)
    end
    local sub_height = options.sub and Draw.boxHeight(options.sub, text_width, sub_style) or 0
    local gap = options.sub and px(6) or 0
    local content = title_height + gap + sub_height
    local height = options.height or options.compact and content + px(26)
        or math.max(px(options.icon and 150 or 122), content + px(options.icon and 44 or 52))

    return { height = height, rule = options.rule ~= false, paint = function(bb, x, y, width, touch)
        local middle = y + math.floor(height / 2)
        if options.icon then
            local size = px(106)
            bb:paintBorder(x, middle - math.floor(size / 2), size, size, px(3), color, px(18))
            Draw.icon(bb, options.icon, x + px(21), middle, 64)
        elseif options.radio ~= nil then
            Draw.radio(bb, x + px(2), middle, options.radio)
        elseif options.check == "no" then
            Draw.icon(bb, "fermer", x + px(4), middle, 52)
        elseif options.check ~= nil then
            Draw.checkbox(bb, x + px(2), middle, options.check)
        end
        local top = middle - math.floor(content / 2)
        Draw.paintBox(bb, x + left, top, options.title, text_width, title_style, title_limit)
        if options.sub then Draw.paintBox(bb, x + left, top + title_height + gap, options.sub, text_width, sub_style) end
        local edge = x + width
        if options.nav then
            Draw.icon(bb, "droite", edge - px(48), middle, 48)
            edge = edge - px(58)
        end
        if options.toggle ~= nil then
            Draw.switch(bb, edge - px(118), middle, options.toggle)
            edge = edge - px(150)
        end
        if options.tap then touch(x - px(28), y, width + px(56), height, options.tap) end
        if options.control then options.control(bb, edge, middle, touch) end
        if value_width > 0 then Draw.line(bb, edge - px(10), middle, options.value, value_style, value_width) end
    end }
end

--- Choix en segments à droite d'un titre : { title, tap, value, choices = { { id, label, quiet = choix discret } }, set(id) }.
--- Si la largeur manque, ils passent sous le titre.
function Blocks:segments(options)
    local cell = px(110)
    for _i, choice in ipairs(options.choices) do
        cell = math.max(cell, Draw.width(choice.label, { size = 32, bold = true }) + px(28))
    end
    local total = cell * #options.choices
    local box_height, touch_height = px(84), px(112)

    local function paintChoices(bb, x, middle, touch)
        local top = middle - math.floor(box_height / 2)
        bb:paintBorder(x, top, total, box_height, px(3), Draw.BLACK, px(16))
        for i, choice in ipairs(options.choices) do
            local cell_x, on = x + (i - 1) * cell, choice.id == options.value
            if on then
                bb:paintRoundedRect(cell_x, top, cell, box_height, choice.quiet and Draw.GRAY_FILL or Draw.BLACK, px(16))
                if choice.quiet then bb:paintBorder(x, top, total, box_height, px(3), Draw.BLACK, px(16)) end
            elseif i > 1 and options.choices[i - 1].id ~= options.value then
                bb:paintRect(cell_x, top + px(18), math.max(1, px(2)), box_height - px(36), Draw.GRAY)
            end
            Draw.line(bb, cell_x + cell / 2, middle, choice.label,
                { size = 32, bold = on, color = on and not choice.quiet and Draw.WHITE or Draw.BLACK, align = "center" })
            touch(cell_x, middle - math.floor(touch_height / 2), cell, touch_height, function() options.set(choice.id) end)
        end
    end

    if self.width - total > px(330) then
        return self:row{ title = options.title, title_size = 39, nav = options.tap ~= nil, tap = options.tap,
            control_width = total, control = function(bb, edge, middle, touch) paintChoices(bb, edge - total - px(10), middle, touch) end }
    end
    local row = self:row{ title = options.title, title_size = 39, nav = options.tap ~= nil, tap = options.tap }
    return { height = row.height + touch_height, rule = true, paint = function(bb, x, y, width, touch)
        row.paint(bb, x, y, width, touch)
        paintChoices(bb, x, y + row.height + math.floor(box_height / 2), touch)
    end }
end

local BUTTON_GAP = 28

--- Les libellés de ces boutons tiennent-ils côte à côte sans devenir trop petits ?
function Blocks:fitButtons(list)
    local room = math.floor((self.width - px(BUTTON_GAP) * (#list - 1)) / #list) - px(36)
    for _i, button in ipairs(list) do
        if Draw.width(button.label, { size = 32, bold = true }) > room then return false end
    end
    return true
end

--- Boutons côte à côte : liste de { label, tap, primary } ; sans `tap`, le bouton est grisé.
function Blocks:buttons(list, options) -- luacheck: ignore self
    options = options or {}
    local before, height = px(options.before or 20), px(118)
    return { height = before + height + px(options.after or 22), paint = function(bb, x, y, width, touch)
        local gap = px(BUTTON_GAP)
        local button_width = math.floor((width - gap * (#list - 1)) / #list)
        for i, button in ipairs(list) do
            local button_x = x + (i - 1) * (button_width + gap)
            Draw.button(bb, button_x, y + before, button_width, height,
                { label = button.label, primary = button.primary, dim = not button.tap })
            if button.tap then touch(button_x, y + before, button_width, height, button.tap) end
        end
    end }
end

--- Bandeau noir avec la pastille « ! » : { label, tap }.
function Blocks:banner(options) -- luacheck: ignore self
    local height = px(130)
    return { height = height + px(26), paint = function(bb, x, y, width, touch)
        local middle = y + math.floor(height / 2)
        bb:paintRoundedRect(x, y, width, height, Draw.BLACK, px(22))
        Draw.badge(bb, x + px(66), middle, true)
        Draw.line(bb, x + px(122), middle, options.label, { size = 42, bold = true, color = Draw.WHITE }, width - px(200))
        Draw.chevron(bb, x + width - px(40), middle, Draw.WHITE)
        touch(x, y, width, height, options.tap)
    end }
end

--- Encadré : { title, icon, text, strong, lines = { { nom, valeur, alert, tap } }, after }. Une ligne en alerte est blanche sur
--- fond noir, et mène à la page qui l'explique.
function Blocks:card(options)
    local inner = self.width - px(80)
    local title_style = { size = 43, bold = true, line_height = 0.15 }
    local text_style = { size = 36 }
    local title_width = inner - (options.icon and px(80) or 0)
    local title_height = options.title and Draw.boxHeight(options.title, title_width, title_style) or 0
    local text_height = options.text and Draw.boxHeight(options.text, inner, text_style) or 0

    -- Nom à gauche, valeur à droite ; sur deux étages si les deux ne tiennent pas côte à côte.
    local lines, lines_height = {}, 0
    for _i, entry in ipairs(options.lines or {}) do
        local name_style = { size = 35, color = entry.alert and Draw.WHITE or Draw.DARK, bold = entry.alert }
        local value_style = { size = 36, bold = true, color = entry.alert and Draw.WHITE or nil }
        local room = inner - (entry.alert and px(44) or 0)
        local item = { entry = entry, name_style = name_style, value_style = value_style, room = room }
        if Draw.width(entry[1], name_style) + Draw.width(entry[2], value_style) + px(30) <= room then
            item.height = px(entry.alert and 82 or 64)
        else
            item.stacked = true
            value_style.line_height, value_style.background = 0.15, entry.alert and Draw.BLACK or nil
            item.value_height = Draw.boxHeight(entry[2], room, value_style)
            item.height = px(58) + item.value_height + px(16)
        end
        lines_height = lines_height + item.height
        table.insert(lines, item)
    end

    local padding = px(26)
    local height = 2 * padding + lines_height + (options.title and title_height + px(18) or 0) + (options.text and text_height + px(6) or 0)
    return { height = height + px(options.after or 22), paint = function(bb, x, y, width, touch)
        bb:paintBorder(x, y, width, height, px(options.strong and 7 or 3), Draw.BLACK, px(24))
        local left, top = x + px(40), y + padding
        if options.title then
            if options.icon then Draw.icon(bb, options.icon, left, top + math.floor(title_height / 2), 58) end
            Draw.paintBox(bb, left + (options.icon and px(80) or 0), top, options.title, title_width, title_style)
            top = top + title_height + px(18)
        end
        if options.text then
            Draw.paintBox(bb, left, top, options.text, inner, text_style)
            top = top + text_height + px(6)
        end
        for _i, item in ipairs(lines) do
            local entry, middle = item.entry, top + math.floor(item.height / 2)
            if entry.alert then
                bb:paintRoundedRect(x + px(16), top + px(3), width - px(32), item.height - px(6), Draw.BLACK, px(16))
                Draw.chevron(bb, x + width - px(40), middle, Draw.WHITE)
            end
            if item.stacked then
                Draw.line(bb, left, top + px(34), entry[1], item.name_style, item.room)
                Draw.paintBox(bb, left, top + px(58), entry[2], item.room, item.value_style)
            else
                Draw.line(bb, left, middle, entry[1], item.name_style)
                item.value_style.align = "right"
                Draw.line(bb, left + item.room, middle, entry[2], item.value_style)
            end
            if entry.tap then touch(x, top, width, item.height, entry.tap) end
            top = top + item.height
        end
    end }
end

--- Champ à remplir : { label, value, hint, tap }.
function Blocks:field(options) -- luacheck: ignore self
    return { height = px(190), paint = function(bb, x, y, width, touch)
        Draw.line(bb, x, y + px(32), options.label, { size = 35, bold = true }, width)
        bb:paintBorder(x, y + px(62), width, px(110), px(3), Draw.BLACK, px(16))
        local empty = options.value == ""
        Draw.line(bb, x + px(34), y + px(117), empty and options.hint or options.value,
            { size = 41, color = empty and Draw.GRAY or nil }, width - px(68))
        touch(x, y, width, px(186), options.tap)
    end }
end

--- Réglage d'un nombre : { value, min, max, default, step, unit, default_label, set(valeur) }.
function Blocks:stepper(options) -- luacheck: ignore self
    local function set(value)
        value = math.max(options.min, math.min(options.max, value))
        if value ~= options.value then options.set(value) end
    end
    return { height = px(550), paint = function(bb, x, y, width, touch)
        local function key(key_x, key_y, key_width, key_height, label, size, value)
            bb:paintBorder(key_x, key_y, key_width, key_height, px(4), Draw.BLACK, px(24))
            Draw.line(bb, key_x + key_width / 2, key_y + key_height / 2, label, { size = size, bold = true, align = "center" },
                key_width - px(20))
            touch(key_x, key_y, key_width, key_height, function() set(value) end)
        end
        local side = px(210)
        key(x, y + px(20), side, side, "−", 100, options.value - 1)
        key(x + width - side, y + px(20), side, side, "+", 100, options.value + 1)
        Draw.line(bb, x + width / 2, y + px(105), tostring(options.value), { size = 130, bold = true, align = "center" })
        Draw.line(bb, x + width / 2, y + px(205), options.unit, { size = 35, color = Draw.DARK, align = "center" },
            width - 2 * side - px(30))

        -- Réglette : un appui n'importe où dessus.
        local thickness, knob = px(14), px(30)
        local middle, radius = y + px(315), math.floor(thickness / 2)
        local bar = middle - radius
        bb:paintRoundedRect(x, bar, width, thickness, Draw.LIGHT, radius)
        bb:paintBorder(x, bar, width, thickness, math.max(1, px(2)), Draw.BLACK, radius)
        local position = math.floor((width - 2 * knob) * (options.value - options.min) / (options.max - options.min))
        bb:paintRoundedRect(x, bar, position + knob, thickness, Draw.BLACK, radius)
        bb:paintCircle(x + knob + position, middle, knob, Draw.BLACK)
        local stops = 20
        for i = 0, stops do
            local from, to = x + math.floor(width * i / (stops + 1)), x + math.floor(width * (i + 1) / (stops + 1))
            touch(from, middle - px(50), to - from, px(100), function()
                set(math.floor(options.min + (options.max - options.min) * i / stops + 0.5))
            end, true)
        end
        Draw.line(bb, x, middle + px(60), tostring(options.min), { size = 32, color = Draw.DARK })
        Draw.line(bb, x + width, middle + px(60), tostring(options.max), { size = 32, color = Draw.DARK, align = "right" })

        local gap = px(24)
        local quarter = math.floor((width - 3 * gap) / 4)
        local row = y + px(415)
        key(x, row, quarter, px(105), "− " .. options.step, 38, options.value - options.step)
        key(x + quarter + gap, row, 2 * quarter + gap, px(105), options.default_label, 38, options.default)
        key(x + 3 * (quarter + gap), row, quarter, px(105), "+ " .. options.step, 38, options.value + options.step)
    end }
end

return Blocks
