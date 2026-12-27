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
    tactiles. Un geste dont la barre ne veut pas suit donc son chemin habituel.
  · Rien n'est posé sur les classes de KOReader, seulement sur les objets du livre ouvert (`override`).

LIMITES
  · Défilement continu : KOReader n'y réserve pas de marge. Les barres s'effacent, celles de KOReader reviennent.
  · PDF et bandes dessinées : sur demande seulement. En bas, la barre prend la place de celle de KOReader, qui réduit
    l'image d'autant ; en haut, rien n'est prévu, elle recouvre l'image.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Event = require("ui/event")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Items = require("elzevirbaritems")
local Patches = require("elzevirpatches")

local MODULE = "elzevir_bars"
local SIDES = { "top", "bottom" }
local POSITIONS = { "left", "center", "right" }
local ENABLED_KEY = { top = "topbar", bottom = "bottombar" }

-- Appui sur la barre du bas : réglages de lecture, page suivante, ou ce que KOReader prévoit à cet endroit.
local BOTTOM_TAPS = { "settings", "next", "none" }

local Bars = { MAX_MARGIN = 100, MIN_SIZE = 8, MAX_SIZE = 30, POSITIONS = POSITIONS, BOTTOM_TAPS = BOTTOM_TAPS }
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
        margin = number(saved.margin, Size.padding.small, 0, Bars.MAX_MARGIN),
        size = number(saved.size, 14, Bars.MIN_SIZE, Bars.MAX_SIZE),
        separator = boolean(saved.separator, false),
        progress = side == "bottom" and boolean(saved.progress, false),
        tap = side == "bottom" and bottomTap(saved.tap) or side == "top" and boolean(saved.tap, true),
        hold = side == "bottom" and boolean(saved.hold, true),
        images = boolean(saved.images, false),
        time_scope = saved.time_scope == "book" and "book" or "chapter",
    }
end

function Bars.isEnabled(state, side)
    return state:isTrue(ENABLED_KEY[side])
end

--- Pose et retrait

-- `barHeight` et la peinture partent des mêmes mesures.
local function measure(options)
    local gap = Size.padding.small
    local height, has_text = options.margin, false
    for _i, id in ipairs(Items.ORDER) do has_text = has_text or options.items[id] end
    local text = 0
    if has_text then
        local sample = TextWidget:new{ text = "0", face = Font:getFace("cfont", options.size), bold = true }
        text = sample:getSize().h
        sample:free()
    end
    local separator = options.separator and Size.line.medium + gap or 0
    local progress = options.progress and Screen:scaleBySize(5) + gap or 0
    return { height = height + text + separator + progress, text = text, progress = progress, gap = gap }
end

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
    bar.measures = bar.measures or measure(self:optionsOf(side))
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

--- Change un réglage : `name` vaut « enabled » ou un champ de `Bars.options`. `bars` : celles du livre ouvert.
function Bars.set(state, bars, side, name, value)
    if name == "enabled" then
        state:saveSetting(ENABLED_KEY[side], value)
    else
        local all = {}
        for _i, each in ipairs(SIDES) do all[each] = Bars.options(state, each) end
        all[side][name] = value
        state:saveSetting("bars", all)
    end
    state:flush()
    hidden = false
    if bars then
        bars.broken = {}
        bars:refresh()
    end
end

--- Désactive les deux barres d'un coup : un seul nouveau calcul de la page. Leurs réglages restent.
function Bars.useNative(state, bars)
    for _i, side in ipairs(SIDES) do state:saveSetting(ENABLED_KEY[side], false) end
    state:flush()
    if bars then bars:refresh() end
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

-- Coupe et place les textes : { widget, x }.
local function arrange(groups, options)
    local face = Font:getFace("cfont", options.size)
    local side_margin = Size.padding.small + Screen:scaleBySize(5)
    local spacing = Screen:scaleBySize(8)
    local total = Screen:getWidth() - 2 * side_margin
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
        if place == "center" then x = math.floor((Screen:getWidth() - width) / 2) end
        if place == "right" then x = Screen:getWidth() - side_margin - width end
        for _i, item in ipairs(group) do
            item.x = item.x + x
            table.insert(placed, item)
        end
    end
    return placed, side_margin
end

-- Icône d'état que KOReader dessine dans le coin, en haut à gauche.
local function hasCornerIcon(ui)
    return ui.highlight and (ui.highlight.select_mode or ui.highlight.long_hold_reached)
        or ui.rolling and ui.rolling.rendering_state or ui.paging and ui.view.flipping_visible
end

local function paintProgress(ui, bb, x, y, width)
    local height = Screen:scaleBySize(5)
    local middle = y + math.floor(height / 2)
    bb:paintRect(x, middle, width, Size.line.medium, Blitbuffer.COLOR_DARK_GRAY)
    local thick = Screen:scaleBySize(2)
    bb:paintRect(x, y + math.floor((height - thick) / 2), math.floor(width * Items.progress(ui)), thick, Blitbuffer.COLOR_BLACK)
    for _i, mark in ipairs(Items.chapterMarks(ui)) do
        bb:paintRect(x + math.floor((width - Size.line.medium) * mark), y, Size.line.medium, height, Blitbuffer.COLOR_BLACK)
    end
end

function Bars:paintBar(side, bb, x, y)
    local bar = self.bars[side]
    local options, measures = self:optionsOf(side), self:measuresOf(side)
    local groups, key = self:contents(side)
    if key ~= bar.key then
        for _i, item in ipairs(bar.placed or {}) do item.widget:free() end
        bar.placed, bar.side_margin = arrange(groups, options)
        bar.key = key
    end
    local width, height, gap = Screen:getWidth(), measures.height, measures.gap
    local top = side == "top" and y or y + Screen:getHeight() - height
    bar.dimen = Geom:new{ x = x, y = top, w = width, h = height }
    -- Sur un EPUB, la marge est déjà vide ; ailleurs, la barre recouvre l'image.
    if self.ui.paging then bb:paintRect(x, top, width, height, Blitbuffer.COLOR_WHITE) end

    local inner_x, inner_width = x + bar.side_margin, width - 2 * bar.side_margin
    local text_y = side == "top" and top + options.margin or top + height - options.margin - measures.text
    if options.separator then
        local line_y = side == "top" and top + height - Size.line.medium or top
        bb:paintRect(inner_x, line_y, inner_width, Size.line.medium, Blitbuffer.COLOR_DARK_GRAY)
    end
    if options.progress then paintProgress(self.ui, bb, inner_x, text_y - measures.progress, inner_width) end
    local corner = side == "top" and hasCornerIcon(self.ui)
    for _i, item in ipairs(bar.placed) do
        if not (corner and item.left) then item.widget:paintTo(bb, x + item.x, text_y) end
    end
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

return Bars
