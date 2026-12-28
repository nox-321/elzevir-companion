-- Tests de « Ajouter à l'accueil » (SimpleUI). Depuis koreader : luajit tests/home_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

local ACTION, ITEMS = "elzevir_settings", "simpleui_hs_qa_"
local settings, layout, actions, gestures, saves, warnings, created
local plugins = {}

package.loaded["logger"] = { warn = function() warnings = warnings + 1 end }
package.loaded["elzevirlang"] = { t = function(key) return key end }
package.loaded["pluginloader"] = plugins
package.loaded["dispatcher"] = { registerAction = function(_self, id, action) gestures[id] = action end }
package.loaded["infra/sui_store"] = {
    readSetting = function(_self, key) return settings[key] end,
    saveSetting = function(_self, key, value) settings[key] = value end,
    nilOrTrue = function(_self, key) return settings[key] ~= false end,
}
package.loaded["infra/sui_layout"] = {
    load = function() return layout end,
    save = function() saves = saves + 1 end,
    entryId = function(entry) return type(entry) == "table" and entry.id or entry end,
}
local modules = {
    get = function() end,
    baseId = function(id) return id:match("^(quick_actions_row)_") end,
    createInstance = function(base)
        created = created + 1
        return base .. "_new" .. created
    end,
}
package.loaded["modules/sui_moduleregistry"] = modules
package.loaded["modules/sui_module_quick_actions"] = { maxItems = function() return 3 end }
package.loaded["features/sui_quickactions"] = {
    register = function(action) actions[action.id] = action end,
    isRegistered = function(id) return actions[id] ~= nil end,
}

local Home = require("elzevirhome")
local opened = 0

local function setup(pages, stored)
    settings, layout, actions, gestures, saves, warnings, created = stored or {}, { pages = {} }, {}, {}, 0, 0, 0
    for i, list in ipairs(pages) do layout.pages[i] = { modules = list } end
    plugins.enabled_plugins = { { name = "simpleui" } }
    Home.registerGesture()
    Home.register(package.loaded["features/sui_quickactions"], function() opened = opened + 1 end)
end

local function list(id) return table.concat(settings[ITEMS .. id .. "_items"] or {}, ",") end

--- Action

setup({ {} })
check("geste, avec ou sans SimpleUI", gestures[ACTION].event == "ElzevirShowSettings" and gestures[ACTION].general)
actions[ACTION].execute()
check("action : ouvre les réglages", opened == 1 and actions[ACTION].kind == "dialog")
check("icône du module", actions[ACTION].icon:find("elzevir.koplugin/icons/elzevir.svg", 1, true) and io.open(actions[ACTION].icon))

--- Ajout

setup({ { "clock", "recent" }, { "goals" } })
check("absent au départ, rien d'écrit", Home.state() == "absent" and saves == 0 and next(settings) == nil)
check("ajout", Home.add() and saves == 1)
check("nouvelle rangée au bas de la première page", table.concat(layout.pages[1].modules, " ") == "clock recent quick_actions_row_new1")
check("elle ne contient que cette action", list("quick_actions_row_new1") == ACTION)
check("présent", Home.state() == "present")
check("refait : aucun doublon", Home.add() and created == 1 and saves == 1 and #layout.pages[1].modules == 3)

local original = { "home", "power" }
setup({ { "clock" }, { "quick_actions_row_a", { id = "quick_actions_row_b" } } }, {
    [ITEMS .. "quick_actions_row_a_items"] = { "home", "power", "wifi" }, [ITEMS .. "quick_actions_row_b_items"] = original })
check("rangée pleine ignorée, suivante complétée", Home.add() and list("quick_actions_row_b") == "home,power," .. ACTION)
check("sans nouvelle rangée ni toucher à la liste d'origine", created == 0 and #original == 2 and list("quick_actions_row_a") == "home,power,wifi")
check("accueil redessiné", saves == 1)

setup({ { "quick_actions_row_a" } })
check("rangée vide utilisée", Home.add() and list("quick_actions_row_a") == ACTION and created == 0)

setup({ { "clock" } }, { [ITEMS .. "quick_actions_row_a_items"] = { ACTION } })
check("rangée retirée de l'accueil : absent", Home.state() == "absent")

setup({ { "action_list" } }, { simpleui_hs_action_list_items = { "home", ACTION } })
check("ajouté à la main dans une liste d'actions", Home.state() == "present" and Home.add() and saves == 0)

--- SimpleUI absent, désactivé ou incompatible

setup({ {} })
plugins.enabled_plugins = { { name = "opds" } }
check("sans SimpleUI : rien", Home.state() == nil and not Home.add() and warnings == 0)

setup({ {} }, { simpleui_enabled = false })
check("SimpleUI désactivé : rien", Home.state() == nil and not Home.add())

setup({ {} })
local createInstance = modules.createInstance
modules.createInstance = nil
check("version incompatible : rien, et noté", Home.state() == nil and not Home.add() and warnings > 0 and saves == 0)
modules.createInstance = function() error("changé") end
check("échec : disposition inchangée", not Home.add() and saves == 0 and #layout.pages[1].modules == 0)
modules.createInstance = createInstance

print(failures == 0 and "accueil de SimpleUI : OK" or failures .. " échec(s)")
os.exit(failures == 0 and 0 or 1)
