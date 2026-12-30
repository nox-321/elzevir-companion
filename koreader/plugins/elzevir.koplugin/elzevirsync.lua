--[[
« Synchroniser maintenant » : tous les catalogues OPDS cochés, l'équivalent de « Force sync all catalogs », puis
l'inventaire, les surlignages, le temps de lecture et les polices. Depuis le menu, les réglages d'Elzevir, ou l'action
« Synchroniser » proposée dans les onglets de SimpleUI.

COMMENT ÇA MARCHE
  · Le travail est celui de la synchronisation automatique (`elzevirdownload.lua`), dans un seul sous-processus. L'écran en
    lit l'avancement dans un petit fichier, une fois par seconde, et n'est redessiné que s'il a changé.
  · Une fois les livres arrivés, la fenêtre d'avancement peut être masquée : le reste continue.
  · Interrompue, un CBZ coupé reprend à la synchronisation suivante (`elzevirpartial.lua`) ; l'inventaire part quand même,
    sans rien afficher.
  · SimpleUI efface de sa barre tout onglet dont l'action n'est pas encore connue. L'action est
    donc enregistrée avant la création du premier plugin : KOReader les a alors tous chargés, et
    SimpleUI n'a pas encore lu sa barre. Ne pas compter sur l'ordre des plugins, qui dépend de
    leur dossier.
  · Les téléchargements restés en attente d'une synchro précédente sont d'abord oubliés pour les catalogues cochés : leur
    liste est relue en entier.

LIMITES CONNUES
  · Autres catalogues : écrase sans demander un fichier de même nom déjà présent.
  · 50 fichiers au plus par catalogue et par synchro (réglage du plugin OPDS).
  · Dépend d'API internes de SimpleUI et du plugin OPDS.
]]

local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local PluginLoader = require("pluginloader")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local Auto = require("elzevirauto")
local Connect = require("elzevirconnect")
local Dialog = require("elzevirdialog")
local Download = require("elzevirdownload")
local Fonts = require("elzevirfonts")
local History = require("elzevirhistory")
local Home = require("elzevirhome")
local Identity = require("elzevirdevice")
local Ignored = require("elzevirignored")
local Inventory = require("elzevirinventory")
local Library = require("elzevirlibrary")
local Net = require("elzevirnet")
local News = require("elzevirnews")
local Reading = require("elzevirreading")
local Site = require("elzevirsite")
local Task = require("elzevirtask")
local Window = require("elzevirwindow")
local t = require("elzevirlang").t

local ACTION_ID = "elzevir_sync" -- enregistré dans la barre des utilisateurs : ne pas changer
local REFRESH_S = 1
local MIN_STEP = 0.05 -- l'encre électronique clignote : ne pas la solliciter pour si peu
local SHORT_MESSAGE_S = 3
local MAX_TITLES = 8 -- au-delà, le bilan déborderait de l'écran

local Sync = {}

-- Écran courant (gestionnaire de fichiers, sinon lecteur) : il porte les plugins.
local function currentUI()
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    local ReaderUI = package.loaded["apps/reader/readerui"]
    return FileManager and FileManager.instance or ReaderUI and ReaderUI.instance
end

-- Livre ouvert ; nil hors lecture.
local function openFile()
    local reader = (package.loaded["apps/reader/readerui"] or {}).instance
    return reader and reader.document and reader.document.file
end

--- Fenêtre d'avancement

local function progressPath()
    return DataStorage:getSettingsDir() .. "/elzevir-avancement.txt"
end

-- Part faite, de 0 à 1 : les livres arrivés, et ce qui est reçu de celui en cours.
local function shareOf(progress)
    local received = progress.part and lfs.attributes(progress.part, "size") or 0
    local current = progress.size > 0 and math.min(1, received / progress.size) or 0
    return math.min(1, (progress.number - 1 + current) / progress.total)
end

local function progressText(progress)
    local lines = { t("sync.book", { number = progress.number, total = progress.total }), progress.title }
    if progress.size > 0 then table.insert(lines, util.getFriendlySize(progress.size)) end
    return table.concat(lines, "\n")
end

--- Bilan

-- Un nombre nul n'apprend rien : pas de ligne.
local function count(lines, key, value)
    if (tonumber(value) or 0) > 0 then table.insert(lines, { t(key), tostring(value) }) end
end

-- Titres des livres reçus.
local function received(result)
    if result.books == 0 then return t("sync.noNewBook") end
    local titles = {}
    for i, title in ipairs(result.titles) do
        if i > MAX_TITLES then break end
        table.insert(titles, "• " .. title)
    end
    if #result.titles > MAX_TITLES then table.insert(titles, t("list.more", { count = #result.titles - MAX_TITLES })) end
    return t("sync.received", { count = result.books }) .. "\n" .. table.concat(titles, "\n")
end

-- Lignes d'explication d'un bilan, au-dessous des nombres.
local function remarks(result, live_fonts)
    local texts = {}
    if result.open_book then table.insert(texts, t("sync.openBook")) end
    if #result.unread > 0 then table.insert(texts, t("sync.unread", { catalogs = table.concat(result.unread, ", ") })) end
    if result.failure == "folder" then table.insert(texts, t("inventory.noFolder")) end
    if result.failure == "tooMany" then table.insert(texts, t("inventory.tooMany")) end
    local fonts = result.fonts
    if fonts then
        if #fonts.refused > 0 then table.insert(texts, t("fonts.refused", { names = table.concat(fonts.refused, ", ") })) end
        if fonts.failed > 0 then table.insert(texts, t("fonts.failed", { count = fonts.failed })) end
        if fonts.removed > 0 or #fonts.added > 0 and not live_fonts then
            table.insert(texts, t("fonts.restart"))
        elseif #fonts.added > 0 then
            table.insert(texts, t("fonts.whereAdded"))
        end
    end
    return texts
end

-- Échec complet : dire quoi faire. Vrai si c'en était un.
local function showFailure(plugin, kind, result)
    if kind == "unreachable" then
        Dialog.show{
            title = t("sync.unreachableTitle"),
            text = t("sync.unreachable"),
            buttons = {
                { label = t("test.title"), callback = function() plugin:openSettings("test") end },
                { label = t("button.close"), primary = true, cancel = true },
            },
        }
    elseif kind == "untrusted" then
        Dialog.show{
            title = t("certificate.title"),
            text = Net.explainCertificate(result.certificate),
            buttons = {
                { label = t("page.account"), callback = function() plugin:openSettings("account") end },
                { label = t("button.close"), primary = true, cancel = true },
            },
        }
    elseif kind == "refused" then
        Dialog.show{
            title = t("sync.refusedTitle"),
            text = t("server.badCredentials"),
            buttons = {
                { label = t("button.close"), cancel = true },
                { label = t("setup.repair"), primary = true, callback = function() plugin:openSettings("account") end },
            },
        }
    else
        return false
    end
    return true
end

local function showSummary(plugin, result, kind, live_fonts)
    if showFailure(plugin, kind, result) then return end
    local state = plugin.state
    local texts = remarks(result, live_fonts)
    local restart = result.fonts and (result.fonts.removed > 0 or #result.fonts.added > 0 and not live_fonts)
    if not state:nilOrTrue("sync_summary") and kind == "done" and #texts == 0 then
        local text = result.books > 0 and t("auto.books", { count = result.books }) or t("sync.upToDate")
        return UIManager:show(InfoMessage:new{ text = text, timeout = SHORT_MESSAGE_S })
    end

    local lines = {}
    count(lines, "sync.left", result.left)
    if result.inventory then
        count(lines, "sync.onDevice", result.inventory.received)
        count(lines, "sync.matched", result.inventory.matched)
        count(lines, "sync.unknown", result.inventory.unknown)
    end
    if result.fonts then
        count(lines, "sync.fontsAdded", #result.fonts.added)
        count(lines, "sync.fontsRemoved", result.fonts.removed)
    end
    local buttons = { { label = t("button.close"), primary = not restart, cancel = true } }
    if Ignored.count(state, result.unknown or {}) > 0 then
        table.insert(buttons, 1, { label = t("sync.sendBooks"), callback = function() plugin:importBooks() end })
    end
    if restart then
        table.insert(buttons, { label = t("button.restart"), primary = true, callback = Dialog.restartNow })
    end
    Dialog.show{
        title = t(kind == "done" and "sync.done" or "sync.incomplete"),
        text = received(result),
        lines = lines,
        after = #texts > 0 and table.concat(texts, "\n\n") or nil,
        buttons = buttons,
    }
end

--- Déroulement

-- Ce que le plugin OPDS aurait retenu : son dernier livre, pour sa propre synchronisation, et ce qui reste à reprendre.
local function updateOpds(opds, result)
    for _i, server in ipairs(opds.servers) do
        local last = result.last_downloads and result.last_downloads[server.url]
        if last and server.last_download ~= last then
            server.last_download = last
            opds.updated = true
        end
    end
    for _i, item in ipairs(result.pending or {}) do
        table.insert(opds.pending_syncs, item)
        opds.updated = true
    end
end

local function start(plugin, opds)
    local account, state = plugin:account(), plugin.state
    local job = {
        servers = {},
        settings = opds.opds_settings,
        account = account,
        identity = Identity.fields(state),
        open_file = openFile(),
        fonts = state:nilOrTrue("sync_fonts"),
        corrections = state:nilOrTrue("sync_metadata"),
        site = Site.options(state),
        progress = progressPath(),
        news = News.due(state, plugin.version),
    }
    local ticked = {}
    for _i, server in ipairs(opds.servers) do
        if server.sync then
            table.insert(job.servers, server)
            ticked[server.url] = true
        end
    end
    for i = #opds.pending_syncs, 1, -1 do
        if ticked[opds.pending_syncs[i].catalog] then table.remove(opds.pending_syncs, i) end
    end
    Inventory.cancel() -- il enverrait les mêmes accusés ; un nouveau part à la fin
    Reading.cancel()
    os.remove(job.progress)

    local started_at, cancel, dialog = os.time(), nil, nil
    local hidden, books_done, last_text, last_share = false, false, nil, 0

    local function record(result, details)
        History.add(state, { time = started_at, how = "manual", result = result, books = details.books, left = details.left })
        Window.refresh()
    end

    local function interrupt()
        if not cancel then return end
        cancel()
        cancel = nil
        Auto.unhold()
        local progress = Download.readProgress(job.progress) or { books = 0, total = 0 }
        os.remove(job.progress)
        Download.cleanUp(job.settings.sync_dir) -- EPUB interrompu ; un CBZ sera repris
        if progress.other then os.remove(progress.other) end
        record("interrupted", { books = progress.books, left = progress.total - progress.books })
        if progress.books > 0 then Library.refresh() end
        plugin:sendInventoryQuietly()
        Dialog.message(t("auto.books", { count = progress.books }) .. "\n" .. t("auto.left", { count = progress.total - progress.books }),
            t("sync.interrupted"))
    end

    local stop = { { label = t("button.interrupt"), callback = interrupt } }
    local function follow()
        if not cancel then return end
        UIManager:scheduleIn(REFRESH_S, follow)
        local progress = Download.readProgress(job.progress)
        if not progress then return end
        if progress.after then
            if books_done then return end
            books_done = true
            if progress.books > 0 then Library.refresh() end
            if account then
                dialog:change{ text = t("sync.after"), after = false, progress = false, buttons = { { label = t("button.hide"),
                    callback = function() hidden = true end } } }
            end
            return
        end
        local text, share = progressText(progress), shareOf(progress)
        if text == last_text and share - last_share < MIN_STEP then return end
        last_text, last_share = text, share
        dialog:change{ text = text, progress = share, after = account and t("sync.next") or false }
    end

    dialog = Dialog.show{ title = t("sync.running"), text = t("sync.listing"), dismissable = false, buttons = stop }
    Auto.hold()
    cancel = Task.run(function() return Download.run(job) end, function(result)
        cancel = nil
        UIManager:unschedule(follow)
        Auto.unhold()
        dialog:close()
        os.remove(job.progress)
        local kind = History.resultOf(result)
        logger.info("elzevir: synchronisation manuelle :", kind, result and result.books or 0, "livre(s)")
        if not result then
            Download.cleanUp(job.settings.sync_dir)
            record(kind, {})
            return Dialog.message(t("sync.failed"))
        end
        updateOpds(opds, result)
        local ui = currentUI()
        local changed = result.site and Site.receive(state, account, result.site, ui)
        if result.books == 0 and not changed then Library.updateCards() elseif changed or not books_done then Library.refresh() end
        if result.inventory then History.setInventory(state, result.inventory, Ignored.count(state, result.unknown)) end
        News.store(state, result.news)
        if kind == "done" then Auto.forgetRefusal() end
        local live_fonts = not result.fonts or Fonts.register(result.fonts.added)
        record(kind, result)
        if hidden and kind == "done" then return end
        showSummary(ui and ui.elzevir or plugin, result, kind, live_fonts)
    end)
    UIManager:scheduleIn(REFRESH_S, follow)
end

function Sync.execute()
    Auto.yield()
    local ui = currentUI()
    local opds, plugin = ui and ui.opds, ui and ui.elzevir
    local ok, OPDSBrowser = pcall(require, "opdsbrowser")
    if not plugin or not opds or not opds.loadSettings or not ok
            or not OPDSBrowser.fillPendingSyncs or not OPDSBrowser.downloadFile then
        logger.warn("elzevir-sync: plugin OPDS absent ou incompatible")
        return Dialog.message(t("sync.opdsMissing"))
    end

    opds:loadSettings()
    local has_catalog = false
    for _i, server in ipairs(opds.servers) do
        has_catalog = has_catalog or server.sync
    end
    if not has_catalog then
        if not plugin:account() then return plugin:offerSetup(t("account.notConfigured")) end
        return Dialog.confirm{ text = t("sync.noCatalog"), ok = t("setup.repair"), on_ok = function() plugin:openSettings("account") end }
    end
    local dir = opds.opds_settings.sync_dir
    if not dir or lfs.attributes(dir, "mode") ~= "directory" then
        return Dialog.confirm{ text = t("sync.noFolder"), ok = t("folder.choose"), on_ok = function() plugin:openSettings("folder") end }
    end
    Connect.run(function()
        local done, problem = pcall(start, plugin, opds)
        if done then return end
        logger.warn("elzevir-sync: échec de la synchronisation", problem)
        Dialog.message(t("sync.failed"))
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
        execute = function() Sync.execute() end,
    }
    Home.register(QA, function()
        local ui = currentUI()
        if ui and ui.elzevir then ui.elzevir:openSettings() end
    end)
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
