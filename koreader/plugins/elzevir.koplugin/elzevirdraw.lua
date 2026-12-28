--[[
Dessin des écrans du module : échelle, textes, icônes et contrôles. Rien ne garde d'état ici, sauf l'échelle.

Les mesures sont données pour un écran de 1404 pixels de large (`Draw.px`) et suivent la taille de l'écran, et la densité
choisie dans KOReader. Une densité très grande est limitée par la largeur : les textes ne sortent pas de l'écran.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local ImageWidget = require("ui/widget/imagewidget")
local Screen = require("device").screen
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")

local REFERENCE = 2.34 -- `scaleBySize` d'un écran de 1404 pixels
local MIN_WIDTH = 1230 -- largeur minimale, dans les mesures ci-dessus
local MIN_HEIGHT = 1230

local FOLDER = debug.getinfo(1, "S").source:match("^@(.*)/") or "."

local Draw = {
    BLACK = Blitbuffer.COLOR_BLACK,
    WHITE = Blitbuffer.COLOR_WHITE,
    GRAY = Blitbuffer.COLOR_DARK_GRAY, -- traits, et ce qui n'est pas disponible
    DARK = Blitbuffer.gray(0.75),      -- textes secondaires
    GRAY_FILL = Blitbuffer.gray(0.2),
    LIGHT = Blitbuffer.gray(0.12),
}

local unit, scale = 1, 1

--- À appeler avant de mesurer : l'écran a pu tourner, ou sa densité changer.
function Draw.measure()
    unit = Screen:scaleBySize(1000) / 1000
    scale = math.min(unit / REFERENCE, Screen:getWidth() / MIN_WIDTH, Screen:getHeight() / MIN_HEIGHT)
end

function Draw.px(size)
    return math.floor(size * scale + 0.5)
end

--- Police à cette taille ; `name` : fichier, celle des textes de KOReader par défaut ou s'il est illisible.
function Draw.face(size, name)
    local points = size * scale / unit
    return name and Font:getFace(name, points) or Font:getFace("cfont", points)
end

--- Textes. `style` : { size, bold, color, background, face = fichier, align, line_height }

local function line(text, style, max)
    return TextWidget:new{
        text = text,
        face = Draw.face(style.size, style.face),
        bold = style.bold,
        fgcolor = style.color or Draw.BLACK,
        max_width = max,
    }
end

function Draw.width(text, style)
    local widget = line(text, style)
    local width = widget:getSize().w
    widget:free()
    return width
end

--- Une ligne, centrée en hauteur sur `middle`, raccourcie au-delà de `max`. `style.align` : où est `x` (« left » par
--- défaut, « center », « right »). Renvoie sa largeur.
function Draw.line(bb, x, middle, text, style, max)
    local widget = line(text, style, max)
    local size = widget:getSize()
    if style.align == "center" then
        x = x - math.floor(size.w / 2)
    elseif style.align == "right" then
        x = x - size.w
    end
    widget:paintTo(bb, math.floor(x), math.floor(middle - size.h / 2))
    widget:free()
    return size.w
end

--- Texte sur plusieurs lignes : widget à peindre par `paintTo`. `height` : hauteur au plus, facultative.
function Draw.box(text, width, style, height)
    return TextBoxWidget:new{
        text = text,
        face = Draw.face(style.size, style.face),
        bold = style.bold,
        width = math.max(width, 1),
        height = height,
        height_overflow_show_ellipsis = height ~= nil,
        fgcolor = style.color or Draw.BLACK,
        bgcolor = style.background or Draw.WHITE,
        alignment = style.align or "left",
        justified = style.justified,
        line_height = style.line_height or 0.28,
    }
end

--- Hauteur d'un texte sur plusieurs lignes.
function Draw.boxHeight(text, width, style)
    local box = Draw.box(text, width, style)
    local height = box:getSize().h
    box:free()
    return height
end

function Draw.paintBox(bb, x, y, text, width, style, height)
    local box = Draw.box(text, width, style, height)
    box:paintTo(bb, math.floor(x), math.floor(y))
    box:free()
end

--- Icônes et contrôles, centrés en hauteur sur `middle`

--- `name` : fichier du dossier `icons`.
function Draw.icon(bb, name, x, middle, size)
    size = Draw.px(size)
    local image = ImageWidget:new{ file = FOLDER .. "/icons/" .. name .. ".svg", width = size, height = size, alpha = true,
        original_in_nightmode = false } -- mode nuit : l'icône s'inverse avec l'écran
    image:paintTo(bb, math.floor(x), math.floor(middle - size / 2))
    image:free()
end

function Draw.switch(bb, x, middle, on)
    local px = Draw.px
    local width, height = px(118), px(62)
    local radius, top = math.floor(height / 2), math.floor(middle - height / 2)
    if on then
        bb:paintRoundedRect(x, top, width, height, Draw.BLACK, radius)
        bb:paintCircle(x + width - radius, top + radius, px(21), Draw.WHITE)
    else
        bb:paintBorder(x, top, width, height, px(4), Draw.BLACK, radius)
        bb:paintCircle(x + radius, top + radius, px(20), Draw.BLACK)
        bb:paintCircle(x + radius, top + radius, px(16), Draw.WHITE)
    end
end

--- Pastille « ! », centrée sur `x`. `inverse` : blanche, sur fond noir.
function Draw.badge(bb, x, middle, inverse)
    local px = Draw.px
    bb:paintCircle(x, middle, px(30), inverse and Draw.WHITE or Draw.BLACK)
    Draw.line(bb, x, middle, "!", { size = 42, bold = true, color = inverse and Draw.BLACK or Draw.WHITE, align = "center" })
end

--- Chevron vers la droite, dont la pointe est en `x`.
function Draw.chevron(bb, x, middle, color)
    local px = Draw.px
    for i = 0, px(17) do
        bb:paintRect(x - px(24) + i, middle - px(17) + i, px(6), px(3), color)
        bb:paintRect(x - px(24) + i, middle + px(17) - i, px(6), px(3), color)
    end
end

function Draw.radio(bb, x, middle, on)
    local px = Draw.px
    local center = x + px(28)
    bb:paintCircle(center, middle, px(28), Draw.BLACK)
    bb:paintCircle(center, middle, px(24), Draw.WHITE)
    if on then bb:paintCircle(center, middle, px(15), Draw.BLACK) end
end

function Draw.checkbox(bb, x, middle, on)
    local px = Draw.px
    local size = px(56)
    local top = math.floor(middle - size / 2)
    if not on then return bb:paintBorder(x, top, size, size, px(4), Draw.BLACK, px(10)) end
    bb:paintRoundedRect(x, top, size, size, Draw.BLACK, px(10))
    local thickness, height = px(5), px(8)
    for i = 0, px(11) do bb:paintRect(x + px(13) + i, top + px(25) + i, thickness, height, Draw.WHITE) end
    for i = 0, px(20) do bb:paintRect(x + px(24) + i, top + px(36) - i, thickness, height, Draw.WHITE) end
end

--- Bouton : { label, primary, dim }.
function Draw.button(bb, x, y, width, height, button)
    local px = Draw.px
    local color = Draw.BLACK
    if button.dim then
        bb:paintBorder(x, y, width, height, px(3), Draw.GRAY, px(22))
        color = Draw.GRAY
    elseif button.primary then
        bb:paintRoundedRect(x, y, width, height, Draw.BLACK, px(22))
        color = Draw.WHITE
    else
        bb:paintBorder(x, y, width, height, px(4), Draw.BLACK, px(22))
    end
    -- Un libellé trop long est écrit plus petit plutôt que coupé.
    local room, size = width - px(36), button.size or 40
    while size > 26 and Draw.width(button.label, { size = size, bold = true }) > room do size = size - 2 end
    Draw.line(bb, x + width / 2, y + height / 2, button.label, { size = size, bold = true, color = color, align = "center" }, room)
end

return Draw
