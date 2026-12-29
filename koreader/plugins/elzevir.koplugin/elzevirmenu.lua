--[[
Mode simple : quatre onglets courts, les mêmes dans la bibliothèque et en lecture.

  · KOReader lit l'ordre des menus dans `settings/{reader,filemanager}_menu_order.lua`, avec
    `dofile`. Les fichiers écrits ici ne contiennent pas l'ordre : ils le demandent à ce module.
    S'il n'est pas chargé (désactivé, supprimé, en erreur), ils rendent l'ordre précédent : les
    menus complets reviennent seuls.
  · L'ordre est calculé à chaque construction du menu, d'après les entrées présentes. Tout ce qui
    n'est pas affiché va dans `KOMenu:disabled` : MenuSorter plante sur une entrée dont le menu
    d'accueil (`sorting_hint`) n'existe plus.
  · Une entrée masquée reste enregistrée : gestes, raccourcis et appuis longs ne changent pas.
]]

local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local Notice = require("elzevirnotice")
local t = require("elzevirlang").t

local MARK = "-- Mode simple d'Elzevir."
local SUFFIX = ".avant-elzevir"
local SEPARATOR = "----------------------------"
local ROOT = "KOMenu:menu_buttons"
local DISABLED = "KOMenu:disabled"

local CONTEXTS = { "reader", "filemanager" }

local ORDER_FILE = MARK .. [[ Ne pas modifier : « Afficher tous les menus » remet l'ancien fichier.
local ok, order = pcall(function() return package.loaded["elzevirmenu"].order("%s") end)
if ok and type(order) == "table" then return order end
local ok_previous, previous = pcall(dofile, require("datastorage"):getSettingsDir() .. "/%s_menu_order.lua%s")
return ok_previous and type(previous) == "table" and previous or {}
]]

local TABS = {
    { id = "elzevir_tab_book", icon = "livre", reader_only = true, items = {
        "table_of_contents", "go_to", "fulltext_search", "bookmarks", SEPARATOR,
        "elzevir_library",
    } },
    { id = "elzevir_tab_main", icon = "elzevir", notice = true, items = {
        "elzevir_update", "elzevir_catalog", "elzevir_sync", "elzevir_import", "elzevir_settings",
    } },
    { id = "elzevir_tab_device", icon = "appareil", items = {
        "network_wifi", "frontlight", "night_mode", SEPARATOR,
        "sleep", "restart_koreader", "poweroff",
    } },
    { id = "elzevir_tab_advanced", icon = "avance", items = {
        "simpleui", "dictionary_settings", "plugin_management", "ota_update", SEPARATOR,
        "elzevir_full_menus",
    } },
}

-- Entrées de KOReader renommées : clé du texte.
local LABELS = {
    table_of_contents = "simple.tableOfContents",
    go_to = "simple.goToPage",
    fulltext_search = "simple.search",
    bookmarks = "simple.bookmarks",
    network_wifi = "simple.wifi",
    frontlight = "simple.light",
    night_mode = "simple.nightMode",
    sleep = "simple.sleep",
    restart_koreader = "simple.restart",
    poweroff = "simple.powerOff",
    simpleui = "simple.simpleui",
    dictionary_settings = "simple.dictionaries",
    plugin_management = "simple.plugins",
    ota_update = "simple.updates",
}

local SimpleMenu = { CONTEXTS = CONTEXTS }

local captured = {} -- contexte -> entrées du menu en cours de construction
local pristine = {} -- contexte -> copie de l'ordre fourni par KOReader

local function orderPath(context)
    return DataStorage:getSettingsDir() .. "/" .. context .. "_menu_order.lua"
end

local function orderFile(context)
    return string.format(ORDER_FILE, context, context, SUFFIX)
end

local function isFile(path)
    return lfs.attributes(path, "mode") == "file"
end

-- KOReader garde sa table d'ordre d'une construction à l'autre et y fusionne les fichiers :
-- la remettre à l'origine, sur place.
local function resetOrder(context)
    local order = require("ui/elements/" .. context .. "_menu_order")
    if not pristine[context] then
        pristine[context] = util.tableDeepCopy(order)
        return
    end
    for id in pairs(order) do order[id] = nil end
    for id, list in pairs(util.tableDeepCopy(pristine[context])) do order[id] = list end
end

-- Chemin d'icône tel qu'IconWidget l'attend : relatif à `resources/icons/mdlight`.
local function iconName(plugin_path, name)
    if plugin_path:sub(1, 1) == "/" then return "appbar.menu" end
    return "../../../" .. plugin_path .. "/icons/" .. name
end

local function build(context, capture)
    local items = capture.items
    local order, shown = { [ROOT] = {}, [DISABLED] = {} }, { [ROOT] = true }
    for id in pairs(pristine[context]) do order[id] = order[id] or {} end
    for _i, tab in ipairs(TABS) do
        if context == "reader" or not tab.reader_only then
            items[tab.id] = { icon = iconName(capture.plugin_path, tab.icon) }
            if tab.notice then
                local list, plugin_path = items[tab.id], capture.plugin_path -- cette table devient l'onglet du menu
                capture.notice.list = list
                capture.notice.set_icon = function() list.icon = iconName(plugin_path, Notice.icon()) end
                capture.notice.set_icon()
            end
            shown[tab.id] = true
            table.insert(order[ROOT], tab.id)
            order[tab.id] = tab.items
            for _j, id in ipairs(tab.items) do
                shown[id] = true
                if items[id] and LABELS[id] then
                    items[id].text = t(LABELS[id])
                    items[id].text_func = nil
                end
            end
        end
    end
    for id in pairs(items) do
        if not shown[id] then table.insert(order[DISABLED], id) end
    end
    return order
end

-- SimpleUI sait masquer des entrées de menu : pas celle qui ramène aux menus complets.
local function protectWayBack()
    local hide = package.loaded["features/sui_menu_hide"]
    if type(hide) == "table" and type(hide.PROTECTED) == "table" then
        hide.PROTECTED.elzevir_full_menus = true
    end
end

--- Ordre demandé par le fichier ; nil si le menu doit rester complet.
function SimpleMenu.order(context)
    local capture = captured[context]
    captured[context] = nil
    resetOrder(context)
    if not capture then return end
    local ok, order = pcall(build, context, capture)
    if not ok then
        logger.warn("elzevir: mode simple impossible, menus complets", order)
        return
    end
    protectWayBack()
    return order
end

local function isOurs(context)
    local file = io.open(orderPath(context), "r")
    if not file then return false end
    local start = file:read(#MARK)
    file:close()
    return start == MARK
end

function SimpleMenu.isEnabled()
    for _i, context in ipairs(CONTEXTS) do
        if isOurs(context) then return true end
    end
    return false
end

-- Écrit par un fichier temporaire : un fichier tronqué ferait planter l'ouverture des menus.
local function writeFile(path, content, is_data)
    local temporary = path .. ".tmp"
    if util.writeToFile(content, temporary, true, is_data) and loadfile(temporary) and os.rename(temporary, path) then
        return true
    end
    os.remove(temporary)
    return false
end

--- Retient les entrées du menu en construction ; KOReader lit l'ordre juste après. `notice` : voir `Notice.menu`.
function SimpleMenu.capture(context, items, plugin_path, notice)
    captured[context] = { items = items, plugin_path = plugin_path, notice = notice }
    -- Un de nos fichiers abîmé empêcherait d'ouvrir le menu : le refaire.
    local path = orderPath(context)
    if isOurs(context) and not loadfile(path) then
        logger.warn("elzevir: fichier de menu abîmé, réécrit :", path)
        if not writeFile(path, orderFile(context)) then os.remove(path) end
    end
end

--- Fichier d'ordre propre à l'utilisateur, mode simple actif ou non ; nil s'il n'y en a pas.
function SimpleMenu.userFile(context)
    local path = orderPath(context)
    if isOurs(context) then path = path .. SUFFIX end
    return isFile(path) and path or nil
end

function SimpleMenu.disable()
    local ok = true
    for _i, context in ipairs(CONTEXTS) do
        if isOurs(context) then
            local path = orderPath(context)
            local done
            if isFile(path .. SUFFIX) then done = os.rename(path .. SUFFIX, path) else done = os.remove(path) end
            ok = ok and done and true or false
        end
        -- Sans redémarrage, un menu reconstruit chercherait encore nos onglets.
        if pristine[context] then resetOrder(context) end
    end
    return ok
end

function SimpleMenu.enable()
    for _i, context in ipairs(CONTEXTS) do
        local path = orderPath(context)
        if not isOurs(context) then
            local previous = isFile(path)
            local saved = not previous and (not isFile(path .. SUFFIX) or os.remove(path .. SUFFIX))
                or previous and os.rename(path, path .. SUFFIX)
            if not saved or not writeFile(path, orderFile(context)) then
                if previous and not isFile(path) then os.rename(path .. SUFFIX, path) end
                SimpleMenu.disable()
                return false
            end
        end
    end
    return true
end

-- Un ordre reçu du serveur donne-t-il un menu utilisable ? KOReader tournerait en rond sur un menu
-- contenu dans lui-même, et planterait si un menu d'accueil manquait.
function SimpleMenu.isValidOrder(context, order)
    if not pristine[context] then resetOrder(context) end
    local merged = {}
    for id, list in pairs(pristine[context]) do merged[id] = list end
    for id, list in pairs(order) do
        if type(id) ~= "string" or type(list) ~= "table" then return false end
        for i, item in pairs(list) do
            if type(i) ~= "number" or type(item) ~= "string" then return false end
        end
        merged[id] = list
    end
    local reached = {}
    local function walk(id)
        if id == SEPARATOR then return true end
        if reached[id] then return merged[id] == nil end
        reached[id] = true
        for _i, child in ipairs(merged[id] or {}) do
            if not walk(child) then return false end
        end
        return true
    end
    if not walk(ROOT) then return false end
    -- Menus que KOReader et ses modules désignent comme accueil, et chemins indispensables.
    for _i, id in ipairs{ "setting", "tools", "main", "device", "document", "more_tools", "screen", "navigation",
            "physical_buttons_setup", "plugin_management" } do
        if not reached[id] then return false end
    end
    for _i, id in ipairs(merged[DISABLED] or {}) do
        if merged[id] or id == "plugin_management" then return false end
    end
    return context ~= "reader" or reached.navi == true
end

--- Remplace le fichier d'ordre de l'utilisateur par ces données (texte de `dump`). Le mode simple
--- doit être désactivé.
function SimpleMenu.writeUserFile(context, content)
    return writeFile(orderPath(context), content, true)
end

return SimpleMenu
