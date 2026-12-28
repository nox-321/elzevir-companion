-- Tests du geste qui masque les barres, et de la page « Éléments affichés ». Depuis koreader : luajit tests/gestures_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = copy(v) end
    return result
end
local function size(value)
    local count = 0
    for _ in pairs(value) do count = count + 1 end
    return count
end
local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

for _, name in ipairs{ "ffi/blitbuffer", "ui/event", "ui/font", "ui/geometry", "ui/widget/textwidget", "ui/uimanager", "logger", "datetime",
        "elzevirpreview" } do
    package.loaded[name] = {}
end
package.loaded["ui/size"] = { padding = { small = 5 }, line = { medium = 1 } }
local multitouch = true
package.loaded["device"] = { hasMultitouch = function() return multitouch end, hasBattery = function() return false end,
    screen = { getWidth = function() return 800 end, getHeight = function() return 1000 end, scaleBySize = function(_, value) return value end } }
package.loaded["util"] = { tableDeepCopy = copy, tableSize = size }
package.loaded["dispatcher"] = {
    menuTextFunc = function(_, actions)
        if actions.settings and size(actions) > 2 then return size(actions) - 1 .. " actions" end
        return (next(actions))
    end,
    -- Comme KOReader : l'ordre ne sert plus à une seule action.
    _removeFromOrder = function(location, name, item)
        local settings = location[name].settings
        if not settings or not settings.order then return end
        for i, other in ipairs(settings.order) do if other == item then table.remove(settings.order, i) end end
        if #settings.order < 2 then settings.order = nil end
    end,
}
package.loaded["elzevirpatches"] = { isRunning = function() return false end, list = function() return {} end }
package.loaded["elzevirlang"] = { t = function(key, params) return params and params.action and key .. ":" .. params.action or key end }
package.loaded["elzevirdraw"] = { px = function(value) return value end }
package.loaded["elzevirpreview"] = { side = function() return "aperçu" end, page = function() return {} end }
local asked
package.loaded["elzevirdialog"] = { confirm = function(options) asked = options end }
local settings = {}
_G.G_reader_settings = { isTrue = function(_, key) return settings[key] == true end }
_G.G_defaults = { readSetting = function(_, key)
    return { x = key:find("RIGHT") and 7 / 8 or 0, y = key:find("BOTTOM") and 7 / 8 or 0, w = 1 / 8, h = 1 / 8 }
end }

local Gestures = require("elzevirgestures")
local Bars = require("elzevirbars")
local Pages = require("elzevirreadingpages")

local ACTION = "elzevir_toggle_bars"
local DEFAULTS = {
    tap_top_left_corner = { toggle_page_flipping = true },
    tap_top_right_corner = { toggle_bookmark = true },
    hold_top_left_corner = {},
    two_finger_swipe_east = { toc = true },
    multiswipe_north_east = { toc = true },
    short_diagonal_swipe = { night_mode = true, full_refresh = true, settings = { order = { "night_mode", "full_refresh" } } },
}
local FM = { tap_top_left_corner = { [ACTION] = true }, tap_left_bottom_corner = { toggle_frontlight = true } }

local data, state, ui, flushed
local function start(gestures)
    data, flushed, asked = {}, 0, nil
    state = {
        readSetting = function(_, key) return data[key] end,
        saveSetting = function(_, key, value) data[key] = value end,
        delSetting = function(_, key) data[key] = nil end,
        isTrue = function(_, key) return data[key] == true end,
        flush = function() end,
    }
    ui = { gestures = { data = { gesture_reader = copy(gestures or DEFAULTS), gesture_fm = copy(FM), custom_multiswipes = {} },
        -- Table appelable, comme celles de KOReader (`pluginloader.lua`).
        onFlushSettings = setmetatable({}, { __call = function(_, self)
            assert(self.updated, "KOReader n'écrit que si `updated` est vrai")
            self.updated, flushed = false, flushed + 1
        end }) } }
end
local function reader() return ui.gestures.data.gesture_reader end
local function choose(name) Gestures.choose(ui, state, name) end

--- Choix

start()
assert(Gestures.isAvailable(ui) and #Gestures.current(ui) == 0)
assert(Gestures.usedFor(ui, "tap_top_left_corner") == "toggle_page_flipping" and not Gestures.usedFor(ui, "hold_top_left_corner")
    and not Gestures.usedFor(ui, "tap_left_bottom_corner"))
choose("tap_left_bottom_corner")
assert(same(reader().tap_left_bottom_corner, { [ACTION] = true }) and flushed == 1 and Gestures.current(ui)[1] == "tap_left_bottom_corner")
choose("tap_top_left_corner")
assert(reader().tap_left_bottom_corner == nil and same(reader().tap_top_left_corner, { [ACTION] = true }), "un seul geste à la fois")
choose("tap_top_right_corner")
assert(same(reader().tap_top_left_corner, DEFAULTS.tap_top_left_corner), "le geste quitté retrouve son action")
choose("hold_top_left_corner")
choose(nil)
assert(same(reader(), DEFAULTS), "« Aucun » : tout est comme avant")
assert(data.bars_gesture == nil and same(ui.gestures.data.gesture_fm, FM), "la bibliothèque n'est jamais touchée")
choose(nil)
assert(same(reader(), DEFAULTS))

-- Choisi deux fois : la mémoire de l'action remplacée n'est pas perdue.
choose("tap_top_left_corner")
choose("tap_top_left_corner")
choose(nil)
assert(same(reader(), DEFAULTS))

-- Modifié entre-temps dans KOReader : rien n'est remis de force.
choose("tap_top_left_corner")
reader().tap_top_left_corner = { night_mode = true }
choose("tap_top_right_corner")
assert(same(reader().tap_top_left_corner, { night_mode = true }))

-- Choisi dans KOReader, seul ou parmi d'autres actions.
start{ multiswipe_east_west = { [ACTION] = true },
    spread_gesture = { night_mode = true, toc = true, [ACTION] = true, settings = { order = { "night_mode", ACTION, "toc" } } } }
assert(#Gestures.current(ui) == 2)
choose("tap_top_left_corner")
assert(reader().multiswipe_east_west == nil and same(reader().spread_gesture, { night_mode = true, toc = true, settings = { order = { "night_mode", "toc" } } }))

-- Plusieurs actions remplacées, options comprises.
start()
choose("short_diagonal_swipe")
choose(nil)
assert(same(reader(), DEFAULTS))

-- Mémoire abîmée : ignorée.
for _, saved in ipairs{ "x", { name = 3 }, { name = "tap_top_left_corner", previous = "x" }, { name = "autre", previous = { toc = true } } } do
    start{ tap_top_left_corner = { [ACTION] = true } }
    data.bars_gesture = saved
    choose(nil)
    assert(next(reader()) == nil)
end

-- Module « Gestes » absent ou différent : rien ne change, rien n'échoue.
for _, plugin in ipairs{ false, {}, { data = {}, onFlushSettings = function() end } } do
    start()
    ui.gestures = plugin or nil
    choose("tap_top_left_corner")
    assert(not Gestures.isAvailable(ui) and #Gestures.current(ui) == 0 and data.bars_gesture == nil)
    assert(not Gestures.claims(ui, { ges = "tap", pos = { x = 1, y = 1 } }) and Pages.hidingGesture(ui) == "hide.unavailable")
end

--- Coins occupés aussi par une barre

start()
choose("tap_right_bottom_corner")
local function claims(kind, x, y) return Gestures.claims(ui, { ges = kind, pos = { x = x, y = y } }) end
assert(claims("tap", 790, 990) and not claims("tap", 10, 990) and not claims("tap", 400, 990) and not claims("hold", 790, 990))
choose("hold_bottom_left_corner")
assert(claims("hold", 10, 990) and not claims("tap", 790, 990))
settings.ignore_hold_corners = true
assert(not claims("hold", 10, 990), "KOReader ignore ces appuis")
settings.ignore_hold_corners = nil

--- Page du geste

local win = { path = {}, app = {}, blocks = {
    text = function(_, text) return { text = text } end,
    section = function(_, title) return { section = title } end,
    row = function(_, options) return options end,
    segments = function(_, options) return options end,
    buttons = function(_, buttons) return buttons end,
} }
local page, build, side
function win:update() page = build(self, side) end
function win:go(id, arg) table.insert(self.path, id) build, side = Pages[id], arg self:update() end
function win:back() table.remove(self.path) build = Pages[self.path[#self.path]] self:update() end
local function open(id, arg)
    win.app.ui, win.app.state, win.path = ui, state, {}
    win:go(id, arg)
end
-- Ligne `title`, après l'intertitre `section` s'il est donné.
local function row(title, section)
    local under
    for _, block in ipairs(page.blocks) do
        under = block.section or under
        if block.title == title and (not section or under == section) then return block end
    end
end

start()
open("hide_gesture")
assert(row("hide.none").radio and row("hide.topLeft", "hide.tap").sub == "hide.used:toggle_page_flipping" and not row("hide.bottomLeft", "hide.tap").sub)
row("hide.bottomLeft", "hide.tap").tap()
assert(not asked and row("hide.bottomLeft", "hide.tap").radio and not row("hide.none").radio, "geste libre : sans question")
row("hide.topLeft", "hide.tap").tap()
assert(asked and asked.text == "hide.replace:toggle_page_flipping" and row("hide.bottomLeft", "hide.tap").radio, "geste occupé : se confirme")
assert(same(reader().tap_top_left_corner, DEFAULTS.tap_top_left_corner), "rien avant la réponse")
asked.on_ok()
assert(row("hide.topLeft", "hide.tap").radio and Pages.hidingGesture(ui) == "hide.gesture")
local shown = 0
win.app.bars = { refresh = function() shown = shown + 1 end }
row("hide.none").tap()
assert(shown == 1, "les barres reviennent : plus aucun geste ne les réafficherait")
assert(row("hide.none").radio and same(reader(), DEFAULTS))
assert(row("hide.right", "hide.twoSwipe"))
multitouch = false
settings.ignore_hold_corners = true
win:update()
assert(not row("hide.right", "hide.twoSwipe") and not row("hide.topLeft", "hide.hold").tap and row("hide.topLeft", "hide.tap").tap)
settings.ignore_hold_corners = nil
reader().multiswipe_east_west = { [ACTION] = true }
win:update()
assert(row("hide.other").radio and Pages.hidingGesture(ui) == "hide.other")

-- Chaque geste proposé a un nom.
multitouch = true
win:update()
for _, block in ipairs(page.blocks) do assert(not block.radio or block.title) end
for _, list in ipairs(Gestures.lists()) do
    for _, name in ipairs(list) do
        start{ [name] = { [ACTION] = true } }
        assert(Pages.hidingGesture(ui) == "hide.gesture", name)
    end
end

--- Éléments affichés

local function titles()
    local names = {}
    for _, block in ipairs(page.blocks) do table.insert(names, block.title or block.text) end
    return table.concat(names, " ")
end
start()
open("items", "top")
assert(titles() == "bars.title bars.clock", titles())
page.blocks[1].set(false)
assert(titles() == "bars.clock" and Bars.options(state, "top").items.title == false)
page.blocks[1].set(false)
assert(titles() == "bars.noItemHelp")
page.footer[1].tap()
assert(win.path[2] == "add_item" and #page.blocks == 10)
row("bars.battery").tap()
assert(#win.path == 1 and titles() == "bars.battery" and page.blocks[1].value == "left")
for _, expected in ipairs{ "center", "right", "right" } do
    page.footer[1].tap()
    local id = page.blocks[1].title
    page.blocks[1].tap()
    assert(row(id).value == expected, "première place vide, sinon à droite")
end
page.blocks[1].set("center")
assert(page.blocks[1].value == "center")
for _ = 1, 6 do
    page.footer[1].tap()
    page.blocks[1].tap()
end
assert(#page.blocks == 10 and not page.footer[1].tap, "tout est affiché : rien à ajouter")

print("geste des barres et éléments affichés : OK")
