--[[
Réglages Elzevir depuis l'accueil de SimpleUI : action « Elzevir », et sa place dans une rangée d'actions rapides.

  · L'action est enregistrée par `QA.register`, comme « Synchroniser » (`elzevirsync.lua`) : on peut aussi la choisir dans les
    réglages de SimpleUI. Ce n'est pas une action personnelle (`custom_qa_…`) : celle-ci garderait le chemin de l'icône, que
    la sauvegarde des réglages écarte.
  · `Home.add` ne fait que ce que fait l'éditeur de disposition de SimpleUI, avec ses fonctions. Le bouton rejoint la première
    rangée d'actions rapides visible qui a de la place ; sinon, une rangée est ajoutée au bas de la première page où elle
    tient, ou à défaut sur une page de plus.
  · SimpleUI ne fait pas défiler une page trop haute : le bas sort de l'écran. La hauteur est donc estimée avec les fonctions
    de ses modules, par excès. Sans estimation (écran en paysage, version différente), seule une page de plus est sûre.
  · Dépend d'API internes de SimpleUI ; s'il en manque une, rien n'est proposé.
]]

local Dispatcher = require("dispatcher")
local PluginLoader = require("pluginloader")
local Screen = require("device").screen
local logger = require("logger")

local FOLDER = debug.getinfo(1, "S").source:match("^@(.*)/") or "."
local ACTION_ID = "elzevir_settings" -- enregistré dans les réglages des utilisateurs : ne pas changer
local ROW = "quick_actions_row"
local PREFIX, ITEMS_PREFIX = "simpleui_hs_", "simpleui_hs_qa_" -- réglages de l'accueil, et contenu de ses rangées

local PAGE_DOTS = 28 -- hauteur des points de SimpleUI, avant mise à l'échelle

local Notice = require("elzevirnotice")
local t = require("elzevirlang").t

local Home = {}

--- Actions proposées dans les gestes de KOReader, avec ou sans SimpleUI.
function Home.registerGesture()
    Dispatcher:registerAction(ACTION_ID, { category = "none", event = "ElzevirShowSettings", title = t("home.action"), general = true })
    Dispatcher:registerAction("elzevir_catalog", { category = "none", event = "ElzevirShowCatalog", title = t("catalog.title"), general = true })
end

--- Action « Elzevir » proposée dans SimpleUI. `open` ouvre les réglages.
function Home.register(QA, open)
    QA.register{
        id = ACTION_ID,
        label = "Elzevir", -- les rangées de SimpleUI coupent un libellé plus long
        icon = FOLDER .. "/icons/elzevir.svg",
        get_icon = function() return FOLDER .. "/icons/" .. Notice.icon() .. ".svg" end, -- redemandée à chaque affichage
        kind = "dialog", -- ouvre une fenêtre par-dessus l'écran
        execute = open,
    }
end

-- Module de SimpleUI avec toutes ces fonctions ; une erreur sinon.
local function need(name, ...)
    local module = require(name)
    for _i, method in ipairs{ ... } do
        if type(module[method]) ~= "function" then error(name .. "." .. method, 0) end
    end
    return module
end

-- De quoi estimer la hauteur d'une page ; nil si ce n'est pas possible.
local function measuring()
    local ok, tools = pcall(function()
        return {
            layout = need("infra/sui_layout", "pageRows"),
            config = need("infra/sui_config", "getModuleGapPx"),
            core = need("infra/sui_core", "getContentHeight", "getInnerW", "isLandscape"),
            chrome = need("features/sui_module_chrome", "resolve", "boxInset"),
            label = need("engines/sui_section_label", "describe", "height"),
        }
    end)
    if not ok then logger.info("elzevir: hauteur de l'accueil de SimpleUI inconnue :", tools) end
    return ok and type(tools.core.MOD_GAP) == "number" and not tools.core.isLandscape() and tools or nil
end

-- Ce qu'il faut de SimpleUI ; nil s'il est absent, désactivé ou incompatible.
local function simpleUI()
    local present = false
    for _i, plugin in ipairs(PluginLoader.enabled_plugins or {}) do present = present or plugin.name == "simpleui" end
    if not present then return end
    local ok, api = pcall(function()
        return {
            actions = need("features/sui_quickactions", "isRegistered"),
            layout = need("infra/sui_layout", "load", "save", "entryId"),
            modules = need("modules/sui_moduleregistry", "get", "baseId", "createInstance"),
            rows = need("modules/sui_module_quick_actions", "maxItems"),
            settings = need("infra/sui_store", "readSetting", "saveSetting", "nilOrTrue"),
        }
    end)
    if not ok then
        logger.warn("elzevir: version de SimpleUI incompatible, accueil non modifiable :", api)
        return
    end
    return api.settings:nilOrTrue("simpleui_enabled") and api.actions.isRegistered(ACTION_ID) and api or nil
end

-- Appelle `callback(id, actions, clé, page, numéro)` pour chaque module de l'accueil qui a une liste d'actions ; s'arrête s'il
-- renvoie vrai. Une page masquée dans SimpleUI ne compte pas.
local function eachList(api, layout, callback)
    local number = 0
    for _i, page in ipairs(layout.pages) do
        if not page.hidden then number = number + 1 end
        for _j, entry in ipairs(page.hidden and {} or page.modules) do
            local id = api.layout.entryId(entry)
            for _k, prefix in ipairs{ ITEMS_PREFIX, PREFIX } do
                local key = prefix .. id .. "_items"
                local actions = api.settings:readSetting(key)
                if actions == nil and prefix == ITEMS_PREFIX and api.modules.baseId(id) == ROW then actions = {} end
                if type(actions) == "table" and callback(id, actions, key, page, number) then return true end
            end
        end
    end
    return false
end

-- Numéro de la page où est le bouton ; nil s'il n'est pas sur l'accueil.
local function placedOn(api, layout)
    local found
    eachList(api, layout, function(_id, actions, _key, _page, number)
        for _i, action in ipairs(actions) do
            if action == ACTION_ID then found = number end
        end
        return found ~= nil
    end)
    return found
end

--- « absent », ou « present » et le numéro de la page ; nil si le bouton ne peut pas être ajouté à l'accueil.
function Home.state()
    local api = simpleUI()
    if not api then return end
    local ok, page = pcall(function() return placedOn(api, api.layout.load()) end)
    if not ok then
        logger.warn("elzevir: accueil de SimpleUI illisible :", page)
        return
    end
    if page then return "present", page end
    return "absent"
end

--- Hauteurs

local function moduleHeight(tools, api, id, width)
    local module = api.modules.get(id)
    if not module then return 0 end
    local ctx = { pfx = PREFIX, pfx_qa = ITEMS_PREFIX, inner_w = tools.core.getInnerW(), col_w = width }
    return module.getHeight(ctx) + (tools.label.describe(module, ctx) and tools.label.height(id) or 0)
        + tools.chrome.boxInset(tools.chrome.resolve(PREFIX, id))
end

-- Hauteur de `page`, et milieu du module `wanted` s'il y est.
local function heightOf(tools, api, page, wanted)
    local bottom, middle = 0, nil
    local function gap(id) return tools.config.getModuleGapPx(id, PREFIX, tools.core.MOD_GAP) end
    for _i, row in ipairs((tools.layout.pageRows(page, PREFIX))) do
        local top, highest = bottom + gap(row.ids[1]), 0
        for _j, column in ipairs(row.cols) do
            local height = 0
            for i, id in ipairs(column.ids) do
                if i > 1 then height = height + gap(id) end
                local own = moduleHeight(tools, api, id, math.floor(tools.core.getInnerW() * column.span / row.of))
                if id == wanted then middle = top + height + own / 2 end
                height = height + own
            end
            highest = math.max(highest, height)
        end
        bottom = top + highest
    end
    return bottom, middle
end

-- Hauteur disponible, au-dessus des points qui indiquent la page.
local function room(tools)
    return tools.core.getContentHeight() - Screen:scaleBySize(PAGE_DOTS)
end

-- Le module `id` de `page` se voit-il ?
local function isVisible(tools, api, page, id)
    if not tools then return false end
    local ok, _bottom, middle = pcall(heightOf, tools, api, page, id)
    return ok and middle ~= nil and middle <= room(tools)
end

-- La rangée `id` tient-elle au bas de `page` ? La marge couvre une estimation un peu courte.
local function fits(tools, api, page, id)
    if not tools then return false end
    local modules = {}
    for i, entry in ipairs(page.modules) do modules[i] = entry end
    table.insert(modules, id)
    local ok, bottom = pcall(heightOf, tools, api, { modules = modules })
    return ok and bottom <= room(tools) - tools.core.MOD_GAP
end

--- Ajout

local function add(api)
    local layout = api.layout.load()
    local placed = placedOn(api, layout)
    if placed then return placed end
    local tools = measuring()
    eachList(api, layout, function(id, actions, key, page, number)
        if api.modules.baseId(id) ~= ROW or #actions >= api.rows.maxItems(id, PREFIX) or not isVisible(tools, api, page, id) then
            return false
        end
        local longer = {}
        for i, action in ipairs(actions) do longer[i] = action end
        table.insert(longer, ACTION_ID)
        api.settings:saveSetting(key, longer)
        placed = number
        return true
    end)
    if not placed then
        local id = api.modules.createInstance(ROW)
        if not id then error("rangée non créée", 0) end
        api.settings:saveSetting(ITEMS_PREFIX .. id .. "_items", { ACTION_ID })
        local number = 0
        for _i, page in ipairs(layout.pages) do
            if not page.hidden then
                number = number + 1
                if fits(tools, api, page, id) then
                    table.insert(page.modules, id)
                    placed = number
                    break
                end
            end
        end
        if not placed then
            table.insert(layout.pages, { id = os.time(), modules = { id } }) -- comme l'éditeur de SimpleUI
            placed = number + 1
        end
    end
    api.layout.save(layout) -- redessine aussi l'accueil, s'il est ouvert
    return placed
end

--- Ajoute le bouton à l'accueil, une seule fois. Renvoie le numéro de sa page, ou faux en cas d'échec.
function Home.add()
    local api = simpleUI()
    if not api then return false end
    local ok, page = pcall(add, api)
    if ok then return page end
    logger.warn("elzevir: accueil de SimpleUI non modifié :", page)
    return false
end

return Home
