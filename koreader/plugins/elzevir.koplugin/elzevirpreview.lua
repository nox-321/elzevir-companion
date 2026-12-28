--[[
Aperçu des barres de lecture dans les réglages : une page inventée, avec les barres telles que le livre les montre
(`elzevirbarlayout.lua`).

`bars` : { top, bottom }, chacune avec les champs de `Bars.options` et `enabled`.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Screen = require("device").screen

local Draw = require("elzevirdraw")
local Items = require("elzevirbaritems")
local Layout = require("elzevirbarlayout")
local t = require("elzevirlang").t

local px = Draw.px

local PROSE_FONT = "NotoSerif-Regular.ttf"
local LABEL = 56 -- hauteur de la légende

local Preview = {}

local function paintBar(bb, x, y, width, side, options, measures)
    local groups = { left = {}, center = {}, right = {} }
    for _i, id in ipairs(Items.ORDER) do
        local place = options.items[id]
        local text = place and Items.sample(id, options)
        if text then table.insert(groups[place], { id = id, text = text, shrinkable = Items.SHRINKABLE[id] }) end
    end
    local placed, side_margin = Layout.arrange(groups, options, width, measures.scale)
    Layout.paint(bb, x, y, width, { side = side, options = options, measures = measures, placed = placed,
        side_margin = side_margin, progress = Items.sampleProgress })
    for _i, item in ipairs(placed) do item.widget:free() end
end

--- Dessine une page. `side` : ne montrer que ce côté, l'autre bord est en pointillé.
function Preview.paintPage(bb, x, y, width, height, bars, scale, side)
    bb:paintRect(x, y, width, height, Draw.WHITE)
    local top, bottom = 0, 0
    local measures = {}
    for _i, name in ipairs{ "top", "bottom" } do
        if bars[name].enabled and (not side or side == name) then measures[name] = Layout.measure(bars[name], scale) end
    end
    if measures.top then top = measures.top.height end
    if measures.bottom then bottom = measures.bottom.height end

    local gap = px(18)
    local style = { size = 40 * scale, face = PROSE_FONT, color = Draw.DARK, justified = true, line_height = 0.3 }
    local room = height - top - bottom - 2 * gap
    if room >= Draw.boxHeight("A", width, style) then
        local prose = t("sample.prose") .. " "
        Draw.paintBox(bb, x + px(35), y + top + gap, prose:rep(math.ceil(12 / math.max(scale, 0.3))), width - px(70), style, room)
    end
    if measures.top then paintBar(bb, x, y, width, "top", bars.top, measures.top) end
    if measures.bottom then paintBar(bb, x, y + height - bottom, width, "bottom", bars.bottom, measures.bottom) end

    local thickness = math.max(1, px(3))
    bb:paintBorder(x, y, width, height, thickness, Blitbuffer.COLOR_BLACK, 0)
    if side then
        local edge, dash = side == "top" and y + height - thickness or y, px(20)
        for i = 0, math.floor(width / (2 * dash)) - 1 do
            bb:paintRect(x + (2 * i + 1) * dash, edge, dash, thickness, Draw.WHITE)
        end
    end
end

-- La page est moins large que l'écran : la réduire d'autant montre les textes coupés au même endroit que dans le livre.
local function scaleFor(width)
    return math.min(1, width / Screen:getWidth())
end

--- Bloc d'une page entière. `options` : { height, label }.
function Preview.page(bars, options)
    local height = px(options.height)
    return { height = px(LABEL) + height + px(22), paint = function(bb, x, y, width)
        Draw.line(bb, x, y + px(LABEL / 2), options.label, { size = 33, bold = true, color = Draw.DARK }, width)
        Preview.paintPage(bb, x, y + px(LABEL), width, height, bars, scaleFor(width))
    end }
end

--- Bloc d'un seul côté de la page.
function Preview.side(bars, side, width)
    local bar = bars[side]
    local height = bar.enabled and Layout.measure(bar, scaleFor(width)).height or 0
    height = math.max(px(235), height + px(110))
    local label = t(bar.enabled and "preview.title" or "preview.off")
    return { height = px(LABEL) + height + px(22), paint = function(bb, x, y, block_width)
        Draw.line(bb, x, y + px(LABEL / 2), label, { size = 33, bold = true, color = Draw.DARK }, block_width)
        Preview.paintPage(bb, x, y + px(LABEL), block_width, height, bars, scaleFor(block_width), side)
    end }
end

return Preview
