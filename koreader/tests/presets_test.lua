-- Tests des préréglages des barres et du découpage en pages. Depuis koreader : luajit tests/presets_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path
for _, name in ipairs{ "ffi/blitbuffer", "ui/event", "ui/font", "ui/geometry", "ui/gesturerange", "ui/widget/textwidget", "ui/uimanager", "logger", "datetime",
        "ui/widget/infomessage", "util", "elzevirdraw", "elzevirblocks", "dispatcher" } do
    package.loaded[name] = {}
end
package.loaded["ui/widget/container/inputcontainer"] = { extend = function(_, class) return class end }
package.loaded["ui/size"] = { padding = { small = 5 }, line = { medium = 1 } }
package.loaded["device"] = { screen = { scaleBySize = function(_, size) return size end, getSize = function() end }, input = { group = {} },
    hasBattery = function() return false end }
package.loaded["elzevirpatches"] = { isRunning = function() return false end }
package.loaded["elzevirlang"] = { t = function(key) return key end }
package.loaded["elzevirdraw"] = { px = function(size) return size end }

local data = {}
local state = {
    readSetting = function(_, key) return data[key] end,
    saveSetting = function(_, key, value) data[key] = value end,
    nilOrTrue = function(_, key) return data[key] ~= false end,
    isTrue = function(_, key) return data[key] == true end,
    flush = function() end,
}
local Bars = require("elzevirbars")
local Presets = require("elzevirpresets")

assert(not Bars.isEnabled(state, "top") and not Bars.isEnabled(state, "bottom") and Presets.current(state) == "mine",
    "barres désactivées : rien n'est choisi à la place de l'utilisateur")

Bars.set(state, nil, "bottom", "margin", 33)
Presets.apply(state, nil, "minimal")
assert(Presets.current(state) == "minimal" and Bars.isEnabled(state, "bottom") and not Bars.isEnabled(state, "top"))
assert(Bars.options(state, "bottom").margin == 33, "les marges ne changent pas")
Presets.apply(state, nil, "full")
assert(Presets.current(state) == "full" and Bars.options(state, "top").items.battery == "right")

-- Un élément déplacé : ce sont « Mes réglages », retrouvés après un préréglage.
local items = Bars.options(state, "top").items
items.author = "left"
Bars.set(state, nil, "top", "items", items)
assert(Presets.current(state) == "mine")
Presets.apply(state, nil, "minimal")
assert(Presets.current(state) == "minimal" and Presets.hasMine(state))
local look = Presets.look(state, "mine")
assert(look.top.enabled and look.top.items.author == "left" and look.bottom.progress and look.bottom.margin == 33, "aperçu sans rien appliquer")
assert(Presets.current(state) == "minimal")
Presets.apply(state, nil, "mine")
assert(Presets.current(state) == "mine" and Bars.options(state, "top").items.author == "left" and Bars.isEnabled(state, "top"))
Presets.apply(state, nil, "mine")
assert(Bars.options(state, "top").items.author == "left")

-- Réglages mis de côté abîmés (sauvegarde modifiée) : ignorés.
Presets.apply(state, nil, "full")
data.bars_mine = { top = "x" }
assert(not Presets.hasMine(state))
Presets.apply(state, nil, "mine")
assert(Bars.isEnabled(state, "top"))

--- Découpage en pages

local paginate = require("elzevirwindow").paginate
local function shape(blocks, room)
    local text = {}
    for _, page in ipairs(paginate(blocks, room)) do
        local names = {}
        for _, block in ipairs(page) do table.insert(names, block.name) end
        table.insert(text, table.concat(names))
    end
    return table.concat(text, "|")
end
local function block(name, height, options)
    options = options or {}
    options.name, options.height = name, height
    return options
end
assert(shape({}, 100) == "" and shape({ block("a", 50), block("b", 50) }, 100) == "ab")
assert(shape({ block("a", 50), block("b", 51) }, 100) == "a|b")
assert(shape({ block("a", 60), block("T", 20, { keep = true }), block("b", 40) }, 100) == "a|Tb", "un titre reste avec ce qui suit")
assert(shape({ block("a", 100), block(" ", 10, { space = true }), block("b", 100) }, 100) == "a|b", "pas d'espace en haut de page")
assert(shape({ block("a", 300), block("b", 50) }, 100) == "a|b", "bloc plus haut que l'écran : seul sur sa page")

print("préréglages et pages : OK")
