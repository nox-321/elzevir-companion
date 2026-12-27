--[[
Synchronisation forcée des catalogues OPDS cochés (l'équivalent de « Force sync all catalogs ») :
les livres cochés « Synchroniser » dans Elzevir sont téléchargés dans le dossier de synchronisation.
Elle part du menu Elzevir, ou de l'action « Synchroniser » proposée dans les onglets de SimpleUI.

COMMENT ÇA MARCHE
  · SimpleUI efface de sa barre tout onglet dont l'action n'est pas encore connue. L'action est
    donc enregistrée avant la création du premier plugin : KOReader les a alors tous chargés, et
    SimpleUI n'a pas encore lu sa barre. Ne pas compter sur l'ordre des plugins, qui dépend de
    leur dossier.
  · Le navigateur OPDS sert sans être affiché (`extend`, donc sans `init`).
  · Les livres du catalogue Elzevir sont téléchargés par le module, à la place du plugin OPDS (`downloadFile`) :
    fichier final écrit une fois complet, à la place du même livre s'il est déjà là (`elzevirplace.lua`), puis accusé de
    réception (`elzevirreceipt.lua`). La liste, les noms des nouveaux fichiers, la progression et l'interruption
    restent ceux du plugin OPDS, comme tout le reste pour les autres catalogues.
  · Un CBZ coupé ou interrompu reprend à la synchro suivante (`elzevirpartial.lua`).
  · Les accusés en attente partent avant la lecture des listes, ceux de cette synchro avec l'inventaire.
  · Les téléchargements restés en attente d'une synchro précédente sont d'abord oubliés
    pour les catalogues cochés. La synchro forcée relit de toute façon leur liste ;
    un doublon serait téléchargé deux fois.
  · L'inventaire part une fois les téléchargements finis, interrompus ou inutiles, sans rien
    afficher, suivi des surlignages et du temps de lecture ; les polices sont synchronisées en même temps
    (`elzevirfonts.lua`). Leur échec ne gêne pas la synchronisation.

LIMITES CONNUES
  · Autres catalogues : écrase sans demander un fichier de même nom déjà présent.
  · 50 fichiers au plus par catalogue et par synchro (réglage du plugin OPDS).
  · Dépend d'API internes de SimpleUI et du plugin OPDS.
]]

local InfoMessage = require("ui/widget/infomessage")
local PluginLoader = require("pluginloader")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")

local Auto = require("elzevirauto")
local Connect = require("elzevirconnect")
local Download = require("elzevirdownload")
local Identity = require("elzevirdevice")
local Inventory = require("elzevirinventory")
local Library = require("elzevirlibrary")
local Partial = require("elzevirpartial")
local Place = require("elzevirplace")
local Reading = require("elzevirreading")
local Receipt = require("elzevirreceipt")
local t = require("elzevirlang").t

local ACTION_ID = "elzevir_sync" -- enregistré dans la barre des utilisateurs : ne pas changer

local Sync = {}

local function message(text)
    UIManager:show(InfoMessage:new{ text = text })
end

-- Écran courant (gestionnaire de fichiers, sinon lecteur) : il porte les plugins.
local function currentUI()
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    local ReaderUI = package.loaded["apps/reader/readerui"]
    return FileManager and FileManager.instance or ReaderUI and ReaderUI.instance
end

-- Une fois les livres arrivés.
local function finish(ui)
    if not ui.elzevir then return end
    for _i, method in ipairs{ "sendInventoryQuietly", "syncFonts" } do
        local ok, err = pcall(ui.elzevir[method], ui.elzevir)
        if not ok then logger.warn("elzevir-sync: échec après les livres :", method, err) end
    end
end

-- Livre ouvert ; nil hors lecture.
local function openFile()
    local reader = (package.loaded["apps/reader/readerui"] or {}).instance
    return reader and reader.document and reader.document.file
end

-- Livres du catalogue Elzevir : téléchargés et rangés par le module, avec accusé de réception. `listed` : sa liste a été lue.
local function takeOver(browser, account, ui, OPDSBrowser, listed)
    local place = Place.new{ dir = browser.settings.sync_dir, account = account,
        identity = Identity.fields(ui.elzevir.state), open_file = openFile() }
    local ours, items = {}, {}
    local function isOurs(item) return item.catalog == account.server.url end
    Receipt.removeArrived(browser.pending_syncs, place, isOurs)
    for _i, item in ipairs(browser.pending_syncs) do
        if isOurs(item) then
            ours[item.url] = true
            table.insert(items, item)
        end
    end
    if listed then Partial.prune(items, place) end
    browser.downloadFile = function(self, path, url, username, password, ...)
        if ours[url] then
            local item = { file = path, url = url, username = username, password = password }
            if place:isOpen(item) then
                Place.noteOpen()
                return false
            end
            local done, code = Download.fetch(item, place)
            if done or not code or code < 300 or code >= 400 then return done end
            -- Redirection : le module n'en suit pas, le plugin OPDS si. Il écrirait sur le fichier d'un autre livre.
            local part = Partial.plainPath(place.dir)
            return OPDSBrowser.downloadFile(self, part, url, username, password) and Download.keep(item, place, part)
        end
        return OPDSBrowser.downloadFile(self, path, url, username, password, ...)
    end
end

local function forceSync(ui, opds, OPDSBrowser)
    local failed = false
    local account = ui.elzevir and ui.elzevir:account()
    Inventory.cancel() -- il enverrait les mêmes accusés ; un nouveau part à la fin
    Reading.cancel()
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
        if account then Receipt.send(account) end
        for _i, server in ipairs(opds.servers) do
            if server.sync then browser:fillPendingSyncs(server) end
        end
    end)
    UIManager:close(info)
    if not ok then error(err, 0) end
    if account then takeOver(browser, account, ui, OPDSBrowser, account.server.sync and not failed) end

    if #opds.pending_syncs > 0 then
        Trapper:wrap(function()
            Auto.hold()
            local done, problem = pcall(browser.downloadPendingSyncs, browser)
            Auto.unhold()
            Download.cleanUp(opds.opds_settings.sync_dir) -- EPUB interrompu ; un CBZ sera repris
            if not done then error(problem, 0) end
            Library.refresh()
            finish(ui)
            if Place.takeOpen() then message(t("sync.openBook")) end
        end)
    else
        if not failed then message(_("Up to date!")) end
        Library.updateCards() -- livres copiés par USB
        finish(ui)
    end
end

function Sync.execute()
    Auto.yield()
    local ui = currentUI()
    local opds = ui and ui.opds
    local ok, OPDSBrowser = pcall(require, "opdsbrowser")
    if not opds or not opds.loadSettings or not ok
            or not OPDSBrowser.fillPendingSyncs or not OPDSBrowser.downloadPendingSyncs then
        logger.warn("elzevir-sync: plugin OPDS absent ou incompatible")
        message(t("sync.opdsMissing"))
        return
    end

    opds:loadSettings()
    local has_catalog = false
    for _i, server in ipairs(opds.servers) do
        has_catalog = has_catalog or server.sync
    end
    if not has_catalog then
        message(t("sync.noCatalog"))
        return
    end
    local dir = opds.opds_settings.sync_dir
    if not dir or lfs.attributes(dir, "mode") ~= "directory" then
        message(t("sync.noFolder"))
        return
    end

    Connect.run(function()
        local done, err = pcall(forceSync, ui, opds, OPDSBrowser)
        if not done then
            logger.warn("elzevir-sync: échec de la synchronisation", err)
            message(t("sync.failed"))
        end
    end)
end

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
        label = t("sync.action"),
        icon = "nerd:F021",
        kind = "toggle",   -- s'exécute sur place, sans changer d'onglet
        execute = Sync.execute,
    }
end

--- À appeler pendant le chargement des plugins : l'action sera enregistrée juste après.
function Sync.registerBeforePlugins()
    local registered = false
    local createPluginInstance = PluginLoader.createPluginInstance
    PluginLoader.createPluginInstance = function(...)
        if not registered then
            registered = true
            local ok, err = pcall(register)
            if not ok then logger.warn("elzevir-sync: enregistrement impossible", err) end
        end
        return createPluginInstance(...)
    end
end

return Sync
