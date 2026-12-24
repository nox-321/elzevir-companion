--[[
Rafraîchissement de la bibliothèque de SimpleUI : elle ne relit pas le disque d'elle-même quand des
livres arrivent.

COMMENT ÇA MARCHE
  · Après un téléchargement du plugin OPDS : à l'unité, par la synchronisation (native ou
    « Synchroniser ») ou par la liste de téléchargements ; et à la demande, par un geste.
  · La synchronisation et la liste téléchargent dans un sous-processus, d'où rien ne peut changer
    l'écran : on attend, dans le processus principal, la fin de la fonction qui l'a lancé.
  · L'ancien fork de SimpleUI savait déjà le faire (`refreshLibrary`). S'il est encore installé,
    rien n'est accroché ici : on se contente de l'appeler après « Synchroniser ».

LIMITES CONNUES
  · Rien après « Écraser » ou « Télécharger des copies » (fichiers en double de la synchro native).
  · Dépend d'API internes de SimpleUI et du plugin OPDS ; s'il en manque une, cette étape est sautée.
]]

local PluginLoader = require("pluginloader")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local t = require("elzevirlang").t

local ACTION_ID = "simpleui_library_refresh" -- identifiant du fork : les gestes déjà réglés restent valables

local Library = {}

local function call(func, ...)
    if type(func) ~= "function" then return end
    local ok, result = pcall(func, ...)
    if ok then return result end
    logger.warn("elzevir: rafraîchissement de la bibliothèque incomplet", result)
end

-- Module de SimpleUI, s'il a déjà servi : sinon, il n'a rien en mémoire à rafraîchir.
local function loaded(name)
    local module = package.loaded[name]
    return type(module) == "table" and module or {}
end

local function refreshNow()
    local fm = loaded("apps/filemanager/filemanager").instance
    if fm and fm.simpleui and fm.simpleui.refreshLibrary then
        call(fm.simpleui.refreshLibrary, fm.simpleui)
        return
    end
    local scan = loaded("engines/sui_library_scan")
    call(scan.invalidate)
    call(scan.invalidateTextMeta)
    if fm then call(fm.onRefresh, fm) end
    -- Les écrans d'accueil gardent leur propre liste ; un écran fermé est laissé tel quel.
    local engine = loaded("engines/sui_screen_engine")
    for _i, id in ipairs(call(engine.knownScreenIds) or {}) do
        call(engine.refreshScreen, id, false)
    end
end

--- Au prochain tour de boucle : plusieurs demandes à la suite n'en font qu'une.
function Library.refresh()
    UIManager:unschedule(refreshNow)
    UIManager:nextTick(refreshNow)
end

local function hookDownloads()
    local ok, OPDSBrowser = pcall(require, "opdsbrowser")
    -- La classe est commune à la bibliothèque et au lecteur, qui créent chacun ce plugin.
    if not ok or type(OPDSBrowser) ~= "table" or OPDSBrowser._elzevir_refresh then return end
    OPDSBrowser._elzevir_refresh = true

    -- À l'unité : seul cas où un `caller_callback` est donné.
    local downloadFile = OPDSBrowser.downloadFile
    if type(downloadFile) == "function" then
        OPDSBrowser.downloadFile = function(browser, path, url, username, password, caller_callback)
            return downloadFile(browser, path, url, username, password, caller_callback and function(...)
                Library.refresh()
                return caller_callback(...)
            end)
        end
    end
    for _i, name in ipairs({ "downloadPendingSyncs", "downloadDownloadList" }) do
        local original = OPDSBrowser[name]
        if type(original) == "function" then
            OPDSBrowser[name] = function(...)
                local result = original(...)
                Library.refresh()
                return result
            end
        end
    end
end

--- À appeler une fois les plugins chargés. Sans effet sans SimpleUI, ou avec le fork.
function Library.install()
    local simpleui
    for _i, plugin in ipairs(PluginLoader.enabled_plugins or {}) do
        if plugin.name == "simpleui" then simpleui = plugin end
    end
    if not simpleui or simpleui.refreshLibrary then return end
    hookDownloads()
    require("dispatcher"):registerAction(ACTION_ID, {
        category = "none",
        event = "ElzevirRefreshLibrary",
        title = t("library.refresh"),
        filemanager = true,
    })
end

return Library
