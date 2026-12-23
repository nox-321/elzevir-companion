--[[
Elzevir — barre haute « titre centré + heure à droite », sans trait de séparation.

Testée sur KOReader v2026.07.1 (émulateur Linux x86_64, 600x800) : rendu ET entrées vérifiés.

INSTALLATION
  Copier ce fichier dans le dossier « patches » de KOReader :
    · Vivlio / PocketBook : applications/koreader/patches/
    · Kobo                : .adds/koreader/patches/
  Puis redémarrer KOReader.

DÉSINSTALLATION
  Supprimer le fichier et redémarrer. Aucun réglage n'est modifié en base.

PRÉREQUIS
  Laisser la « Barre d'état alternative » de KOReader DÉSACTIVÉE
  (menu supérieur > Paramètres > Barre d'état > Alt Status Bar = off),
  sinon deux barres se superposent en haut.
  Le bas de l'écran reste géré par la barre d'état normale.

COMMENT ÇA MARCHE (et le piège à ne pas reproduire)
  La barre est peinte par le lecteur lui-même : on accroche ReaderView:paintTo
  et on dessine après le contenu de la page. C'est exactement ce que fait
  ReaderFooter (ReaderView peint self[2] = footer).
  ⚠ NE PAS utiliser UIManager:show() : cela empile un widget plein écran qui
  capture TOUTES les entrées (taps, gestes, boutons) et rend KOReader inutilisable.

LIMITES CONNUES
  · Rotation / changement de taille d'écran non géré en cours de session.
  · Le titre est tronqué avec « … » s'il dépasse un tiers de la largeur.
  · Dépend d'API internes : une mise à jour majeure de KOReader peut le casser.
]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ReaderUI = require("apps/reader/readerui")
local ReaderView = require("apps/reader/modules/readerview")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local TopContainer = require("ui/widget/container/topcontainer")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Screen = Device.screen

local FONT_SIZE = 14
local CLOCK_REFRESH_S = 20
local CLOCK_RIGHT_MARGIN = 5   -- px (mis à l'échelle de l'écran), en plus du padding du cadre

local state = { bar = nil, clock = nil, tick = nil, ui = nil }

local function bookTitle(ui)
    if ui.doc_props then
        return ui.doc_props.display_title or ui.doc_props.title or ""
    end
    return ""
end

local function buildBar(ui)
    local screen = Screen:getSize()
    local face = Font:getFace("cfont", FONT_SIZE)
    local pad = Size.padding.small
    local cell_w = math.floor((screen.w - 2 * pad) / 3)

    local title_w = TextWidget:new{
        text = bookTitle(ui),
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

    return TopContainer:new{ dimen = screen, frame }, clock_w
end

local function stopClock()
    if state.tick then
        UIManager:unschedule(state.tick)
        state.tick = nil
    end
end

local function removeBar()
    stopClock()
    state.bar = nil
    state.clock = nil
    state.ui = nil
end

local function repaint()
    if state.ui then
        UIManager:setDirty(state.ui, "ui")
    end
end

local function install(ui)
    removeBar()

    local ok, bar, clock_w = pcall(buildBar, ui)
    if not ok or not bar then
        logger.warn("elzevir-topbar: construction impossible, barre désactivée")
        return
    end

    -- Réserver la hauteur de la barre pour que le texte ne passe pas dessous
    local margins = ui.document:getPageMargins()
    if margins then
        ui.document:setPageMargins(
            margins["left"] or 0,
            (margins["top"] or 0) + bar:getSize().h,
            margins["right"] or 0,
            margins["bottom"] or 0
        )
    end

    state.bar = bar
    state.clock = clock_w
    state.ui = ui

    local function tick()
        if not state.clock then return end
        local now = os.date("%H:%M")
        -- Ne repeindre que si la minute a changé : évite un rafraîchissement e-ink inutile
        if now ~= state.clock.text then
            state.clock:setText(now)
            repaint()
        end
        state.tick = UIManager:scheduleIn(CLOCK_REFRESH_S, tick)
    end
    state.tick = UIManager:scheduleIn(CLOCK_REFRESH_S, tick)
end

-- Peinture : on dessine la barre par-dessus la page, dans le même blitbuffer.
-- C'est le mécanisme utilisé par ReaderFooter, et il ne touche pas aux entrées.
local orig_paint = ReaderView.paintTo
ReaderView.paintTo = function(self, bb, x, y)
    orig_paint(self, bb, x, y)
    if state.bar then
        state.bar:paintTo(bb, x, y)
    end
end

local orig_init = ReaderUI.init
ReaderUI.init = function(self, ...)
    orig_init(self, ...)
    if self.document and self.document.getPageMargins then
        install(self)
    end
end

local orig_close = ReaderUI.onClose
ReaderUI.onClose = function(self, ...)
    removeBar()
    return orig_close(self, ...)
end
