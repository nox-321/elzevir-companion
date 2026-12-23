--[[
2-elzevir-sync.lua — Action « Synchroniser » pour la barre de navigation de SimpleUI.

Un appui lance la synchronisation FORCÉE des catalogues OPDS cochés (l'équivalent de
« Force sync all catalogs ») : les livres cochés « Synchroniser » dans Elzevir sont
téléchargés dans le dossier de synchronisation.

INSTALLATION
  Copier ce fichier dans le dossier `patches/` de KOReader, redémarrer, puis ajouter
  l'action à la barre dans les réglages de SimpleUI (voir device/README.md).
  Le patch ne modifie pas la barre lui-même.

PRÉREQUIS
  SimpleUI et le plugin « OPDS » (fourni avec KOReader), un catalogue dont la
  synchronisation est cochée et un dossier de synchronisation choisi.

COMMENT ÇA MARCHE
  · SimpleUI retire de la barre tout onglet dont l'action n'est pas encore connue :
    l'action est enregistrée juste après le chargement des plugins, avant que SimpleUI
    ne soit instancié et ne lise sa barre.
  · Le navigateur OPDS sert sans être affiché (`extend`, donc sans `init`).
  · Les téléchargements restés en attente d'une synchro précédente sont d'abord oubliés
    pour les catalogues cochés. La synchro forcée relit de toute façon leur liste ;
    un doublon serait demandé deux fois, et le second essai (404 : Elzevir décoche le
    livre dès le premier envoi) ferait supprimer le fichier qui vient d'arriver.

LIMITES CONNUES
  · Écrase sans demander un fichier de même nom déjà présent.
  · 50 fichiers au plus par catalogue et par synchro (réglage du plugin OPDS).
  · Dépend d'API internes de SimpleUI et du plugin OPDS.

Testée sur KOReader v2026.07.1 (émulateur Linux x86_64, 1404x1872) avec SimpleUI cdb3a87.
Licence : AGPL-3.0 (cohérente avec KOReader).
]]

local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local PluginLoader = require("pluginloader")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")

local ACTION_ID = "elzevir_sync"

local function message(text)
    UIManager:show(InfoMessage:new{ text = text })
end

-- Écran courant (gestionnaire de fichiers, sinon lecteur) : il porte les plugins.
local function currentUI()
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    local ReaderUI = package.loaded["apps/reader/readerui"]
    return FileManager and FileManager.instance or ReaderUI and ReaderUI.instance
end

local function forceSync(ui, opds, OPDSBrowser)
    local failed = false
    local browser = OPDSBrowser:extend{
        settings = opds.opds_settings,
        servers = opds.servers,
        downloads = opds.downloads,
        pending_syncs = opds.pending_syncs,
        _manager = opds,
        sync = true,
        sync_force = true,
    }
    -- Un catalogue illisible affiche déjà son erreur : ne pas annoncer « à jour » ensuite.
    browser.fetchFeed = function(self, url, headers_only)
        local feed = OPDSBrowser.fetchFeed(self, url, headers_only)
        if not feed and not headers_only then failed = true end
        return feed
    end

    local synced = {}
    for _i, server in ipairs(opds.servers) do
        if server.sync then synced[server.url] = true end
    end
    for i = #opds.pending_syncs, 1, -1 do
        if synced[opds.pending_syncs[i].catalog] then table.remove(opds.pending_syncs, i) end
    end

    local info = InfoMessage:new{ text = _("Synchronizing lists…") }
    UIManager:show(info)
    UIManager:forceRePaint()
    local ok, err = pcall(function()
        for _i, server in ipairs(opds.servers) do
            if server.sync then browser:fillPendingSyncs(server) end
        end
    end)
    UIManager:close(info)
    if not ok then error(err, 0) end

    if #opds.pending_syncs > 0 then
        Trapper:wrap(function()
            browser:downloadPendingSyncs()
            -- Le téléchargement a lieu dans un sous-processus : SimpleUI n'en sait rien ici.
            if ui.simpleui and ui.simpleui.refreshLibrary then ui.simpleui:refreshLibrary() end
        end)
    elseif not failed then
        message(_("Up to date!"))
    end
end

local function execute()
    local ui = currentUI()
    local opds = ui and ui.opds
    local ok, OPDSBrowser = pcall(require, "opdsbrowser")
    if not opds or not opds.loadSettings or not ok
            or not OPDSBrowser.fillPendingSyncs or not OPDSBrowser.downloadPendingSyncs then
        logger.warn("elzevir-sync: plugin OPDS absent ou incompatible")
        message("Synchronisation impossible : le plugin OPDS est désactivé ou incompatible.")
        return
    end

    opds:loadSettings()
    local has_catalog = false
    for _i, server in ipairs(opds.servers) do
        has_catalog = has_catalog or server.sync
    end
    if not has_catalog then
        message("Aucun catalogue à synchroniser.\n\nDans le catalogue OPDS, appui long sur le catalogue Elzevir, puis cocher sa synchronisation.")
        return
    end
    local dir = opds.opds_settings.sync_dir
    if not dir or lfs.attributes(dir, "mode") ~= "directory" then
        message("Dossier de synchronisation absent.\n\nLe choisir dans le menu du catalogue OPDS.")
        return
    end

    NetworkMgr:runWhenConnected(function()
        local done, err = pcall(forceSync, ui, opds, OPDSBrowser)
        if not done then
            logger.warn("elzevir-sync: échec de la synchronisation", err)
            message("La synchronisation a échoué.")
        end
    end)
end

-- Pour « Synchroniser maintenant » du plugin Elzevir, avec ou sans SimpleUI.
package.loaded["elzevir_sync"] = { execute = execute }

local function register()
    local enabled = {}
    for _i, plugin in ipairs(PluginLoader.enabled_plugins or {}) do
        enabled[plugin.name] = true
    end
    if not enabled.simpleui then
        logger.info("elzevir-sync: SimpleUI absent, action non proposée")
        return
    end
    local ok, QA = pcall(require, "features/sui_quickactions")
    if not ok or type(QA) ~= "table" or type(QA.register) ~= "function" then
        logger.warn("elzevir-sync: version de SimpleUI incompatible, action non proposée")
        return
    end
    -- Sans OPDS, l'action reste enregistrée : sinon SimpleUI effacerait l'onglet choisi.
    if not enabled.opds then
        logger.warn("elzevir-sync: plugin OPDS absent, la synchronisation ne fonctionnera pas")
    end
    QA.register{
        id = ACTION_ID,
        label = "Synchroniser",
        icon = "nerd:F021",
        kind = "toggle",   -- s'exécute sur place, sans changer d'onglet
        execute = execute,
    }
end

local registered = false
local orig_loadPlugins = PluginLoader.loadPlugins
PluginLoader.loadPlugins = function(self)
    local enabled, disabled = orig_loadPlugins(self)
    if not registered then
        registered = true
        local ok, err = pcall(register)
        if not ok then logger.warn("elzevir-sync: enregistrement impossible", err) end
    end
    return enabled, disabled
end
