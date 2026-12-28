-- Tests de la nouvelle version signalée dans les menus et dans SimpleUI. Depuis koreader : luajit tests/notice_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local redrawn, pending, warnings = 0, {}, 0
package.loaded["ui/font"] = { getFace = function(_, name, size) return name .. size end }
package.loaded["ui/uimanager"] = { nextTick = function(_, func) table.insert(pending, func) end }
package.loaded["logger"] = { warn = function() warnings = warnings + 1 end }
package.loaded["elzevirlang"] = { t = function(key, values) return key .. " " .. tostring(values.version) end }

local Notice = require("elzevirnotice")
local version, opened
local function set(value)
    version = value
    Notice.refresh()
    for _, func in ipairs(pending) do func() end
    pending = {}
end
Notice.setSource(function() return version end)

--- Une liste du menu complet, un onglet du mode simple

local full = Notice.menu(function() opened = true end)
full.list = { "synchro", "envoi" }
local simple = Notice.menu(function() end)
simple.list = { "synchro" }
simple.set_icon = function() simple.list.icon = Notice.icon() end
Notice.menu(function() end) -- menu pas encore construit

set(nil)
assert(#full.list == 2 and Notice.icon() == "elzevir")
set("1.6.0")
assert(#full.list == 3 and full.list[1] == full.entry and full.list[2] == "synchro")
assert(simple.list[1] == simple.entry and simple.list.icon == "elzevir-maj")
local text = full.entry.text_func()
assert(text:find("update.to 1.6.0", 1, true) == 1 and text:find("\u{F06A}", 1, true), text)
assert(full.entry.font_func(20) == "tfont20")
full.entry.callback()
assert(opened)
set("1.6.1")
assert(#full.list == 3 and full.entry.text_func():find("1.6.1", 1, true), "une version encore plus récente remplace la première")
set(nil)
assert(#full.list == 2 and full.list[1] == "synchro" and #simple.list == 1 and simple.list.icon == "elzevir")
assert(full.entry.text_func():find("1.6.1", 1, true), "ligne encore à l'écran")

--- SimpleUI

set("1.6.0")
package.loaded["screens/sui_bottombar"] = { refreshActionStates = function() redrawn = redrawn + 1 end }
package.loaded["engines/sui_screen_engine"] = { syncActionStates = function() redrawn = redrawn + 1 end }
set("1.6.0")
assert(redrawn == 0, "rien n'a changé")
set(nil)
assert(redrawn == 2)
package.loaded["engines/sui_screen_engine"].syncActionStates = function() error("changé") end
set("1.6.0")
assert(warnings == 1 and full.list[1] == full.entry, "échec de SimpleUI : noté, menus justes")

--- Un écran fermé n'est pas retenu en mémoire

local kept = setmetatable({ Notice.menu(function() end) }, { __mode = "v" })
kept[1].list = {}
kept[1].set_icon = (function(menu) return function() menu.list.icon = "x" end end)(kept[1])
collectgarbage()
collectgarbage()
assert(kept[1] == nil)

print("nouvelle version signalée : OK")
