--[[
Barres d'état en lecture, en haut et en bas : contenu, place réservée, gestes, et retrait des barres de KOReader.

COMMENT ÇA MARCHE
  · Les barres sont un « view module » de ReaderView, peint avec la page, comme ReaderFooter.
    ⚠ Ne pas utiliser UIManager:show() : un widget plein écran capterait toutes les entrées.
  · Leur contenu est relu à chaque affichage de la page. Entre deux pages, une vérification par minute ne
    rafraîchit que la barre, et seulement si son contenu a changé.
  · Leur hauteur s'ajoute aux marges au moment où KOReader les applique (`setPageMargins`, appelé seulement par
    ReaderTypeset avec des valeurs absolues) : ni cumul, ni second rendu à l'ouverture, et les réglages du livre
    gardent les marges choisies.
  · Les barres de KOReader sont masquées en mémoire, sur le livre ouvert : aucun de ses réglages n'est écrit. Barres
    désactivées, module retiré ou KOReader arrêté brutalement, il les retrouve telles quelles.
  · Les gestes arrivent par `Elzevir:onGesture` : KOReader les propose à ses modules avant ses propres zones
    tactiles. Un geste dont la barre ne veut pas suit donc son chemin habituel ; c'est aussi le cas de celui choisi pour
    masquer les barres (`elzevirgestures.lua`).
  · Rien n'est posé sur les classes de KOReader, seulement sur les objets du livre ouvert (`override`).

LIMITES
  · Défilement continu : KOReader n'y réserve pas de marge. Les barres s'effacent, celles de KOReader reviennent.
  · PDF et bandes dessinées : sur demande seulement. En bas, la barre prend la place de celle de KOReader, qui réduit
    l'image d'autant ; en haut, rien n'est prévu, elle recouvre l'image.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Size = require("ui/size")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Gestures = require("elzevirgestures")
local Items = require("elzevirbaritems")
local t = require("elzevirlang").t
local Layout = require("elzevirbarlayout")
local Patches = require("elzevirpatches")

local MODULE = "elzevir_bars"
local SIDES = { "top", "bottom" }
local POSITIONS = { "left", "center", "right" }
local ENABLED_KEY = { top = "topbar", bottom = "bottombar" }

-- Appui sur la barre du bas : réglages de lecture, page suivante, ou ce que KOReader prévoit à cet endroit.
local BOTTOM_TAPS = { "settings", "next", "none" }

local DEFAULT_SIZE = 14

local Bars = { MAX_MARGIN = 100, MIN_SIZE = 8, MAX_SIZE = 30, DEFAULT_SIZE = DEFAULT_SIZE, SIDES = SIDES, POSITIONS = POSITIONS, BOTTOM_TAPS = BOTTOM_TAPS }
Bars.__index = Bars

local hidden = false -- masquées par le geste, jusqu'au prochain démarrage ou réglage

--- Réglages

local DEFAULT_ITEMS = {
    top = { title = "center", clock = "right" },
    bottom = { page = "left", percent = "right" },
}

-- D'abord un simple oui ou non : « non » laissait faire KOReader.
local function bottomTap(value)
    if value == false then return "none" end
    for _i, tap in ipairs(BOTTOM_TAPS) do
        if value == tap then return tap end
    end
    return "settings"
end

--- Réglages d'une barre, complets et valides : ils peuvent venir d'une sauvegarde.
function Bars.options(state, side)
    local all = state:readSetting("bars")
    local saved = type(all) == "table" and type(all[side]) == "table" and all[side] or {}
    local function number(value, default, min, max)
        if type(value) ~= "number" or value ~= value then return default end
        return math.floor(math.max(min, math.min(max, value)))
    end
    local function boolean(value, default)
        if type(value) == "boolean" then return value end
        return default
    end
    local items = {}
    for _i, id in ipairs(Items.ORDER) do
        local place
        if type(saved.items) == "table" then place = saved.items[id] else place = DEFAULT_ITEMS[side][id] end
        items[id] = (place == "left" or place == "center" or place == "right") and place or false
    end
    return {
        items = items,
        margin = number(saved.margin, Bars.defaultMargin(), 0, Bars.MAX_MARGIN),
        size = number(saved.size, DEFAULT_SIZE, Bars.MIN_SIZE, Bars.MAX_SIZE),
        separator = boolean(saved.separator, false),
        progress = side == "bottom" and boolean(saved.progress, false),
        tap = side == "bottom" and bottomTap(saved.tap) or side == "top" and boolean(saved.tap, true),
        hold = side == "bottom" and boolean(saved.hold, true),
        images = boolean(saved.images, false),
        time_scope = saved.time_scope == "book" and "book" or "chapter",
    }
end

--- Marge d'une barre qui n'a pas été réglée.
function Bars.defaultMargin()
    return Size.padding.small
end

function Bars.isEnabled(state, side)
    return state:isTrue(ENABLED_KEY[side])
end

--- Pose et retrait

--- Barres du livre ouvert dans `ui`.
function Bars.new(ui, state)
    return setmetatable({ ui = ui, state = state, bars = { top = {}, bottom = {} }, undo = {}, broken = {} }, Bars)
end

function Bars:optionsOf(side)
    local bar = self.bars[side]
    bar.options = bar.options or Bars.options(self.state, side)
    return bar.options
end

function Bars:measuresOf(side)
    local bar = self.bars[side]
    bar.measures = bar.measures or Layout.measure(self:optionsOf(side))
    return bar.measures
end

function Bars:wants(side)
    return Bars.isEnabled(self.state, side) and not self.broken[side]
        -- Tant que l'ancien patch agit, il affiche déjà une barre en haut.
        and not (side == "top" and Patches.isRunning("topbar"))
end

-- La barre a-t-elle sa place dans ce livre, tel qu'il est affiché ?
function Bars:isShown(side)
    if not self:wants(side) then return false end
    if self.ui.rolling then return self.ui.view.view_mode == "page" end
    return self:optionsOf(side).images
end

-- Appelée depuis des méthodes de KOReader : une erreur y retire la barre, sans les interrompre.
function Bars:height(side)
    if not self:isShown(side) then return 0 end
    local ok, measures = pcall(self.measuresOf, self, side)
    if ok then return measures.height end
    self:fail(side, measures)
    return 0
end

-- KOReader réduit les pages des PDF de la hauteur de son pied de page s'il est visible ; pour les EPUB, il
-- l'ajoute toujours aux marges, et la nôtre y est déjà.
function Bars:hideFooter()
    self.ui.view.footer_visible = self.ui.rolling == nil
end

-- Remplace une méthode sur cet objet seulement ; `detach` rend l'ancienne, que KOReader avait pu poser lui-même
-- (cache des appels à crengine).
function Bars:override(object, name, make)
    local previous = rawget(object, name)
    local replacement = make(object[name])
    object[name] = replacement
    table.insert(self.undo, function()
        if rawget(object, name) == replacement then object[name] = previous end
    end)
end

--- Pose les barres sur le livre qui s'ouvre, avant que KOReader n'applique les marges.
function Bars:attach()
    local ui = self.ui
    if self.attached or not ui.document or not ui.view or not (self:wants("top") or self:wants("bottom")) then return end
    self.attached = true
    local footer = ui.view.footer
    local function unlessShown(side)
        return function(original)
            return function(...)
                if not self:isShown(side) then return original(...) end
            end
        end
    end
    self:override(footer, "getHeight", function(original)
        return function(...)
            if not self:isShown("bottom") then return original(...) end
            return ui.rolling and 0 or self:height("bottom")
        end
    end)
    -- KOReader continue de suivre le mode de sa barre, qui reste invisible.
    self:override(footer, "applyFooterMode", function(original)
        return function(...)
            original(...)
            if self:isShown("bottom") then self:hideFooter() end
        end
    end)
    self:override(footer, "paintTo", unlessShown("bottom"))
    self:override(footer, "_updateFooterText", unlessShown("bottom"))
    self:override(footer, "onHoldFooter", unlessShown("bottom"))
    -- Sinon un appui changerait, sans que rien ne se voie, le réglage enregistré.
    self:override(footer, "TapFooter", unlessShown("bottom"))
    self:override(footer, "onToggleFooterMode", unlessShown("bottom"))
    if ui.rolling then
        self:override(ui.document, "setPageMargins", function(original)
            return function(document, left, top, right, bottom)
                return original(document, left, top + self:height("top"), right, bottom + self:height("bottom"))
            end
        end)
        -- Barre d'état alternative (0 : affichée, 1 : masquée).
        self:override(ui.document, "setStatusLineProp", function(original)
            return function(document, value) return original(document, self:isShown("top") and 1 or value) end
        end)
        if ui.crelistener then self:override(ui.crelistener, "updateHeader", unlessShown("top")) end
    end
    -- Coin replié des signets : sous la barre.
    self:override(ui.view.dogear, "updateDogearOffset", function(original)
        return function(dogear)
            original(dogear)
            local height = self:height("top")
            if not ui.rolling then dogear.dogear_y_offset = 0 end
            dogear.dogear_y_offset = (dogear.dogear_y_offset or 0) + height
            if dogear[1] then
                dogear[1].dimen.h = dogear.dogear_y_offset + dogear.dogear_size
                dogear.top_pad.width = dogear.dogear_y_offset
                dogear.vgroup:resetLayout()
            end
        end
    end)
    -- Miniatures des pages, dessinées dans un sous-processus : sans les barres, comme celles de KOReader.
    if ui.thumbnail then
        self:override(ui.thumbnail, "_getPageImage", function(original)
            return function(...)
                self.ready = false
                return original(...)
            end
        end)
    end
    ui.view:registerViewModule(MODULE, self)
end

function Bars:detach()
    if self.tick then UIManager:unschedule(self.tick) end
    self.tick = nil
    if not self.attached then return end
    self.attached = false
    self.ui.view.view_modules[MODULE] = nil
    for i = #self.undo, 1, -1 do self.undo[i]() end
    self.undo = {}
end

-- Ce que les barres changent en ce moment dans le livre.
function Bars:footprint()
    return {
        header = self.ui.rolling ~= nil and self:isShown("top"),
        footer = self:isShown("bottom") and self.ui.view.footer.footer_content ~= nil,
        top = self:height("top"),
        bottom = self:height("bottom"),
    }
end

--- Réglages du livre lus, page pas encore calculée : KOReader ne doit pas compter avec sa barre.
function Bars:prepare()
    if not self.attached then return end
    self.applied = self:footprint()
    if self.applied.footer then self:hideFooter() end
end

--- Livre prêt.
function Bars:start()
    self.applied = self.applied or self:footprint()
    self.ready = true
    if self.attached then self.ui.view.dogear:updateDogearOffset() end
    self:schedule()
end

--- Applique au livre ouvert un changement de réglage ou de mode d'affichage.
function Bars:refresh()
    local ui = self.ui
    if not ui.document or not self.ready then return end
    self:attach()
    if not self.attached then return end
    self.bars = { top = {}, bottom = {} }
    local old, new = self.applied, self:footprint()
    self.applied = new

    if new.footer then
        self:hideFooter()
    elseif old.footer then
        local footer = ui.view.footer
        footer:applyFooterMode()
        footer.visibility_change = nil -- la mise en page est refaite ci-dessous
        footer:onUpdateFooter()
    end
    if ui.rolling then
        if new.header ~= old.header then ui.document:setStatusLineProp(ui.document.configurable.status_line) end
        if new.header ~= old.header or new.footer ~= old.footer or new.top ~= old.top or new.bottom ~= old.bottom then
            ui:handleEvent(Event:new("SetPageMargins", ui.typeset.unscaled_margins))
        end
    elseif new.footer ~= old.footer or new.footer and new.bottom ~= old.bottom then
        -- Comme KOReader quand sa barre apparaît ou disparaît : même endroit de la page.
        local x, y = ui.view.visible_area.x, ui.view.visible_area.y
        ui:handleEvent(Event:new("SetDimensions", Screen:getSize()))
        ui.view.visible_area.x, ui.view.visible_area.y = x, y
        if ui.view.page_scroll then ui:handleEvent(Event:new("InitScrollPageStates")) end
    end
    ui.view.dogear:updateDogearOffset()
    UIManager:setDirty(ui, "ui")
    if not self:wants("top") and not self:wants("bottom") then self:detach() end
    self:schedule()
end

--- Applique `changes` ({ top = { nom = valeur }, bottom = … }) d'un coup : un seul nouveau calcul de la page. Un nom vaut
--- « enabled » ou un champ de `Bars.options`. `bars` : celles du livre ouvert, ou nil.
function Bars.apply(state, bars, changes)
    local all, detailed = {}, false
    for _i, side in ipairs(SIDES) do
        all[side] = Bars.options(state, side)
        for name, value in pairs(changes[side] or {}) do
            if name == "enabled" then
                state:saveSetting(ENABLED_KEY[side], value)
            else
                all[side][name] = value
                detailed = true
            end
        end
    end
    if detailed then state:saveSetting("bars", all) end
    state:flush()
    hidden = false
    if bars then
        bars.broken = {}
        bars:refresh()
    end
end

--- Change un réglage d'une barre.
function Bars.set(state, bars, side, name, value)
    Bars.apply(state, bars, { [side] = { [name] = value } })
end

--- Désactive les deux barres. Leurs réglages restent.
function Bars.useNative(state, bars)
    Bars.apply(state, bars, { top = { enabled = false }, bottom = { enabled = false } })
end

--- Geste « Afficher ou masquer les barres ». La place reste réservée : le texte ne bouge pas.
function Bars:toggleHidden()
    hidden = not hidden
    if self.attached then UIManager:setDirty(self.ui, "ui") end
end

--- Peinture

-- Une erreur retire la barre pour ce livre ; celle de KOReader revient.
function Bars:fail(side, problem)
    logger.warn("elzevir: barre de lecture retirée", side, problem)
    self.broken[side] = true
    self.bars[side].dimen = nil
    UIManager:nextTick(function()
        if self.attached then self:refresh() end
    end)
end

-- Textes à afficher, et la clé qui dit s'ils ont changé.
function Bars:contents(side)
    local options = self:optionsOf(side)
    local groups, key = { left = {}, center = {}, right = {} }, { Screen:getWidth() }
    for _i, id in ipairs(Items.ORDER) do
        local place = options.items[id]
        local text = place and Items.text(id, self.ui, options)
        if text then
            table.insert(groups[place], { id = id, text = text, shrinkable = Items.SHRINKABLE[id] })
            table.insert(key, id .. "=" .. text)
        end
    end
    return groups, table.concat(key, "\n")
end

-- Icône d'état que KOReader dessine dans le coin, en haut à gauche.
local function hasCornerIcon(ui)
    return ui.highlight and (ui.highlight.select_mode or ui.highlight.long_hold_reached)
        or ui.rolling and ui.rolling.rendering_state or ui.paging and ui.view.flipping_visible
end

function Bars:paintBar(side, bb, x, y)
    local bar = self.bars[side]
    local options, measures = self:optionsOf(side), self:measuresOf(side)
    local groups, key = self:contents(side)
    local width, height = Screen:getWidth(), measures.height
    if key ~= bar.key then
        for _i, item in ipairs(bar.placed or {}) do item.widget:free() end
        bar.placed, bar.side_margin = Layout.arrange(groups, options, width)
        bar.key = key
    end
    local top = side == "top" and y or y + Screen:getHeight() - height
    bar.dimen = Geom:new{ x = x, y = top, w = width, h = height }
    -- Sur un EPUB, la marge est déjà vide ; ailleurs, la barre recouvre l'image.
    if self.ui.paging then bb:paintRect(x, top, width, height, Blitbuffer.COLOR_WHITE) end
    Layout.paint(bb, x, top, width, {
        side = side,
        options = options,
        measures = measures,
        placed = bar.placed,
        side_margin = bar.side_margin,
        progress = function() return Items.progress(self.ui), Items.chapterMarks(self.ui) end,
        skip_left = side == "top" and hasCornerIcon(self.ui),
    })
end

--- Appelée par ReaderView, après la page.
function Bars:paintTo(bb, x, y)
    for _i, side in ipairs(SIDES) do
        self.bars[side].dimen = nil
        if self.ready and not hidden then
            local ok, problem = pcall(function()
                if self:isShown(side) then self:paintBar(side, bb, x, y) end
            end)
            if not ok then self:fail(side, problem) end
        end
    end
end

--- Heure, Wi-Fi, batterie

-- Rafraîchit une barre dont le contenu n'est plus celui affiché, et seulement elle.
function Bars:check()
    local top_widget = UIManager:getTopmostVisibleWidget() or {}
    if not self.ready or top_widget ~= self.ui and top_widget.covers_fullscreen then return end
    for _i, side in ipairs(SIDES) do
        local bar = self.bars[side]
        if bar.dimen and not top_widget[side == "top" and "covers_header" or "covers_footer"] then
            local ok, _groups, key = pcall(self.contents, self, side)
            if not ok then
                self:fail(side, _groups)
            elseif key ~= bar.key then
                UIManager:setDirty(self.ui, "ui", bar.dimen)
            end
        end
    end
end

--- Prochaine vérification au début de la minute suivante, si un élément affiché peut changer tout seul.
function Bars:schedule()
    self.tick = self.tick or function()
        self:check()
        self:schedule()
    end
    UIManager:unschedule(self.tick)
    if not self.attached then return end
    for _i, side in ipairs(SIDES) do
        if self:isShown(side) then
            local items = self:optionsOf(side).items
            for id in pairs(Items.TIMED) do
                if items[id] then
                    return UIManager:scheduleIn(61 - tonumber(os.date("%S")), self.tick)
                end
            end
        end
    end
end

function Bars:suspend()
    if self.tick then UIManager:unschedule(self.tick) end
end

function Bars:resume()
    if not self.attached then return end
    self:check()
    self:schedule()
end

--- Gestes

--- Un appui sur la surface d'une barre ; vrai si la barre s'en est chargée.
function Bars:onGesture(ges)
    if not self.attached or hidden or (ges.ges ~= "tap" and ges.ges ~= "hold") or not ges.pos then return end
    for _i, side in ipairs(SIDES) do
        local dimen = self.bars[side].dimen
        if dimen and dimen:contains(ges.pos) then
            if Gestures.claims(self.ui, ges) then return end
            local options = self:optionsOf(side)
            if ges.ges == "hold" then
                if side ~= "bottom" or not options.hold then return end
                self.ui:handleEvent(Event:new("ShowSkimtoDialog"))
            elseif side == "top" and options.tap then
                self.ui:handleEvent(Event:new("ShowMenu"))
            elseif options.tap == "settings" then
                self.ui:handleEvent(Event:new("ShowConfigMenu"))
            elseif options.tap == "next" then
                -- Comme un appui de page suivante : dans l'ordre du livre, quel que soit le sens de lecture.
                self.ui:handleEvent(Event:new("GotoViewRel", 1))
            else
                return
            end
            return true
        end
    end
end

-- Dernier recours : une erreur imprévue retire les deux barres de ce livre plutôt que d'interrompre la lecture.
for _i, name in ipairs{ "attach", "prepare", "start", "refresh", "check", "resume", "onGesture" } do
    local method = Bars[name]
    Bars[name] = function(self, ...)
        local ok, result = pcall(method, self, ...)
        if ok then return result end
        logger.warn("elzevir: barres de lecture retirées", name, result)
        self.broken = { top = true, bottom = true }
        pcall(self.detach, self)
        if self.ui.view then pcall(self.ui.view.footer.applyFooterMode, self.ui.view.footer) end
    end
end

--- Geste ou touche « Afficher ou masquer les barres de lecture ». L'identifiant et l'événement sont enregistrés dans les
--- gestes des utilisateurs : ne pas les changer.
function Bars.registerAction()
    require("dispatcher"):registerAction("elzevir_toggle_bars", {
        category = "none",
        event = "ElzevirToggleBars",
        title = t("bars.toggle"),
        reader = true,
    })
end

return Bars
