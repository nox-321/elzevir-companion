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

package.loaded["device"] = { screen = { scaleBySize = function(_, size) return size end } }
package.loaded["logger"] = { info = function() end, warn = function() warnings = warnings + 1 end }
package.loaded["elzevirlang"] = { t = function(key) return key end }
local icon = "elzevir"
package.loaded["elzevirnotice"] = { icon = function() return icon end }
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
    -- Un module par ligne, sauf « duo_… » : deux côte à côte.
    pageRows = function(page)
        local rows = {}
        for _, entry in ipairs(page.modules) do
            local id, last = type(entry) == "table" and entry.id or entry, rows[#rows]
            if id:find("^duo") and last and last.ids[1]:find("^duo") then
                table.insert(last.ids, id)
                table.insert(last.cols, { span = 3, ids = { id } })
            else
                table.insert(rows, { of = 6, ids = { id }, cols = { { span = id:find("^duo") and 3 or 6, ids = { id } } } })
            end
        end
        return rows
    end,
}
-- Hauteurs : 100 pour un module, 10 d'écart ; 528 disponibles, dont 28 pour les points.
local heights, landscape, broken = {}, false, false
package.loaded["infra/sui_config"] = { getModuleGapPx = function(_, _, gap) return gap end }
package.loaded["infra/sui_core"] = { MOD_GAP = 10, getContentHeight = function() return 528 end, getInnerW = function() return 600 end,
    isLandscape = function() return landscape end }
package.loaded["features/sui_module_chrome"] = { resolve = function(_, id) return id end, boxInset = function(id) return id == "framed" and 40 or 0 end }
package.loaded["engines/sui_section_label"] = { describe = function(module) return module.label end, height = function() return 30 end }
local modules = {
    get = function(id)
        return { label = id == "labelled" and id or nil, getHeight = function(ctx)
            assert(not broken and ctx.pfx == "simpleui_hs_" and ctx.col_w == (id:find("^duo") and 300 or 600))
            return heights[id] or 100
        end }
    end,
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
    heights, landscape, broken = {}, false, false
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
check("sans nouvelle version : même icône", actions[ACTION].get_icon() == actions[ACTION].icon)
icon = "elzevir-maj"
check("nouvelle version : icône à pastille", actions[ACTION].get_icon():find("/icons/elzevir-maj.svg", 1, true) and io.open(actions[ACTION].get_icon()))

--- Ajout

setup({ { "clock", "recent" }, { "goals" } })
check("absent au départ, rien d'écrit", Home.state() == "absent" and saves == 0 and next(settings) == nil)
check("ajout", Home.add() and saves == 1)
check("nouvelle rangée au bas de la première page", table.concat(layout.pages[1].modules, " ") == "clock recent quick_actions_row_new1")
check("elle ne contient que cette action", list("quick_actions_row_new1") == ACTION)
local placed, placed_page = Home.state()
check("présent, page 1", placed == "present" and placed_page == 1)
check("refait : aucun doublon", Home.add() and created == 1 and saves == 1 and #layout.pages[1].modules == 3)

--- Accueil plein : rien ne doit finir hors de l'écran

local function pages()
    local list = {}
    for i, page in ipairs(layout.pages) do list[i] = table.concat(page.modules, " ") end
    return table.concat(list, " | ")
end
setup({ { "a", "b", "c", "d" }, { "e" } })
check("première page pleine : page suivante", Home.add() == 2 and pages() == "a b c d | e quick_actions_row_new1")
setup({ { "a", "b", "c" } })
check("quatre modules tiennent", Home.add() == 1 and pages() == "a b c quick_actions_row_new1")
setup({ { "a", "b", "labelled" } })
heights.a = 125
check("titre compté", Home.add() == 2)
setup({ { "a", "b", "framed" } })
heights.a = 125
check("cadre compté", Home.add() == 2)
setup({ { "a", "duo_1", "duo_2", "b" } })
check("côte à côte : une seule hauteur", Home.add() == 1)
setup({ { "a", "b", "c", "d" }, { "a", "b", "c", "d" } })
check("tout est plein : une page de plus", Home.add() == 3 and pages() == "a b c d | a b c d | quick_actions_row_new1" and saves == 1)
check("page retrouvée", select(2, Home.state()) == 3 and Home.add() == 3 and saves == 1)

setup({ { "a", "b", "c", "d", "quick_actions_row_a" } })
heights.a = 160
check("rangée hors écran jamais choisie", Home.add() == 2 and list("quick_actions_row_a") == "")
setup({ { "a", "b", "c", "quick_actions_row_a", "d" } })
check("rangée visible d'une page trop pleine", Home.add() == 1 and list("quick_actions_row_a") == ACTION and created == 0)

setup({ { "quick_actions_row_a" }, { "a" } }, { [ITEMS .. "quick_actions_row_a_items"] = { ACTION } })
layout.pages[1].hidden = true
check("page masquée : le bouton n'y compte pas", Home.state() == "absent")
check("ni ajout ni numéro pour une page masquée", Home.add() == 1 and pages() == "quick_actions_row_a | a quick_actions_row_new1")

for label, prepare in pairs{ ["écran en paysage"] = function() landscape = true end, ["hauteur illisible"] = function() broken = true end } do
    setup({ { "quick_actions_row_a" } })
    prepare()
    check(label .. " : page à part", Home.add() == 2 and pages() == "quick_actions_row_a | quick_actions_row_new1" and warnings == 0)
end

--- Rangées existantes

local original = { "home", "power" }
setup({ { "clock" }, { "quick_actions_row_a", { id = "quick_actions_row_b" } } }, {
    [ITEMS .. "quick_actions_row_a_items"] = { "home", "power", "wifi" }, [ITEMS .. "quick_actions_row_b_items"] = original })
check("rangée pleine ignorée, suivante complétée", Home.add() == 2 and list("quick_actions_row_b") == "home,power," .. ACTION)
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
