--[[
Barre du haut en lecture : titre centré, heure à droite, sans trait de séparation.

PRÉREQUIS
  Laisser la « Barre d'état alternative » de KOReader désactivée, sinon deux barres se superposent.

COMMENT ÇA MARCHE (et le piège à ne pas reproduire)
  La barre est un « view module » de ReaderView : le lecteur la peint lui-même par-dessus la page,
  dans le même blitbuffer, comme ReaderFooter.
  ⚠ NE PAS utiliser UIManager:show() : cela empile un widget plein écran qui capture TOUTES les
  entrées (taps, gestes, boutons) et rend KOReader inutilisable.

  La hauteur de la barre s'ajoute à la marge haute au moment où KOReader applique les marges
  (`setPageMargins`, appelé seulement par ReaderTypeset avec des valeurs absolues) : elle survit
  donc aux changements de marges, de police, de barre d'état et à la rotation, sans cumul ni second
  rendu à l'ouverture. Les réglages du livre gardent la marge choisie par l'utilisateur.
  ⚠ Mesurer le cadre de la barre, PAS le TopContainer qui l'enveloppe : sa taille est celle de
  l'écran, et crengine plafonne alors la marge à 1/3 de la hauteur.

  Tout est posé sur le livre ouvert, rien sur les classes de KOReader : barre désactivée, il n'en
  reste rien.

LIMITES CONNUES
  · EPUB et autres formats de crengine seulement (pas les PDF).
  · Mode défilement continu : crengine n'y applique pas de marge haute, la barre recouvre le haut
    du texte.
  · Le titre est tronqué avec « … » s'il dépasse un tiers de la largeur.
]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local RightContainer = require("ui/widget/container/rightcontainer")
local Screen = require("device").screen
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local TopContainer = require("ui/widget/container/topcontainer")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local FONT_SIZE = 14
local CLOCK_REFRESH_S = 20
local CLOCK_RIGHT_MARGIN = 5   -- px (mis à l'échelle de l'écran), en plus du padding du cadre
local MODULE = "elzevir_topbar"

local Topbar = {}

-- Cadre de la barre (sa hauteur est celle à réserver) et widget de l'heure.
local function buildFrame(title)
    local screen_w = Screen:getWidth()
    local face = Font:getFace("cfont", FONT_SIZE)
    local pad = Size.padding.small
    local cell_w = math.floor((screen_w - 2 * pad) / 3)

    local title_w = TextWidget:new{
        text = title,
        face = face,
        bold = true,
        max_width = cell_w - pad,
    }
    local clock_w = TextWidget:new{
        text = os.date("%H:%M"),
        face = face,
    }

    local row_h = math.max(title_w:getSize().h, clock_w:getSize().h)

    -- Marge supplémentaire à droite de l'heure (un FrameContainer sans bordure
    -- dont le padding_right décale le texte vers la gauche).
    local clock_padded = FrameContainer:new{
        bordersize = 0,
        padding = 0,
        padding_right = Screen:scaleBySize(CLOCK_RIGHT_MARGIN),
        clock_w,
    }

    local row = HorizontalGroup:new{
        align = "center",
        HorizontalSpan:new{ width = cell_w },
        CenterContainer:new{ dimen = Geom:new{ w = cell_w, h = row_h }, title_w },
        RightContainer:new{ dimen = Geom:new{ w = cell_w, h = row_h }, clock_padded },
    }

    local frame = FrameContainer:new{
        bordersize = 0,          -- pas de trait de séparation
        padding = pad,
        padding_bottom = 0,
        background = Blitbuffer.COLOR_WHITE,
        row,
    }

    return frame, clock_w
end

local function barHeight()
    local ok, frame = pcall(buildFrame, "")
    return ok and frame:getSize().h or 0
end

local Bar = {}
Bar.__index = Bar

function Bar:build()
    local props = self.ui.doc_props or {}
    local frame, clock = buildFrame(props.display_title or props.title or "")
    self.widget = TopContainer:new{ dimen = Screen:getSize(), frame }
    self.width = Screen:getWidth()
    self.clock = clock
end

function Bar:paintTo(bb, x, y)
    if self.width ~= Screen:getWidth() then self:build() end -- rotation ou redimensionnement
    self.widget:paintTo(bb, x, y)
end

--- Pose la barre sur le livre qui s'ouvre, avant que KOReader n'applique les marges.
function Topbar.attach(ui)
    if not ui.document or not ui.document.getPageMargins or not ui.view or ui.view.view_modules[MODULE] then return end
    local setPageMargins = ui.document.setPageMargins
    -- KOReader pose lui-même sa version sur le livre (cache des appels à crengine) : la garder.
    local previous = rawget(ui.document, "setPageMargins")
    ui.document.setPageMargins = function(document, left, top, right, bottom)
        return setPageMargins(document, left, top + barHeight(), right, bottom)
    end
    local bar = setmetatable({ ui = ui, setPageMargins = previous }, Bar)
    -- Rien à peindre tant que le titre n'est pas connu (`Topbar.start`).
    bar.paintTo = function() end
    ui.view:registerViewModule(MODULE, bar)
end

--- Construit la barre, une fois le livre prêt, et fait avancer l'heure.
function Topbar.start(ui)
    local bar = ui.view and ui.view.view_modules[MODULE]
    if not bar or bar.tick then return end
    local ok, err = pcall(bar.build, bar)
    if not ok then
        logger.warn("elzevir-topbar: construction impossible, barre désactivée", err)
        Topbar.detach(ui)
        return
    end
    bar.paintTo = nil -- celui de la classe
    bar.tick = function()
        local now = os.date("%H:%M")
        -- Ne repeindre que si la minute a changé : évite un rafraîchissement e-ink inutile
        if now ~= bar.clock.text then
            bar.clock:setText(now)
            UIManager:setDirty(ui, "ui")
        end
        UIManager:scheduleIn(CLOCK_REFRESH_S, bar.tick)
    end
    UIManager:scheduleIn(CLOCK_REFRESH_S, bar.tick)
end

function Topbar.detach(ui)
    local bar = ui.view and ui.view.view_modules[MODULE]
    if not bar then return end
    if bar.tick then UIManager:unschedule(bar.tick) end
    ui.view.view_modules[MODULE] = nil
    if ui.document then ui.document.setPageMargins = bar.setPageMargins end
end

--- Ajoute ou retire la barre dans le livre ouvert, sans le fermer.
function Topbar.toggle(ui, enabled)
    if enabled then
        Topbar.attach(ui)
        Topbar.start(ui)
    else
        Topbar.detach(ui)
    end
    if ui.document and ui.document.getPageMargins then
        ui:handleEvent(Event:new("SetPageMargins", ui.typeset.unscaled_margins))
        UIManager:setDirty(ui, "ui")
    end
end

return Topbar
