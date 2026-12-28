--[[
Mise en place et dessin d'une barre de lecture : partagés par le livre ouvert (`elzevirbars.lua`) et par l'aperçu des
réglages (`elzevirpreview.lua`), qui montre donc la même chose.

`scale` : 1 en lecture ; moins pour un aperçu réduit.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Screen = require("device").screen
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")

local Items = require("elzevirbaritems")

local Layout = {}

-- Une mesure de l'écran, réduite sans jamais disparaître.
local function scaled(size, scale)
    return scale == 1 and size or math.max(1, math.floor(size * scale + 0.5))
end

--- Mesures d'une barre : { height, text, progress, gap, margin, scale }. `options` : voir `Bars.options`.
function Layout.measure(options, scale)
    scale = scale or 1
    local gap = scaled(Size.padding.small, scale)
    local has_text = false
    for _i, id in ipairs(Items.ORDER) do has_text = has_text or options.items[id] end
    local text = 0
    if has_text then
        local sample = TextWidget:new{ text = "0", face = Font:getFace("cfont", options.size * scale), bold = true }
        text = sample:getSize().h
        sample:free()
    end
    local separator = options.separator and scaled(Size.line.medium, scale) + gap or 0
    local progress = options.progress and scaled(Screen:scaleBySize(5), scale) + gap or 0
    local margin = math.floor(options.margin * scale)
    return { height = margin + text + separator + progress, text = text, progress = progress, gap = gap, margin = margin, scale = scale }
end

--- Coupe et place les textes sur `screen_width` : liste de { widget, x, left }, puis la marge des côtés.
--- `groups` : position → liste de { id, text, shrinkable }.
function Layout.arrange(groups, options, screen_width, scale)
    scale = scale or 1
    local face = Font:getFace("cfont", options.size * scale)
    local side_margin = scaled(Size.padding.small + Screen:scaleBySize(5), scale)
    local spacing = scaled(Screen:scaleBySize(8), scale)
    local total = screen_width - 2 * side_margin
    local widths = {}
    for place, items in pairs(groups) do
        widths[place] = 0
        for i, item in ipairs(items) do
            item.widget = TextWidget:new{ text = item.text, face = face, bold = item.id == "title" }
            item.width = item.widget:getSize().w
            widths[place] = widths[place] + item.width + (i > 1 and spacing or 0)
        end
    end
    local max = {}
    max.left, max.center, max.right = Items.share(widths.left, widths.center, widths.right, total, 2 * spacing)
    local placed = {}
    for place, items in pairs(groups) do
        local group, width = {}, 0
        for i, item_width in ipairs(Items.fit(items, max[place], spacing)) do
            local widget = items[i].widget
            if item_width > 0 then
                if item_width < items[i].width then widget:setMaxWidth(item_width) end
                if #group > 0 then width = width + spacing end
                table.insert(group, { widget = widget, x = width, left = place == "left" })
                width = width + widget:getSize().w
            else
                widget:free()
            end
        end
        local x = side_margin
        if place == "center" then x = math.floor((screen_width - width) / 2) end
        if place == "right" then x = screen_width - side_margin - width end
        for _i, item in ipairs(group) do
            item.x = item.x + x
            table.insert(placed, item)
        end
    end
    return placed, side_margin
end

local function paintProgress(bb, x, y, width, scale, progress, marks)
    local height, line = scaled(Screen:scaleBySize(5), scale), scaled(Size.line.medium, scale)
    bb:paintRect(x, y + math.floor(height / 2), width, line, Blitbuffer.COLOR_DARK_GRAY)
    local thick = scaled(Screen:scaleBySize(2), scale)
    bb:paintRect(x, y + math.floor((height - thick) / 2), math.floor(width * progress), thick, Blitbuffer.COLOR_BLACK)
    for _i, mark in ipairs(marks) do
        bb:paintRect(x + math.floor((width - line) * mark), y, line, height, Blitbuffer.COLOR_BLACK)
    end
end

--- Dessine une barre dont le haut est en `y`. `bar` : { side, options, measures, placed, side_margin, progress = fonction qui
--- renvoie la part lue et les repères des chapitres, skip_left = le coin gauche est pris }.
function Layout.paint(bb, x, y, width, bar)
    local options, measures = bar.options, bar.measures
    local height, line = measures.height, scaled(Size.line.medium, measures.scale)
    local inner_x, inner_width = x + bar.side_margin, width - 2 * bar.side_margin
    local text_y = bar.side == "top" and y + measures.margin or y + height - measures.margin - measures.text
    if options.separator then
        bb:paintRect(inner_x, bar.side == "top" and y + height - line or y, inner_width, line, Blitbuffer.COLOR_DARK_GRAY)
    end
    if options.progress then
        local progress, marks = bar.progress()
        paintProgress(bb, inner_x, text_y - measures.progress, inner_width, measures.scale, progress, marks)
    end
    for _i, item in ipairs(bar.placed) do
        if not (bar.skip_left and item.left) then item.widget:paintTo(bb, x + item.x, text_y) end
    end
end

return Layout
