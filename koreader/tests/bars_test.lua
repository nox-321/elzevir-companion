-- Tests des barres de lecture. Depuis koreader : luajit tests/bars_test.lua
-- La peinture et la mise en page ne sont vérifiables que dans KOReader : ses modules sont simulés ici.
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local function stub(name, value) package.loaded[name] = value end
local dirty, scheduled, ticks = {}, 0, {}
local top_widget
local WIDTH, HEIGHT = 1000, 1400
local TextWidget = {}
function TextWidget:new(o) return setmetatable(o, { __index = TextWidget }) end
function TextWidget:getSize() return { w = math.min(#self.text * 10, self.max_width or math.huge), h = 30 } end
function TextWidget:setMaxWidth(width) self.max_width = width end
function TextWidget:free() end
function TextWidget:paintTo() self.painted = true end
stub("ffi/blitbuffer", {})
stub("ui/event", { new = function(_, name, ...) return { name = name, args = { ... } } end })
stub("ui/font", { getFace = function() return {} end })
stub("ui/geometry", { new = function(_, o)
    o.contains = function(self, pos)
        return pos.x >= self.x and pos.x <= self.x + self.w and pos.y >= self.y and pos.y <= self.y + self.h
    end
    return o
end })
stub("device", { screen = { getWidth = function() return WIDTH end, getHeight = function() return HEIGHT end, getSize = function() end,
    scaleBySize = function(_, size) return size end }, hasBattery = function() return false end })
stub("ui/size", { padding = { small = 5 }, line = { medium = 1 } })
stub("ui/widget/textwidget", TextWidget)
stub("ui/uimanager", {
    getTopmostVisibleWidget = function() return top_widget end,
    setDirty = function(_, _, mode, region) table.insert(dirty, region or mode) end,
    nextTick = function(_, action) table.insert(ticks, action) end,
    scheduleIn = function() scheduled = scheduled + 1 end,
    unschedule = function() scheduled = 0 end,
})
stub("logger", { warn = function() end })
local clock = "10:00"
stub("datetime", { secondsToHour = function() return clock end })
local patch_running = false
stub("elzevirpatches", { isRunning = function() return patch_running end })
local claimed = false
stub("elzevirgestures", { claims = function() return claimed end })
stub("elzevirlang", { t = function(key, params) return key .. ":" .. tostring((params or {}).percent) end })
G_reader_settings = { isTrue = function() return false end }

local Items = require("elzevirbaritems")
local Bars = require("elzevirbars")

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

local function runTicks()
    while #ticks > 0 do table.remove(ticks, 1)() end
end

--- Partage de la largeur

local function overlaps(left, center, right, total, gap)
    local l, c, r = Items.share(left, center, right, total, gap)
    if c == 0 then return l + r > total or l > 0 and r > 0 and l + r + gap > total end
    local start = (total - c) / 2
    return l > 0 and l + gap > start + 1 or r > 0 and r + gap > start + 1 or c > total
end
local bad = 0
for left = 0, 1500, 125 do
    for center = 0, 1500, 125 do
        for right = 0, 1500, 125 do
            if overlaps(left, center, right, 1000, 16) then bad = bad + 1 end
        end
    end
end
check("les groupes ne se chevauchent jamais", bad == 0)
local l, c, r = Items.share(100, 200, 80, 1000, 16)
check("sans manque de place, rien n'est coupé", l == 100 and c == 200 and r == 80)
l, c, r = Items.share(900, 0, 100, 1000, 16)
check("sans centre, la place libre profite au plus long", l == 884 and r == 100)

local function widths(items, max)
    local out = Items.fit(items, max, 10)
    local total, count = 0, 0
    for _, width in ipairs(out) do
        if width > 0 then total, count = total + width, count + 1 end
    end
    return out, total + math.max(0, count - 1) * 10
end
local out, total = widths({ { width = 400, shrinkable = true }, { width = 50 } }, 200)
check("le titre est coupé, pas l'heure", out[1] == 140 and out[2] == 50 and total == 200)
out = widths({ { width = 400, shrinkable = true }, { width = 60, shrinkable = true } }, 310)
check("un titre court laisse sa place à l'autre", out[1] == 240 and out[2] == 60)
out = widths({ { width = 90 }, { width = 90 }, { width = 90 } }, 200)
check("les derniers éléments cèdent la place", out[1] == 90 and out[2] == 90 and out[3] == 0)
out = widths({ { width = 400, shrinkable = true }, { width = 195 } }, 200)
check("pas de titre réduit à presque rien", out[1] == 0 and out[2] == 195)

--- Réglages

local function newState(data)
    return {
        data = data,
        readSetting = function(self, key) return self.data[key] end,
        saveSetting = function(self, key, value) self.data[key] = value end,
        isTrue = function(self, key) return self.data[key] == true end,
        flush = function() end,
    }
end
local options = Bars.options(newState{ topbar = true }, "top")
check("ancienne barre du haut : titre au centre, heure à droite, rien d'autre",
    options.items.title == "center" and options.items.clock == "right" and not options.items.page and options.margin == 5
    and options.size == 14 and not options.separator)
options = Bars.options(newState{}, "bottom")
check("barre du bas : page à gauche, avancement à droite", options.items.page == "left" and options.items.percent == "right")
options = Bars.options(newState{ bars = { bottom = { margin = 1e9, size = "x", separator = 1, tap = false, time_scope = "?",
    items = { title = "haut", page = "center" } } } }, "bottom")
check("valeurs reçues corrigées", options.margin == 100 and options.size == 14 and options.separator == false
    and options.tap == "none" and options.time_scope == "chapter" and options.items.title == false)
check("choix gardé, défauts non remis", options.items.page == "center" and options.items.percent == false)
check("réglages illisibles", Bars.options(newState{ bars = "?" }, "top").items.title == "center")

--- Pose, barres de KOReader, retrait

local function newBook(state)
    local calls = {}
    local Footer = {
        getHeight = function() return 58 end,
        applyFooterMode = function(self) self.view.footer_visible = true end,
        _updateFooterText = function() end,
        TapFooter = function() return true end,
        onToggleFooterMode = function() return true end,
        onUpdateFooter = function() end,
        paintTo = function() end,
        onHoldFooter = function() return true end,
    }
    local Document = {
        setPageMargins = function(_, left, top, right, bottom) calls.margins = table.concat({ left, top, right, bottom }, ",") end,
        setStatusLineProp = function(_, value) calls.status_line = value end,
        hasHiddenFlows = function() return false end,
        getPageCount = function() return 200 end,
    }
    local view = { visible_area = { x = 0, y = 7 }, view_mode = "page", footer_visible = true, view_modules = {} }
    view.footer = setmetatable({ view = view, footer_content = {} }, { __index = Footer })
    view.dogear = { updateDogearOffset = function() end }
    view.registerViewModule = function(self, name, widget) self.view_modules[name] = widget end
    local ui = {
        view = view, rolling = {}, calls = calls, page = 20,
        document = setmetatable({ configurable = { status_line = 0 } }, { __index = Document }),
        doc_props = { display_title = "Le Phare" },
        typeset = { unscaled_margins = { 1, 2, 3, 4 } },
        events = {},
    }
    ui.getCurrentPage = function(self) return self.page end
    ui.handleEvent = function(self, event)
        table.insert(self.events, event.name)
        self.last_args = event.args
        if event.name == "SetPageMargins" then
            self.document:setPageMargins(10, 20, 10, 20 + self.view.footer:getHeight())
        end
    end
    return ui, Bars.new(ui, state)
end
local function open(state)
    local ui, bars = newBook(state)
    bars:attach()
    ui.document:setStatusLineProp(0)
    ui:handleEvent({ name = "SetPageMargins" })
    bars:prepare()
    bars:start()
    top_widget = ui
    ui.events = {}
    return ui, bars
end

local ui, bars = open(newState{})
check("barres désactivées : aucune trace", next(ui.view.view_modules) == nil and rawget(ui.view.footer, "getHeight") == nil
    and rawget(ui.document, "setPageMargins") == nil and ui.calls.margins == "10,20,10,78" and ui.calls.status_line == 0)

ui, bars = open(newState{ topbar = true })
check("barre du haut : place réservée, barre alternative masquée", ui.calls.margins == "10,55,10,78" and ui.calls.status_line == 1)
check("barre du bas de KOReader laissée", ui.view.footer_visible == true)

local state = newState{ topbar = true, bottombar = true }
ui, bars = open(state)
check("deux barres : la hauteur du pied de KOReader ne compte plus", ui.calls.margins == "10,55,10,55" and ui.view.footer_visible == false)
ui.view.footer:applyFooterMode()
check("le pied de KOReader ne revient pas tout seul", ui.view.footer_visible == false)
check("un appui ne change pas son réglage", ui.view.footer:TapFooter() == nil and ui.view.footer:onToggleFooterMode() == nil)
check("réglage du livre inchangé", ui.document.configurable.status_line == 0)

Bars.set(state, bars, "bottom", "margin", 25)
check("marge appliquée au livre ouvert, une seule fois", ui.calls.margins == "10,55,10,75" and #ui.events == 1)
ui.events = {}
Bars.set(state, bars, "bottom", "tap", "next")
check("sans effet sur la mise en page, pas de nouveau calcul", #ui.events == 0)

ui.view.view_mode = "scroll"
bars:refresh()
check("défilement continu : barres de KOReader", ui.calls.margins == "10,20,10,78" and ui.view.footer_visible and ui.calls.status_line == 0)
ui.view.view_mode = "page"
bars:refresh()
check("retour aux pages", ui.calls.margins == "10,55,10,75" and not ui.view.footer_visible and ui.calls.status_line == 1)

Bars.useNative(state, bars)
check("barres de KOReader rendues", ui.calls.margins == "10,20,10,78" and ui.view.footer_visible and ui.calls.status_line == 0)
check("plus aucune trace", next(ui.view.view_modules) == nil and rawget(ui.view.footer, "getHeight") == nil
    and rawget(ui.view.footer, "TapFooter") == nil and rawget(ui.document, "setPageMargins") == nil and scheduled == 0)
check("réglages d'Elzevir gardés", Bars.options(state, "bottom").margin == 25)

patch_running = true
ui, bars = open(newState{ topbar = true, bottombar = true })
check("ancien patch actif : pas de seconde barre en haut", ui.calls.margins == "10,20,10,55")
patch_running = false

-- PDF et bandes dessinées
state = newState{ topbar = true, bottombar = true }
ui, bars = newBook(state)
ui.rolling, ui.paging = nil, {}
bars:attach()
bars:prepare()
bars:start()
check("PDF : rien par défaut", ui.view.footer_visible == true and not bars:isShown("top") and not bars:isShown("bottom"))
Bars.set(state, bars, "bottom", "images", true)
check("PDF : sur demande, à la place du pied de KOReader", ui.view.footer_visible and ui.view.footer:getHeight() == 35
    and ui.events[1] == "SetDimensions" and ui.view.visible_area.y == 7 and not bars:isShown("top"))
Bars.useNative(state, bars)
check("PDF : pied de KOReader rendu", ui.view.footer_visible and ui.view.footer:getHeight() == 58)

--- Peinture, minute, gestes

state = newState{ topbar = true, bottombar = true }
ui, bars = open(state)
bars:paintTo({}, 0, 0)
check("titre et heure affichés", bars.bars.top.key:find("Le Phare", 1, true) and bars.bars.top.key:find("10:00", 1, true))
check("page et avancement affichés", bars.bars.bottom.key:find("20 / 200", 1, true) and bars.bars.bottom.key:find(":10", 1, true))
dirty = {}
bars:check()
check("même minute : aucun rafraîchissement", #dirty == 0)
clock = "10:01"
bars:check()
check("minute suivante : la barre du haut seule", #dirty == 1 and dirty[1].y == 0 and dirty[1].h == 35)
dirty, top_widget = {}, { covers_fullscreen = true }
bars:check()
check("écran recouvert : aucun rafraîchissement", #dirty == 0)
top_widget = ui

local function press(kind, y)
    ui.events = {}
    return bars:onGesture({ ges = kind, pos = { x = 500, y = y } }), ui.events[1], ui.last_args
end
local taken, event = press("tap", 10)
check("appui en haut : menu", taken and event == "ShowMenu")
taken, event = press("tap", 1395)
check("appui en bas : réglages de lecture", taken and event == "ShowConfigMenu")
taken, event = press("hold", 1395)
check("appui long en bas : survol", taken and event == "ShowSkimtoDialog")
check("appui long en haut : laissé à KOReader", not press("hold", 10))
check("hors des barres : laissé à KOReader", not press("tap", 700) and not press("tap", 40))
check("autre geste : laissé à KOReader", not press("swipe", 10))
claimed = true
check("geste choisi pour masquer les barres : laissé à KOReader", not press("tap", 10) and not press("tap", 1395) and not press("hold", 1395))
claimed = false
bars:toggleHidden()
bars:paintTo({}, 0, 0)
check("barres masquées par le geste : plus de zone, place gardée", not press("tap", 10) and ui.calls.margins == "10,55,10,55")
bars:toggleHidden()
Bars.set(state, bars, "bottom", "hold", false)
bars:paintTo({}, 0, 0)
check("option désactivée : laissé à KOReader", not press("hold", 1395) and press("tap", 1395))
Bars.set(state, bars, "bottom", "tap", "next")
bars:paintTo({}, 0, 0)
local args
taken, event, args = press("tap", 1395)
check("appui en bas : page suivante", taken and event == "GotoViewRel" and args[1] == 1)
Bars.set(state, bars, "bottom", "tap", "none")
bars:paintTo({}, 0, 0)
taken, event = press("tap", 1395)
check("appui en bas : laissé à KOReader", not taken and event == nil and press("tap", 10))
for saved, expected in pairs{ [true] = "settings", [false] = "none", next = "next", autre = "settings" } do
    check("appui enregistré : " .. tostring(saved),
        Bars.options(newState{ bars = { bottom = { tap = saved } } }, "bottom").tap == expected)
end
check("appui par défaut", Bars.options(newState{}, "bottom").tap == "settings" and Bars.options(newState{}, "top").tap == true)

--- Erreurs

local text = Items.text
Items.text = function(id, ...)
    if id == "clock" then error("panne") end
    return text(id, ...)
end
bars:paintTo({}, 0, 0)
runTicks()
check("la barre en erreur se retire, l'autre reste", ui.calls.margins == "10,20,10,55" and ui.calls.status_line == 0)
Items.text = text
bars.measuresOf = function() error("panne") end
bars.bars = { top = {}, bottom = {} }
ui:handleEvent({ name = "SetPageMargins" })
runTicks()
check("erreur pendant la mise en page : KOReader continue avec ses barres",
    ui.calls.margins == "10,20,10,78" and ui.view.footer_visible)

print(failures == 0 and "barres de lecture : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
