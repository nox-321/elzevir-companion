--[[
Plugin Elzevir — installation : voir https://github.com/nox-321/elzevir-companion.

Le menu de KOReader n'a que l'essentiel : « Bibliothèque Elzevir », « Synchroniser maintenant », « Envoyer des livres au serveur » et « Réglages
Elzevir… », qui ouvre la fenêtre du module (`elzevirwindow.lua`). Tout le reste y est. Une nouvelle version s'y ajoute en tête.

  · fenêtre des réglages : pages (`elzevirpages.lua`, `elzevirreadingpages.lua`), blocs et dessin (`elzevirblocks.lua`,
    `elzevirdraw.lua`), boîtes de dialogue (`elzevirdialog.lua`) ;
  · configuration du catalogue OPDS et de la progression (`elzevirsetup.lua`), avec le mot de passe ou un code
    (`elzevirpair.lua`) ; test de connexion (`elzevircheck.lua`) et journal (`elzevirjournal.lua`) ;
  · bibliothèque complète du serveur, et demande d'un livre (`elzevircatalog.lua`, `elzevircatalogpages.lua`) ;
  · « Synchroniser maintenant », depuis le menu ou la barre de SimpleUI (`elzevirsync.lua`) ;
  · synchronisation automatique et silencieuse : à l'allumage, à l'extinction, toutes les x heures (`elzevirauto.lua`,
    `elzevirwifi.lua`) ; les deux partagent `elzevirdownload.lua` et l'historique (`elzevirhistory.lua`) ;
  · un livre corrigé puis renvoyé remplace l'ancien, sans doublon (`elzevirplace.lua`) ;
  · un CBZ dont le téléchargement a été coupé reprend où il en était (`elzevirpartial.lua`) ;
  · accusés de réception : un livre n'est démarqué dans Elzevir qu'une fois arrivé (`elzevirreceipt.lua`) ;
  · action « Réglages Elzevir », pour un geste ou l'accueil de SimpleUI (`elzevirhome.lua`) ;
  · rafraîchissement de la bibliothèque de SimpleUI après un téléchargement (`elzevirlibrary.lua`) ;
  · fiche des bandes dessinées, lue dans leur `ComicInfo.xml` (`elzevircards.lua`, `elzevircomicinfo.lua`) ;
  · polices déposées dans Elzevir, installées dans KOReader après les livres (`elzevirfonts.lua`) ;
  · inventaire : les livres présents sur la liseuse, signalés à Elzevir à chaque synchronisation
    (`elzevirinventory.lua`) ;
  · surlignages, notes et temps de lecture, envoyés après l'inventaire (`elzevirreading.lua`, `elzevirhighlights.lua`,
    `elzevirstatistics.lua`) ;
  · corrections faites dans « Informations sur le livre », proposées sur le site d'Elzevir (`elzevircorrections.lua`) ;
  · notes et avis donnés aux livres dans KOReader, envoyés avec le reste (`elzevirreviews.lua`) ;
  · envoi à Elzevir des livres absents de sa bibliothèque, choisis dans une liste (`elzevirimport.lua`,
    `elzevirtitles.lua`, `elzevirupload.lua`, `elzevirignored.lua`) ;
  · barres d'état en lecture, en haut et en bas (`elzevirbars.lua`, `elzevirbaritems.lua`, `elzevirbarlayout.lua`), leur
    aperçu (`elzevirpreview.lua`) et leurs préréglages (`elzevirpresets.lua`), et le geste qui les masque
    (`elzevirgestures.lua`) ;
  · mode simple : des menus courts, les mêmes dans la bibliothèque et en lecture (`elzevirmenu.lua`) ;
  · sauvegarde et restauration des réglages sur Elzevir (`elzevirbackup.lua`, et la liste de ce qui peut voyager dans
    `elzevirsettings.lua`) ;
  · identifiant et nom de la liseuse, joints aux sauvegardes et à l'inventaire (`elzevirdevice.lua`) ;
  · mise à jour du module depuis GitHub, à la demande, et retour à la version précédente (`elzevirupdate.lua`,
    `elzevirhttps.lua`, qui vérifie aussi le certificat du serveur Elzevir) ; recherche d'une nouvelle version (`elzevirnews.lua`), signalée dans le menu
    et sur l'accueil de SimpleUI (`elzevirnotice.lua`) ;
  · textes dans la langue de KOReader (`elzevirlang.lua`, un fichier par langue dans `elzevirlocales`).

La synchronisation et la barre du haut étaient des patchs utilisateur ; `elzevirpatches.lua` repère ceux qui restent et
propose de les retirer.

COMMENT ÇA MARCHE — SAUVEGARDE
  · L'adresse et les identifiants sont ceux du catalogue OPDS d'Elzevir.
  · La restauration copie d'abord les réglages actuels, puis écrit après la fermeture de l'écran,
    juste avant le redémarrage : KOReader et SimpleUI enregistrent encore en se fermant.

LIMITES CONNUES
  · KOReader ne vérifie pas les certificats HTTPS (réglage par défaut de LuaSec) ; ce plugin les vérifie pour ses propres
    échanges (`elzevirhttps.lua`), pas pour le catalogue OPDS ni la progression, que KOReader ouvre lui-même.
  · Dépend d'API internes des plugins OPDS et kosync, et de MenuSorter.

Testé sur KOReader v2026.07.1 (émulateur Linux x86_64, 1404x1872).
Licence : AGPL-3.0 (cohérente avec KOReader).
]]

local logger = require("logger")

-- API utilisées : s'il en manque une, le plugin se retire.
local missing
local function need(name, ...)
    local ok, module = pcall(require, name)
    if not ok then
        missing = missing or name
        return
    end
    for _i, method in ipairs({...}) do
        if type(module[method]) ~= "function" then missing = missing or name .. "." .. method end
    end
    return module
end

need("ui/widget/confirmbox", "new")
local DataStorage = need("datastorage", "getSettingsDir")
local Device = need("device", "hasSeamlessWifiToggle", "canRestart")
local Event = need("ui/event", "new")
need("ui/widget/inputdialog", "new")
need("ui/widget/infomessage", "new")
local LuaSettings = need("luasettings", "open", "flush")
local PathChooser = need("ui/widget/pathchooser", "new")
need("ui/widget/textboxwidget", "new")
need("ui/widget/iconwidget", "new")
need("ui/network/manager", "runWhenConnected", "isConnected")
local PluginLoader = need("pluginloader")
local UIManager = need("ui/uimanager", "show", "close", "forceRePaint", "nextTick", "broadcastEvent",
    "restartKOReader", "quit")
local WidgetContainer = need("ui/widget/container/widgetcontainer", "extend")
need("dump")
need("apps/filemanager/filemanagerutil", "getHomeFolder", "openFile", "saveSummary")
need("json")
need("libs/libkoreader-lfs", "attributes")
need("ffi/sha2", "md5")
need("util", "trim", "writeToFile", "diskUsage", "getFriendlySize")

local Lang = need("elzevirlang", "t", "date")
need("elzevirhttps", "call", "get", "setAccepted")
local Connect = need("elzevirconnect", "run", "onSuspend", "onResume")
local Net = need("elzevirnet", "request", "explain", "retryMinutes")
local SimpleMenu = need("elzevirmenu", "capture", "enable")
local Dialog = need("elzevirdialog", "show", "message", "confirm", "busy", "restart")
local Window = need("elzevirwindow", "open", "refresh", "closeAll")
local Backup = need("elzevirbackup", "create", "apply")
local Identity = need("elzevirdevice", "fields", "send")
local Inventory = need("elzevirinventory", "start", "known")
need("elzevircatalog", "list", "groups", "request", "fetchCovers")
local History = need("elzevirhistory", "add", "setInventory")
local Home = need("elzevirhome", "registerGesture", "register", "state", "add")
local Ignored = need("elzevirignored", "split", "count")
local Import = need("elzevirimport", "page", "send")
local Titles = need("elzevirtitles", "read", "apply")
local Patches = need("elzevirpatches", "list", "isRunning", "retire")
local Library = need("elzevirlibrary", "install", "refresh", "updateCards")
local Setup = need("elzevirsetup", "findAccount", "withPassword", "withAccess", "loadCertificates")
local Sync = need("elzevirsync", "execute", "registerBeforePlugins")
local Task = need("elzevirtask", "run", "isActive")
local Auto = need("elzevirauto", "attach", "apply", "change", "choices", "yield")
need("elzevirdownload", "run", "fetch", "readProgress")
need("elzevirformats", "of")
need("elzevircomicinfo", "read", "parse")
need("elzevircards", "update", "forget")
need("elzevirreceipt", "add", "send")
need("elzevirpartial", "new", "watch", "prune")
need("elzevirhighlights", "changed", "encode")
need("elzevircorrections", "changed", "encode")
need("elzevirreviews", "list", "encode", "received")
need("elzevirstatistics", "changed", "encode")
need("readcollection", "write", "addItem", "removeItem", "addCollection", "renameCollection", "removeCollection",
    "getOrderedCollection", "updateCollectionOrder")
need("ui/widget/booklist", "setBookInfoCacheProperty", "resetBookInfoCache")
need("elzevircollections", "apply")
need("elzevirmarks", "apply")
need("elzevirtext", "normalize", "agree")
local Annotations = need("elzevirannotations", "open", "close", "store")
local Positions = need("elzevirpositions", "open", "close", "pending")
local Site = need("elzevirsite", "fetch", "receive")
local Reading = need("elzevirreading", "start", "cancel")
need("elzevirplace", "new", "put", "isOpen")
local Fonts = need("elzevirfonts", "sync", "register", "replaceGone")
need("elzevirgestures", "current", "choose", "claims")
local BarItems = need("elzevirbaritems", "text", "share", "fit", "forgetWifi")
local Bars = need("elzevirbars", "new", "attach", "prepare", "start", "refresh", "detach", "onGesture", "registerAction")
local Update = need("elzevirupdate", "check", "prepare", "install", "previousVersion", "restore", "cleanUp")
local News = need("elzevirnews", "due", "run", "store", "announced")
local Notice = need("elzevirnotice", "setSource", "menu", "refresh")
local Check = need("elzevircheck", "run")
need("elzevirpair", "start")
need("elzevirpresets", "apply")
need("elzevirpreview", "page")
need("elzevirjournal", "read")
local Pages = need("elzevirpages")

if missing then
    logger.warn("elzevir: API de KOReader absente, configuration non proposée :", missing)
    return { disabled = true }
end

local t = Lang.t

Sync.registerBeforePlugins()

local BACKUPS_PATH = "/device/backups"
local STARTUP_DELAY_S = 1 -- l'accueil de SimpleUI s'ouvre juste après le démarrage et couvrirait la question

local message = Dialog.message

local Elzevir = WidgetContainer:extend{
    name = "elzevir",
    is_doc_only = false,
}

local warned = false
local offered_retirement = false
local cleaned_up = false
local replaced = false -- module remplacé sur le disque : l'ancien tourne jusqu'au redémarrage

-- Plugins OPDS et kosync utilisables ? Mémorise la classe kosync, sans instance hors lecture.
function Elzevir:checkPlugins()
    local function usable(plugin, ...)
        if not plugin or type(plugin.settings_file) ~= "string" then return false end
        for _i, method in ipairs({...}) do
            if type(plugin[method]) ~= "function" then return false end
        end
        return true
    end
    local plugins = {}
    for _i, plugin in ipairs(PluginLoader.enabled_plugins or {}) do plugins[plugin.name] = plugin end
    local problem
    if not usable(plugins.opds, "loadSettings") then
        problem = "OPDS"
    elseif not usable(plugins.kosync, "registerEvents", "getProgress")
            or type(plugins.kosync.default_settings) ~= "table" or not pcall(require, "KOSyncQueue") then
        problem = "kosync (synchronisation de la progression)"
    end
    if problem then
        if not warned then
            logger.warn("elzevir: plugin absent, désactivé ou incompatible, configuration non proposée :", problem)
        end
        warned = true
        return false
    end
    self.kosync_class = plugins.kosync
    return true
end

function Elzevir:init()
    self.can_configure = self:checkPlugins()
    local installed, err = pcall(Library.install, function() return self:syncFolder() end)
    if not installed then logger.warn("elzevir: rafraîchissement de la bibliothèque non proposé", err) end
    if not Elzevir.state then
        Elzevir.state = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir.lua")
    end
    Setup.loadCertificates(self.state)
    Notice.setSource(function() return not replaced and News.announced(self.state, self.version) or nil end)
    News.onChange(Notice.refresh)
    if not cleaned_up then
        cleaned_up = true
        Update.cleanUp(self.path)
    end
    -- Première fois : la barre du haut reste affichée si l'ancien patch la fournissait.
    if self.state:hasNot("topbar") then
        self.state:saveSetting("topbar", #Patches.list("topbar") > 0)
        self.state:flush()
    end
    if self.ui.document then
        self.bars = Bars.new(self.ui, self.state)
        self.bars:attach()
    end
    Bars.registerAction()
    Home.registerGesture()

    Auto.attach(self)
    self.ui.menu:registerToMainMenu(self)
    if not offered_retirement and self.state:hasNot("keep_patches") and #Patches.list() > 0 then
        offered_retirement = true
        UIManager:scheduleIn(STARTUP_DELAY_S, function() self:offerRetirement(true) end)
    end
    if self.state:has("restored") then UIManager:scheduleIn(STARTUP_DELAY_S, function() self:showRestored() end) end
end

-- Après `ReaderFont`, avant la mise en page.
function Elzevir:onReadSettings()
    local ok, err = pcall(Fonts.replaceGone, self.ui)
    if not ok then logger.warn("elzevir: police retirée non remplacée", err) end
    if self.bars then self.bars:prepare() end
end

function Elzevir:onReaderReady()
    self.bars:start()
    local ok, err = pcall(Annotations.open, self.ui, self.state)
    if not ok then logger.warn("elzevir: surlignages du site non suivis", err) end
    ok, err = pcall(Positions.open, self)
    if not ok then logger.warn("elzevir: reprise avec le site non proposée", err) end
end

function Elzevir:onSuspend()
    Connect.onSuspend() -- avant : sa connexion peut servir aux deux
    Auto.onSuspend()
    if self.bars then self.bars:suspend() end
end

function Elzevir:onResume()
    Auto.onResume()
    Connect.onResume()
    if self.bars then self.bars:resume() end
end

function Elzevir:onCloseDocument()
    if self.bars then self.bars:detach() end
    Annotations.close()
    local ok, err = pcall(Positions.close)
    if not ok then logger.warn("elzevir: texte de la page non gardé", err) end
end

--- Barres de lecture

-- Proposé à ce module avant les zones tactiles de KOReader.
function Elzevir:onGesture(ges)
    return self.bars and self.bars:onGesture(ges)
end

-- Passage de la page au défilement continu, ou l'inverse.
function Elzevir:onChangeViewMode()
    if self.bars then self.bars:refresh() end
end

function Elzevir:onCharging()
    if self.bars then self.bars:check() end
end
Elzevir.onNotCharging = Elzevir.onCharging
Elzevir.onBookMetadataChanged = Elzevir.onCharging

function Elzevir:onNetworkConnected()
    BarItems.forgetWifi()
    if self.bars then self.bars:check() end
end
Elzevir.onNetworkDisconnected = Elzevir.onNetworkConnected

function Elzevir:onElzevirToggleBars()
    if self.bars then self.bars:toggleHidden() end
    return true
end

--- Menu et fenêtre

function Elzevir:addToMainMenu(menu_items)
    local entries = {
        elzevir_catalog = { text = t("catalog.title"), callback = function() self:openSettings("catalog") end },
        elzevir_sync = { text = t("menu.sync"), callback = function() self:synchronize() end },
        elzevir_import = { text = t("menu.import"), callback = function() self:importBooks() end },
        elzevir_settings = { text = t("menu.settings"), callback = function() self:openSettings() end },
    }
    self.notice = Notice.menu(function() self:openSettings("update") end)
    local update = Notice.version() and self.notice.entry or nil
    if not SimpleMenu.isEnabled() then
        local list = { entries.elzevir_catalog, entries.elzevir_sync, entries.elzevir_import, entries.elzevir_settings }
        if update then table.insert(list, 1, update) end
        self.notice.list = list
        menu_items.elzevir = { text = "Elzevir", sorting_hint = "tools", sub_item_table = list }
        return
    end
    entries.elzevir_update = update
    entries.elzevir_full_menus = { text = t("menu.fullMenus"), keep_menu_open = true, callback = function() self:setSimpleMode(false) end }
    entries.elzevir_library = self.ui.document and {
        text = t("menu.library"),
        callback = function()
            UIManager:nextTick(function() self.ui:handleEvent(Event:new("Home")) end)
        end,
    } or nil
    for id, entry in pairs(entries) do menu_items[id] = entry end
    SimpleMenu.capture(self.ui.document and "reader" or "filemanager", menu_items, self.path, self.notice)
end

--- Ouvre la fenêtre des réglages, à l'accueil ou à la page `id`.
function Elzevir:openSettings(id, arg)
    Window.open(self, Pages, id or "home", arg)
end

-- Geste « Réglages Elzevir ».
function Elzevir:onElzevirShowSettings()
    self:openSettings()
    return true
end

-- Geste « Bibliothèque Elzevir ».
function Elzevir:onElzevirShowCatalog()
    self:openSettings("catalog")
    return true
end

--- Ajoute le bouton « Elzevir » à l'accueil de SimpleUI. `offer_sync` : proposer ensuite de synchroniser.
function Elzevir:addToHome(offer_sync)
    local page = Home.add()
    Window.refresh()
    local text = page == 1 and t("home.added") or page and t("home.addedOnPage", { page = page }) or t("home.notAdded")
    if not offer_sync then return message(text, "Elzevir") end
    Dialog.show{ title = "Elzevir", text = text, buttons = {
        { label = t("menu.sync"), primary = true, callback = function() self:synchronize() end },
        { label = t("button.close"), cancel = true },
    } }
end

function Elzevir:synchronize()
    Sync.execute()
end

-- Geste « Rafraîchir la bibliothèque ».
function Elzevir:onElzevirRefreshLibrary()
    Library.refresh()
    return true
end

function Elzevir:refreshLibrary()
    Library.refresh()
    message(t("library.done"), t("library.title"))
end

--- Propose de retirer les anciens patchs. `at_start` : un refus n'est alors pas redemandé ; la page « À propos » reste.
function Elzevir:offerRetirement(at_start)
    local names = Patches.list()
    if #names == 0 then return end
    Dialog.confirm{
        title = t("patches.title"),
        text = t("patches.confirm", { patches = "• " .. table.concat(names, "\n• ") }),
        dismissable = false, -- un appui à côté vaudrait un refus définitif
        cancel = t("button.keep"),
        on_cancel = function()
            if not at_start then return end
            self.state:makeTrue("keep_patches")
            self.state:flush()
        end,
        ok = t("button.remove"),
        on_ok = function()
            if not Patches.retire() then return message(t("patches.failed")) end
            Window.refresh()
            Dialog.restart(t("patches.removed"))
        end,
    }
end

function Elzevir:setSimpleMode(enabled)
    Dialog.confirm{
        title = t("page.simple"),
        text = t(enabled and "simpleMode.confirmOn" or "simpleMode.confirmOff"),
        ok = t(enabled and "button.activate" or "button.show"),
        on_ok = function()
            local ok
            if enabled then ok = SimpleMenu.enable() else ok = SimpleMenu.disable() end
            Window.refresh()
            if ok then Dialog.restart(t("simpleMode.changed")) else message(t("simpleMode.failed")) end
        end,
    }
end

--- Nom de la liseuse

--- Nom prêt à enregistrer ; nil, après un message, s'il est trop long.
function Elzevir:readName(input) -- luacheck: ignore self
    local name = Identity.cleanName(input)
    if not name then message(t("name.tooLong", { max = Identity.MAX_NAME })) end
    return name
end

function Elzevir:rename()
    Pages.ask{
        title = t("name.title"),
        description = t("name.description", { max = Identity.MAX_NAME }),
        value = Identity.name(self.state),
        hint = Identity.model(),
        on_done = function(input)
            local name = self:readName(input)
            if not name then return false end
            if not Identity.setName(self.state, name) then
                message(t("name.failed"))
                return false
            end
            Window.refresh()
        end,
    }
end

--- Compte

--- La configuration est-elle possible ? Il faut les plugins OPDS et kosync de KOReader.
function Elzevir:canConfigure()
    return self.can_configure and self.ui.opds ~= nil
end

--- Compte Elzevir enregistré pour le catalogue OPDS ; nil s'il n'y en a pas.
function Elzevir:account()
    if self.ui.opds then
        self.ui.opds:loadSettings()
        return Setup.findAccount(self.ui.opds.servers)
    end
    return Setup.findAccount(LuaSettings:open(DataStorage:getSettingsDir() .. "/opds.lua"):readSetting("servers"))
end

--- Réglages de progression de KOReader ; nil sans son plugin.
function Elzevir:progressSettings()
    return self.kosync_class and Setup.progressSettings(self.kosync_class)
end

-- Appelle `callback` avec le compte, une fois connecté ; sinon propose de configurer.
function Elzevir:withAccount(callback)
    Auto.yield()
    local account = self:account()
    if account then
        Connect.run(function() callback(account) end)
    elseif self:canConfigure() then
        self:offerSetup(t("account.notConfigured"))
    else
        message(t("account.noCatalog"))
    end
end

function Elzevir:offerSetup(text)
    Dialog.confirm{ text = text, cancel = t("button.close"), ok = t("button.configure"), on_ok = function() self:openSettings("account") end }
end

--- Teste la connexion. `report(en cours, résultat)` ; `set_cancel` reçoit de quoi arrêter, ou nil.
function Elzevir:testConnection(wanted, report, set_cancel)
    local account = self:account()
    if not account then return end
    Auto.yield()
    Connect.run(function()
        if not wanted() then return end
        report(true)
        set_cancel(Task.run(function()
            return Check.run{ account = account, dir = self:syncFolder(), kosync = self:progressSettings() }
        end, function(result)
            set_cancel(nil)
            if result and result.server.version then News.store(self.state, { server = result.server.version }) end
            report(false, result)
        end))
    end, wanted)
end

--- Sauvegarde et restauration

local function callBackups(account, method, path, body)
    return Net.request(method, account.address .. BACKUPS_PATH .. path, body,
        { Authorization = Net.basicAuth(account.username, account.password) })
end

-- Envoie les réglages. Renvoie le nombre de réglages écartés ; nil et un message sinon.
function Elzevir:sendBackup(account)
    UIManager:broadcastEvent(Event:new("FlushSettings"))
    local code, data, headers, refused
    local ok, failure = pcall(Dialog.busy, t("backup.running"), function()
        local document, problem
        document, refused = Backup.create(self.state)
        code, data, headers = Identity.send(Identity.fields(self.state), function(fields)
            local body, text, cause = Backup.encode(document, fields)
            if body then return callBackups(account, "POST", "", body) end
            if cause then logger.warn("elzevir: sauvegarde impossible", cause) end
            problem = text
        end)
        return problem
    end)
    if not ok then
        logger.warn("elzevir: sauvegarde interrompue", failure)
        return nil, t("backup.failed")
    end
    if failure then return nil, failure end
    if code ~= 201 or not data then return nil, Net.explain(code, data, headers) end
    self.state:saveSetting("last_backup", tonumber(data.created_at) or os.time())
    self.state:flush()
    Window.refresh()
    return refused
end

function Elzevir:backup()
    self:withAccount(function(account)
        local refused, failure = self:sendBackup(account)
        if not refused then return message(failure) end
        message(t("backup.doneHelp") .. (refused > 0 and "\n\n" .. t("backup.skipped", { count = refused }) or ""), t("backup.done"))
    end)
end

-- « Salon (InkPad 4) », « InkPad 4 (non identifiée) ».
local function originLabel(origin)
    local detail = not origin.identified and t("restore.unidentified") or origin.model
    return detail and origin.name .. " (" .. detail .. ")" or origin.name
end

function Elzevir:chooseBackup()
    self:withAccount(function(account)
        local code, data, headers = Dialog.busy(t("restore.loadingList"), function()
            return callBackups(account, "GET", "")
        end)
        if code ~= 200 or not data then return message(Net.explain(code, data, headers)) end
        local own_id, lists = Identity.id(self.state), { own = {}, others = {} }
        for _i, backup in ipairs(data) do
            if type(backup) == "table" and type(backup.id) == "number" and type(backup.created_at) == "number" then
                local origin, date = Identity.origin(backup, own_id), Lang.date(backup.created_at, true)
                -- Nom et épingle, donnés sur le site : absents d'un serveur antérieur à la 1.5.0, `null` s'il n'y en a pas.
                local name = type(backup.label) == "string" and backup.label ~= "" and backup.label:sub(1, 200) or nil
                local version = "KOReader " .. tostring(backup.koreader_version):sub(1, 40)
                local label = date .. " — " .. originLabel(origin)
                table.insert(origin.own and lists.own or lists.others, {
                    title = name or date,
                    sub = (name and date .. "\n" or "") .. originLabel(origin) .. "\n" .. version,
                    pinned = backup.pinned == true,
                    tap = function() self:confirmRestore(account, backup.id, name and name .. "\n" .. label or label, origin) end,
                })
            end
        end
        if #lists.own + #lists.others == 0 then return message(t("restore.none")) end
        self:openSettings("restore", lists)
    end)
end

-- `origin` : voir `Identity.origin`.
function Elzevir:confirmRestore(account, id, label, origin)
    local code, document, headers = Dialog.busy(t("restore.loadingOne"), function()
        return callBackups(account, "GET", string.format("/%d", id))
    end)
    if code ~= 200 then return message(Net.explain(code, document, headers)) end
    local ok, plan = pcall(Backup.parse, document)
    if not ok or not plan then return message(t("restore.unreadable")) end

    local paragraphs = { t("restore.confirm", { backup = label }) }
    if not origin.own then
        table.insert(paragraphs, t(origin.identified and "restore.otherDevice" or "restore.unknownDevice",
            { name = origin.name }))
    end
    if not origin.same_model then table.insert(paragraphs, t("restore.displayKept")) end
    if document.koreader_version ~= require("version"):getCurrentRevision() then
        table.insert(paragraphs, t("restore.otherVersion"))
    end
    table.insert(paragraphs, t("restore.willRestart"))
    Dialog.confirm{
        title = t("restore.title"),
        text = table.concat(paragraphs, "\n\n"),
        ok = t("button.restore"),
        on_ok = function()
            UIManager:broadcastEvent(Event:new("FlushSettings"))
            local copied, folder = pcall(Backup.copyCurrent)
            if not copied or not folder then
                return message(t("restore.copyFailed"))
            end
            Window.closeAll()
            self.ui.menu:exitOrRestart(function()
                local applied, failed = pcall(Backup.apply, plan, self.state, not origin.same_model)
                if not applied then logger.warn("elzevir: restauration interrompue", failed) end
                -- Pas de texte traduit ici : la langue peut changer avec les réglages.
                self.state:saveSetting("restored", {
                    folder = folder,
                    failed = applied and failed or {},
                    interrupted = not applied or nil,
                })
                self.state:flush()
                if Device:canRestart() then UIManager:restartKOReader() else UIManager:quit() end
            end)
        end,
    }
end

-- Bilan, au premier démarrage qui suit une restauration.
function Elzevir:showRestored()
    local restored = self.state:readSetting("restored")
    if not restored then return end
    self.state:delSetting("restored")
    self.state:flush()
    local text = t("restore.done")
    if restored.interrupted then
        text = t("restore.interrupted")
    elseif #restored.failed > 0 then
        local files = {}
        for _i, name in ipairs(restored.failed) do
            table.insert(files, name == "menus" and t("restore.menuFiles") or name)
        end
        text = t("restore.incomplete", { files = table.concat(files, ", ") })
    end
    text = text .. "\n\n" .. t("restore.previousCopy", { folder = restored.folder })
    local progress = LuaSettings:open(DataStorage:getSettingsDir() .. "/kosync.lua"):readSetting("settings") or {}
    if self:canConfigure() and not (self:account() and progress.userkey) then
        self:offerSetup(text .. "\n\n" .. t("restore.passwordsMissing"))
    else
        message(text)
    end
end

--- Dossier des livres et inventaire

--- Dossier où « Synchroniser » range les livres ; nil s'il n'est pas choisi.
function Elzevir:syncFolder()
    if self.ui.opds then
        self.ui.opds:loadSettings()
        return self.ui.opds.opds_settings.sync_dir
    end
    local settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/opds.lua"):readSetting("settings")
    return settings and settings.sync_dir
end

function Elzevir:chooseFolder()
    local opds = self.ui.opds
    UIManager:show(PathChooser:new{
        select_directory = true,
        select_file = false,
        show_files = false,
        path = self:syncFolder(),
        onConfirm = function(path)
            opds.opds_settings.sync_dir = path
            opds.updated = true -- enregistré avec les autres réglages du plugin OPDS
            opds:onFlushSettings()
            Window.refresh()
        end,
    })
end

--- Après une synchronisation : rien n'est affiché, un échec va seulement dans crash.log.
function Elzevir:sendInventoryQuietly()
    local account = self:account()
    if not account then return end
    local identity = Identity.fields(self.state)
    Inventory.start(self:syncFolder(), account, identity, function(result)
        self:sendReading(account, identity, result)
        self:noteInventory(result)
        if result.code ~= 200 then
            logger.info("elzevir: inventaire non envoyé :", result.failure or result.code or "pas de réponse")
        end
    end)
end

-- Après un inventaire, sans rien afficher : le journal de lecture part, et ce qui vient du site est appliqué.
function Elzevir:sendReading(account, identity, sent)
    Reading.start(account, identity, sent, { corrections = self.state:nilOrTrue("sync_metadata"), site = Site.options(self.state) }, function(site)
        if Site.receive(self.state, account, site, self.ui) then Library.refresh() end
    end)
end

-- Garde les nombres d'un inventaire reçu, pour l'écran.
function Elzevir:noteInventory(result)
    local data = result.code == 200 and result.data
    if not data or not data.received then return end
    local absent = result.unknown_files and #Ignored.split(result.unknown_files, self.state)
    History.setInventory(self.state, { received = data.received, matched = data.matched, unknown = data.unknown }, absent)
    Window.refresh()
end

-- Avec un avancement qu'on peut interrompre. `callback` reçoit le compte et la réponse ; un échec est affiché.
function Elzevir:withInventory(callback)
    self:withAccount(function(account)
        local cancel
        local dialog = Dialog.show{ text = t("inventory.running"), dismissable = false, buttons = { { label = t("button.cancel"),
            callback = function() if cancel then cancel() end end } } }
        local identity = Identity.fields(self.state)
        cancel = Inventory.start(self:syncFolder(), account, identity, function(result)
            dialog:close()
            self:sendReading(account, identity, result)
            self:noteInventory(result)
            local code, data = result.code, result.data
            if result.failure == "folder" then
                message(t("inventory.noFolder"))
            elseif result.failure == "tooMany" then
                message(t("inventory.tooMany"))
            elseif code == 200 and data and data.received and data.matched and data.unknown then
                callback(account, result)
            else
                message(Net.explain(code, data, result.headers, "inventory.unsupported"))
            end
        end)
    end)
end

-- Lit les titres et les auteurs, avec un avancement qu'on peut interrompre. Un échec laisse les noms de fichier.
function Elzevir:withTitles(files, removed, callback) -- luacheck: ignore self
    if #files + #removed == 0 then return callback() end
    local cancel
    local dialog = Dialog.show{ text = t("import.reading"), dismissable = false, buttons = { { label = t("button.cancel"),
        callback = function() if cancel then cancel() end end } } }
    cancel = Task.run(function()
        local all = {}
        for _i, list in ipairs{ files, removed } do
            for _j, file in ipairs(list) do table.insert(all, file) end
        end
        return Titles.read(all)
    end, function(found)
        dialog:close()
        Titles.apply(files, found or {})
        Titles.apply(removed, found or {})
        callback()
    end)
end

--- Envoi des livres choisis parmi ceux que l'inventaire signale inconnus ou supprimés, puis nouvel inventaire.
function Elzevir:importBooks()
    self:withInventory(function(account, result)
        if not result.unknown_files then return message(t("import.unsupported")) end
        local files, removed = result.unknown_files, result.removed_files or {}
        self:withTitles(files, removed, function()
            self:openSettings("send", { files = files, removed = removed, checked = {}, on_send = function(list, force)
                Auto.yield()
                Import.send(list, account, function(report)
                    -- Serveur injoignable ou identifiants refusés : l'inventaire échouerait aussi.
                    local code = report.result and report.result.code
                    if not report.stopped or code and code ~= 401 then self:sendInventoryQuietly() end
                end, force)
            end })
        end)
    end)
end

--- Mise à jour du module

local UPDATE_PROBLEMS = {
    untrusted = "update.untrusted", host = "update.unexpectedAddress", proxy = "update.proxy",
    network = "update.unreachable", checksum = "update.damaged", package = "update.badPackage", write = "update.notWritten",
}

local function updateFailed(problem)
    problem = problem or {}
    logger.warn("elzevir: mise à jour refusée :", problem.kind, problem.status, problem.detail)
    local text
    if problem.status == 403 or problem.status == 429 then
        text = t("update.tooMany")
    elseif problem.status then
        text = t("update.refused", { status = problem.status })
    else
        text = t(UPDATE_PROBLEMS[problem.kind] or "update.failed")
    end
    message(text .. "\n\n" .. t("update.unchanged"))
end

-- Exécute `func` en arrière-plan. `callback` reçoit son résultat, sauf s'il porte un échec.
local function runUpdateStep(text, func, callback)
    local cancel
    local dialog = Dialog.show{ text = text, dismissable = false, buttons = { { label = t("button.cancel"),
        callback = function() if cancel then cancel() end end } } }
    cancel = Task.run(func, function(result)
        dialog:close()
        if not result or result.problem then return updateFailed(result and result.problem) end
        callback(result)
    end)
end

--- Module remplacé sur le disque, en attente d'un redémarrage ?
function Elzevir:isReplaced() -- luacheck: ignore self
    return replaced
end

function Elzevir:previousVersion()
    return Update.previousVersion(self.path)
end

--- Recherche une nouvelle version, à la demande.
function Elzevir:checkUpdate()
    local current = self.version
    Auto.yield()
    Connect.run(function()
        runUpdateStep(t("update.checking"), function() return Update.check(current) end, function(release)
            News.store(self.state, { release = release })
            Window.refresh()
        end)
    end)
end

--- À l'ouverture des réglages : versions du module et du serveur, une fois par jour, si le réseau est déjà là.
function Elzevir:lookForNews()
    if Task.isActive() or not require("ui/network/manager"):isConnected() then return end
    local job, account = News.due(self.state, self.version), self:account()
    if not job then return end
    Task.run(function() return News.run(job, account) end, function(result)
        News.store(self.state, result or { tried = os.time() })
        Window.refresh()
    end)
end

function Elzevir:installUpdate(version)
    local path, current = self.path, self.version
    local function install()
        runUpdateStep(t("update.downloading"), function() return Update.prepare(path, version, current) end, function()
            if not Update.install(path) then return updateFailed({ kind = "write" }) end
            replaced = true
            Notice.refresh()
            Window.refresh()
            Dialog.restart(t("update.done", { previous = current }), t("update.doneTitle", { version = version }))
        end)
    end
    Auto.yield()
    Connect.run(function()
        local account = self.state:nilOrTrue("update_backup") and self:account()
        if not account then return install() end
        local saved, failure = self:sendBackup(account)
        if saved then return install() end
        Dialog.confirm{ title = t("update.backupFailed"), text = failure .. "\n\n" .. t("update.installAnyway"), ok = t("button.update"),
            on_ok = install }
    end)
end

function Elzevir:rollBack(version)
    Dialog.confirm{
        title = t("rollback.title"),
        text = t("rollback.confirm", { version = version, current = self.version }),
        ok = t("button.replace"),
        on_ok = function()
            local done, reason = Update.restore(self.path)
            if not done then return updateFailed({ kind = reason and "package" or "write", detail = reason }) end
            replaced = true
            Notice.refresh()
            Window.refresh()
            Dialog.restart(t("rollback.done", { version = version }))
        end,
    }
end

return Elzevir
