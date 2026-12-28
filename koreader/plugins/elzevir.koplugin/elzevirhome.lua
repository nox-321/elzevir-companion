--[[
Réglages Elzevir depuis l'accueil de SimpleUI : action « Elzevir », et sa place dans une rangée d'actions rapides.

  · L'action est enregistrée par `QA.register`, comme « Synchroniser » (`elzevirsync.lua`) : on peut aussi la choisir dans les
    réglages de SimpleUI. Ce n'est pas une action personnelle (`custom_qa_…`) : celle-ci garderait le chemin de l'icône, que
    la sauvegarde des réglages écarte.
  · `Home.add` ne fait que ce que fait l'éditeur de disposition de SimpleUI, avec ses fonctions. Le bouton rejoint la première
    rangée d'actions rapides qui a de la place ; sinon, une rangée est ajoutée au bas de la première page.
  · Dépend d'API internes de SimpleUI ; s'il en manque une, rien n'est proposé.
]]

local Dispatcher = require("dispatcher")
local PluginLoader = require("pluginloader")
local logger = require("logger")

local FOLDER = debug.getinfo(1, "S").source:match("^@(.*)/") or "."
local ACTION_ID = "elzevir_settings" -- enregistré dans les réglages des utilisateurs : ne pas changer
local ROW = "quick_actions_row"
local PREFIX, ITEMS_PREFIX = "simpleui_hs_", "simpleui_hs_qa_" -- réglages de l'accueil, et contenu de ses rangées

local t = require("elzevirlang").t

local Home = {}

--- Action proposée dans les gestes de KOReader, avec ou sans SimpleUI.
function Home.registerGesture()
    Dispatcher:registerAction(ACTION_ID, { category = "none", event = "ElzevirShowSettings", title = t("home.action"), general = true })
end

--- Action « Elzevir » proposée dans SimpleUI. `open` ouvre les réglages.
function Home.register(QA, open)
    QA.register{
        id = ACTION_ID,
        label = "Elzevir", -- les rangées de SimpleUI coupent un libellé plus long
        icon = FOLDER .. "/icons/elzevir.svg",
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

-- Appelle `callback(id, actions, clé)` pour chaque module de l'accueil qui a une liste d'actions ; s'arrête s'il renvoie vrai.
local function eachList(api, layout, callback)
    for _i, page in ipairs(layout.pages) do
        for _j, entry in ipairs(page.modules) do
            local id = api.layout.entryId(entry)
            for _k, prefix in ipairs{ ITEMS_PREFIX, PREFIX } do
                local key = prefix .. id .. "_items"
                local actions = api.settings:readSetting(key)
                if actions == nil and prefix == ITEMS_PREFIX and api.modules.baseId(id) == ROW then actions = {} end
                if type(actions) == "table" and callback(id, actions, key) then return true end
            end
        end
    end
    return false
end

local function isPlaced(api, layout)
    return eachList(api, layout, function(_id, actions)
        for _i, action in ipairs(actions) do
            if action == ACTION_ID then return true end
        end
    end)
end

--- « absent » ou « present » ; nil si le bouton ne peut pas être ajouté à l'accueil.
function Home.state()
    local api = simpleUI()
    if not api then return end
    local ok, placed = pcall(function() return isPlaced(api, api.layout.load()) end)
    if not ok then
        logger.warn("elzevir: accueil de SimpleUI illisible :", placed)
        return
    end
    return placed and "present" or "absent"
end

local function add(api)
    local layout = api.layout.load()
    if isPlaced(api, layout) then return end
    local joined = eachList(api, layout, function(id, actions, key)
        if api.modules.baseId(id) ~= ROW or #actions >= api.rows.maxItems(id, PREFIX) then return false end
        local longer = {}
        for i, action in ipairs(actions) do longer[i] = action end
        table.insert(longer, ACTION_ID)
        api.settings:saveSetting(key, longer)
        return true
    end)
    if not joined then
        local id = api.modules.createInstance(ROW)
        if not id then error("rangée non créée", 0) end
        api.settings:saveSetting(ITEMS_PREFIX .. id .. "_items", { ACTION_ID })
        table.insert(layout.pages[1].modules, id)
    end
    api.layout.save(layout) -- redessine aussi l'accueil, s'il est ouvert
end

--- Ajoute le bouton à l'accueil, une seule fois. Renvoie faux en cas d'échec.
function Home.add()
    local api = simpleUI()
    if not api then return false end
    local ok, problem = pcall(add, api)
    if not ok then logger.warn("elzevir: accueil de SimpleUI non modifié :", problem) end
    return ok
end

return Home
