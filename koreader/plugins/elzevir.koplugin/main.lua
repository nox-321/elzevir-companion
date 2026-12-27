--[[
Plugin Elzevir — installation : voir https://github.com/nox-321/elzevir-companion.

  · « Configurer Elzevir » : catalogue OPDS et synchronisation de la progression, en une seule
    fenêtre ;
  · « Synchroniser » : téléchargement des livres marqués, depuis le menu ou la barre de SimpleUI
    (`elzevirsync.lua`) ;
  · synchronisation automatique et silencieuse : à l'allumage, à l'extinction, toutes les x heures
    (`elzevirauto.lua`, `elzevirdownload.lua`, `elzevirwifi.lua`) ;
  · un livre corrigé puis renvoyé remplace l'ancien, sans doublon (`elzevirplace.lua`) ;
  · un CBZ dont le téléchargement a été coupé reprend où il en était (`elzevirpartial.lua`) ;
  · accusés de réception : un livre n'est démarqué dans Elzevir qu'une fois arrivé (`elzevirreceipt.lua`) ;
  · rafraîchissement de la bibliothèque de SimpleUI après un téléchargement (`elzevirlibrary.lua`) ;
  · fiche des bandes dessinées, lue dans leur `ComicInfo.xml` (`elzevircards.lua`, `elzevircomicinfo.lua`) ;
  · polices déposées dans Elzevir, installées dans KOReader après les livres (`elzevirfonts.lua`) ;
  · inventaire : les livres présents sur la liseuse, signalés à Elzevir après chaque
    synchronisation ou depuis le menu (`elzevirinventory.lua`) ;
  · surlignages, notes et temps de lecture, envoyés après l'inventaire (`elzevirreading.lua`, `elzevirhighlights.lua`,
    `elzevirstatistics.lua`) ;
  · envoi à Elzevir des livres absents de sa bibliothèque, choisis dans une liste (`elzevirimport.lua`,
    `elzevirupload.lua`) ;
  · barres d'état en lecture, en haut et en bas (`elzevirbars.lua`, `elzevirbaritems.lua`, `elzevirbarsmenu.lua`) ;
  · mode simple : des menus courts, les mêmes dans la bibliothèque et en lecture
    (`elzevirmenu.lua`) ;
  · sauvegarde et restauration des réglages sur Elzevir (`elzevirbackup.lua`, et la liste de ce
    qui peut voyager dans `elzevirsettings.lua`) ;
  · identifiant et nom de la liseuse, joints aux sauvegardes et à l'inventaire (`elzevirdevice.lua`) ;
  · mise à jour du module depuis GitHub, à la demande, et retour à la version précédente
    (`elzevirupdate.lua`, `elzevirhttps.lua`) ;
  · textes dans la langue de KOReader (`elzevirlang.lua`, un fichier par langue dans `elzevirlocales`).

La synchronisation et la barre du haut étaient des patchs utilisateur ; `elzevirpatches.lua` repère
ceux qui restent et propose de les retirer.

COMMENT ÇA MARCHE — CONFIGURATION
  · Connexion à Elzevir (session à cookie), confirmation, écriture du catalogue, génération
    de la clé de synchronisation, écriture des réglages de progression, déconnexion.
    Rien n'est écrit sur la liseuse avant la confirmation.
  · Les réglages passent par les objets déjà chargés par les plugins : `ui.opds` pour l'OPDS,
    et `settings_obj`, partagé par la classe, pour kosync (qui n'a pas d'instance hors
    lecture). Un enregistrement ultérieur de KOReader ne peut donc pas les écraser.
  · Le catalogue est écrit avant la génération de la clé : si l'écriture échoue, la clé des
    autres liseuses reste valable.

COMMENT ÇA MARCHE — SAUVEGARDE
  · L'adresse et les identifiants sont ceux du catalogue OPDS d'Elzevir.
  · La restauration copie d'abord les réglages actuels, puis écrit après la fermeture de l'écran,
    juste avant le redémarrage : KOReader et SimpleUI enregistrent encore en se fermant.

LIMITES CONNUES
  · Le mot de passe est enregistré en clair dans `settings/opds.lua`, comme à la saisie
    manuelle, donc aussi dans la sauvegarde `opds.lua.avant-elzevir` si le catalogue y
    figurait déjà.
  · KOReader ne vérifie pas les certificats HTTPS (réglage par défaut de LuaSec) ; ce plugin
    n'y change rien, sauf pour sa propre mise à jour (`elzevirhttps.lua`). Sauvegarder et restaurer de préférence sur un réseau de confiance.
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

local ButtonDialog = need("ui/widget/buttondialog", "new")
local ConfirmBox = need("ui/widget/confirmbox", "new")
local DataStorage = need("datastorage", "getSettingsDir")
local Device = need("device", "hasSeamlessWifiToggle", "canRestart")
local Event = need("ui/event", "new")
local InputDialog = need("ui/widget/inputdialog", "new")
local InfoMessage = need("ui/widget/infomessage", "new")
local LuaSettings = need("luasettings", "open", "flush")
local Menu = need("ui/widget/menu", "new")
local MultiInputDialog = need("ui/widget/multiinputdialog", "new", "getFields", "onSwitchFocus")
need("ui/network/manager", "runWhenConnected", "isConnected")
local PluginLoader = need("pluginloader")
local Trapper = need("ui/trapper", "wrap", "confirm")
local UIManager = need("ui/uimanager", "show", "close", "forceRePaint", "nextTick", "broadcastEvent",
    "restartKOReader", "askForRestart", "quit")
local WidgetContainer = need("ui/widget/container/widgetcontainer", "extend")
local dump = need("dump")
local filemanagerutil = need("apps/filemanager/filemanagerutil", "getHomeFolder")
local json = need("json")
local lfs = need("libs/libkoreader-lfs", "attributes")
local sha2 = need("ffi/sha2", "md5")
local util = need("util", "trim", "writeToFile")

local Lang = need("elzevirlang", "t")
local Connect = need("elzevirconnect", "run")
local Net = need("elzevirnet", "request", "explain", "retryMinutes")
local SimpleMenu = need("elzevirmenu", "capture", "enable")
local Backup = need("elzevirbackup", "create", "apply")
local Identity = need("elzevirdevice", "fields", "send")
local Inventory = need("elzevirinventory", "start")
local Import = need("elzevirimport", "choose", "send")
local Patches = need("elzevirpatches", "list", "isRunning", "retire")
local Library = need("elzevirlibrary", "install", "refresh", "updateCards")
local Sync = need("elzevirsync", "execute", "registerBeforePlugins")
local Task = need("elzevirtask", "run")
local Auto = need("elzevirauto", "attach", "change", "yield")
need("elzevirdownload", "run", "fetch")
need("elzevirformats", "of")
need("elzevircomicinfo", "read", "parse")
need("elzevircards", "update", "forget")
need("elzevirreceipt", "add", "send")
need("elzevirpartial", "new", "watch", "prune")
need("elzevirhighlights", "changed", "encode")
need("elzevirstatistics", "changed", "encode")
local Reading = need("elzevirreading", "start", "cancel")
need("elzevirplace", "new", "put", "isOpen")
local Fonts = need("elzevirfonts", "start", "register", "replaceGone")
local BarItems = need("elzevirbaritems", "text", "share", "fit", "forgetWifi")
local Bars = need("elzevirbars", "new", "attach", "prepare", "start", "refresh", "detach", "onGesture")
local BarsMenu = need("elzevirbarsmenu", "build", "registerAction")
local Update = need("elzevirupdate", "check", "prepare", "install", "previousVersion", "restore", "cleanUp")

if missing then
    logger.warn("elzevir: API de KOReader absente, configuration non proposée :", missing)
    return { disabled = true }
end

local t = Lang.t

Sync.registerBeforePlugins()

local CATALOG_TITLE = "Elzevir"
local CATALOG_PATH = "/opds/recent"
local BACKUPS_PATH = "/device/backups"
local BACKUP_SUFFIX = ".avant-elzevir"
local CHECKSUM_BINARY = 0 -- CHECKSUM_METHOD.BINARY, local au plugin kosync
local STARTUP_DELAY_S = 1 -- l'accueil de SimpleUI s'ouvre juste après le démarrage et couvrirait la question
local MAX_LISTED = 12     -- au-delà, la question déborderait de l'écran

local function message(text)
    UIManager:show(InfoMessage:new{ text = text })
end

-- « 23 déc. 14:10 », à l'heure de la liseuse.
local function formatDate(timestamp, with_year)
    local date = os.date("*t", timestamp)
    return t(with_year and "date.full" or "date.dayTime", {
        day = date.day,
        month = t("date.month" .. date.month),
        year = date.year,
        time = string.format("%02d:%02d", date.hour, date.min),
    })
end

-- Affiche `text` pendant l'exécution (bloquante) de `func`.
local function busy(text, func)
    local info = InfoMessage:new{ text = text, dismissable = false }
    UIManager:show(info)
    UIManager:forceRePaint()
    local ok, a, b, c = pcall(func)
    UIManager:close(info)
    if not ok then error(a, 0) end
    return a, b, c
end

--- Adresse et réseau

-- Adresse sans barre finale, `https://` par défaut ; nil si elle est inutilisable.
local function normalizeAddress(input)
    local address = util.trim(input)
    if not address:find("://", 1, true) then address = "https://" .. address end
    local scheme, rest = address:match("^(%a+)://(.-)/*$")
    scheme = scheme and scheme:lower()
    if scheme ~= "http" and scheme ~= "https" or rest == "" or rest:find("[%s@?#]") or rest:find("^/") then
        return nil
    end
    return scheme .. "://" .. rest
end

-- Forme comparable d'une adresse : ni protocole, ni barre finale, ni casse.
local function addressKey(address)
    return ((address or ""):gsub("^%a+://", ""):gsub("/+$", ""):lower())
end

local function post(url, payload, cookie)
    return Net.request("POST", url, payload and json.encode(payload) or "", { Cookie = cookie })
end

-- Renvoie la session, ou nil et le message à afficher.
local function login(address, username, password)
    local code, data, headers = post(address .. "/api/auth/login", { username = username, password = password })
    if not code then
        return nil, t("login.unreachable")
    end
    local from_elzevir = data and type(data.error) == "string"
    if code == 401 and from_elzevir then
        return nil, t("login.refused")
    elseif code == 429 and from_elzevir then
        return nil, t("login.tooMany", { minutes = Net.retryMinutes(headers) })
    elseif code >= 500 and from_elzevir or code >= 502 and code <= 504 then
        return nil, t("login.serverError", { status = code })
    end
    local cookie = (headers["set-cookie"] or ""):match("elzevir_session=[^;,%s]+")
    if code ~= 200 or not cookie or not data or type(data.username) ~= "string" then
        return nil, t("login.notElzevir")
    end
    return { cookie = cookie, username = data.username }
end

--- Réglages

local function serialize(data)
    return dump(data, nil, true)
end

-- Le fichier contient-il exactement ces données ?
local function isSaved(file, data)
    local ok, saved = pcall(dofile, file)
    return ok and type(saved) == "table" and serialize(saved) == serialize(data)
end

-- `LuaSettings:flush` ne signale pas une écriture impossible : relire le fichier.
local function flush(settings)
    settings:flush()
    return isSaved(settings.file, settings.data)
end

-- Catalogue Elzevir déjà présent : même adresse, sinon même chemin sous le titre « Elzevir ».
local function findCatalog(servers, url)
    for _i, server in ipairs(servers) do
        if addressKey(server.url) == addressKey(url) then return server end
    end
    for _i, server in ipairs(servers) do
        if server.title == CATALOG_TITLE and addressKey(server.url):sub(-#CATALOG_PATH) == CATALOG_PATH then
            return server
        end
    end
end

-- Copie des réglages OPDS avant leur première modification. Elle part des données en mémoire,
-- qui peuvent être plus récentes que le fichier.
local function backupCatalogs(opds)
    local file = opds.settings_file .. BACKUP_SUFFIX
    if lfs.attributes(file, "mode") then return true end
    return util.writeToFile(serialize(opds.settings.data), file, true, true) and isSaved(file, opds.settings.data)
end

-- Écrit le catalogue et le dossier de synchronisation ; renvoie false si l'écriture échoue.
local function saveCatalog(opds, current, account, delete_others)
    local entry = {}
    for k, v in pairs(current or { title = CATALOG_TITLE }) do entry[k] = v end
    entry.url = account.address .. CATALOG_PATH
    entry.username = account.username
    entry.password = account.password
    entry.sync = true

    -- Nouvelle table : sur une liseuse vierge, `servers` est la liste par défaut du plugin.
    local servers = {}
    for _i, server in ipairs(opds.servers) do
        if server == current then
            table.insert(servers, entry)
        elseif not delete_others then
            table.insert(servers, server)
        end
    end
    if not current then table.insert(servers, entry) end

    local old_servers, old_dir = opds.servers, opds.opds_settings.sync_dir
    opds.servers = servers
    opds.settings:saveSetting("servers", servers)
    opds.opds_settings.sync_dir = old_dir or filemanagerutil.getHomeFolder()
    -- Les téléchargements en attente portent les anciens identifiants ; la synchro les relistera.
    if current then
        for i = #opds.pending_syncs, 1, -1 do
            if opds.pending_syncs[i].catalog == current.url then table.remove(opds.pending_syncs, i) end
        end
    end

    if flush(opds.settings) then
        opds.updated = nil
        return true
    end
    opds.servers = old_servers
    opds.settings:saveSetting("servers", old_servers)
    opds.opds_settings.sync_dir = old_dir
    opds.updated = true -- KOReader réécrira la liste d'origine dès que possible
    return false
end

-- Écrit les réglages de progression ; renvoie false si l'écriture échoue.
local function saveProgress(kosync_class, kosync, account, sync_key)
    if not kosync_class.settings_obj then
        kosync_class.settings_obj = LuaSettings:open(kosync_class.settings_file)
    end
    local settings = kosync_class.settings_obj:readSetting("settings", kosync_class.default_settings)
    if addressKey(settings.custom_server) ~= addressKey(account.address) or settings.username ~= account.username then
        -- Comme à la déconnexion de kosync : la file d'attente appartient à l'ancien compte.
        require("KOSyncQueue"):clear()
    end
    settings.custom_server = account.address
    settings.username = account.username
    settings.userkey = sha2.md5(sync_key)
    settings.checksum_method = CHECKSUM_BINARY
    settings.auto_sync = true
    local saved = flush(kosync_class.settings_obj)

    if kosync then -- livre ouvert
        kosync:registerEvents()
        -- Sans cette lecture, la fermeture du livre écraserait une progression plus récente.
        kosync:getProgress(false, false)
    end
    return saved
end

--- Plugin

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
    BarsMenu.registerAction()

    Auto.attach(self)
    self.ui.menu:registerToMainMenu(self)
    if not offered_retirement and self.state:hasNot("keep_patches") and #Patches.list() > 0 then
        offered_retirement = true
        UIManager:scheduleIn(STARTUP_DELAY_S, function() self:offerRetirement() end)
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
end

function Elzevir:onSuspend()
    Auto.onSuspend()
    if self.bars then self.bars:suspend() end
end

function Elzevir:onResume()
    Auto.onResume()
    if self.bars then self.bars:resume() end
end

function Elzevir:onCloseDocument()
    if self.bars then self.bars:detach() end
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

function Elzevir:addToMainMenu(menu_items)
    local previous = Update.previousVersion(self.path)
    -- La barre du haut attend que l'ancien patch cesse d'agir.
    local function onOldPatch()
        if #Patches.list("topbar") > 0 then self:offerRetirement() else message(t("bars.afterRestart")) end
    end
    local entries = {
        elzevir_sync_menu = {
            text = t("menu.syncMenu"),
            sub_item_table = {
                { text = t("menu.sync"), callback = function() self:synchronize() end },
                { text = t("menu.inventory"), callback = function() self:sendInventory() end },
                { text = t("menu.import"), callback = function() self:importBooks() end, separator = true },
                { text = t("menu.autoSync"), callback = function() self:configureSync() end },
                {
                    text = t("menu.syncFonts"),
                    checked_func = function() return self.state:nilOrTrue("sync_fonts") end,
                    keep_menu_open = true,
                    callback = function()
                        self.state:flipNilOrTrue("sync_fonts")
                        self.state:flush()
                    end,
                },
            },
        },
        elzevir_setup = self.can_configure and self.ui.opds and {
            text = t("menu.setup"),
            callback = function() self:showWindow() end,
        } or nil,
        elzevir_name = {
            text_func = function() return t("menu.name", { name = Identity.name(self.state) }) end,
            callback = function() self:rename() end,
        },
        elzevir_topbar = BarsMenu.build(self.state, self.bars, "top", onOldPatch),
        elzevir_bottombar = BarsMenu.build(self.state, self.bars, "bottom", onOldPatch),
        elzevir_old_patches = #Patches.list() > 0 and {
            text = t("menu.oldPatches"),
            enabled_func = function() return #Patches.list() > 0 end,
            callback = function() self:offerRetirement() end,
        } or nil,
        elzevir_backup_menu = {
            text = t("menu.backupMenu"),
            sub_item_table = {
                { text = t("menu.backup"), callback = function() self:backup() end },
                { text = t("menu.restore"), callback = function() self:chooseBackup() end, separator = true },
                {
                    text_func = function()
                        local date = self.state:readSetting("last_backup")
                        return date and t("menu.lastBackup", { date = formatDate(date) }) or t("menu.lastBackupNever")
                    end,
                    keep_menu_open = true,
                    callback = function() end,
                },
            },
        },
        elzevir_update = {
            text = t("menu.update", { version = self.version }),
            callback = function() self:update() end,
        },
        elzevir_rollback = previous and {
            text = t("menu.rollback", { version = previous }),
            callback = function() self:rollBack(previous) end,
        } or nil,
        elzevir_full_menus = {
            text = t("menu.fullMenus"),
            keep_menu_open = true,
            callback = function() self:setSimpleMode(false) end,
        },
        elzevir_library = self.ui.document and {
            text = t("menu.library"),
            callback = function()
                UIManager:nextTick(function() self.ui:handleEvent(Event:new("Home")) end)
            end,
        } or nil,
    }

    if SimpleMenu.isEnabled() then
        for id, entry in pairs(entries) do menu_items[id] = entry end
        SimpleMenu.capture(self.ui.document and "reader" or "filemanager", menu_items, self.path)
        return
    end

    local sub_items = {}
    for _i, id in ipairs{ "elzevir_sync_menu", "elzevir_setup", "elzevir_name", "elzevir_topbar", "elzevir_bottombar", "elzevir_backup_menu", "elzevir_old_patches",
            "elzevir_update", "elzevir_rollback" } do
        if entries[id] then table.insert(sub_items, entries[id]) end
    end
    sub_items[#sub_items].separator = true
    table.insert(sub_items, {
        text = t("menu.simpleMode"),
        keep_menu_open = true,
        callback = function() self:setSimpleMode(true) end,
    })
    menu_items.elzevir = { text = "Elzevir", sorting_hint = "tools", sub_item_table = sub_items }
end

function Elzevir:synchronize()
    Sync.execute()
end

-- Après une synchronisation manuelle : ne parle que s'il y a du nouveau.
function Elzevir:syncFonts()
    local account = self:account()
    if not account or not self.state:nilOrTrue("sync_fonts") then return end
    Fonts.start(account, function(result)
        local live, lines = Fonts.register(result.added), {}
        if #result.added > 0 then
            table.insert(lines, t("fonts.added", { count = #result.added }) .. (live and "\n" .. t("fonts.whereAdded") or ""))
        end
        if result.removed > 0 then table.insert(lines, t("fonts.removed", { count = result.removed })) end
        if #result.refused > 0 then table.insert(lines, t("fonts.refused", { names = table.concat(result.refused, ", ") })) end
        if result.failed > 0 then table.insert(lines, t("fonts.failed", { count = result.failed })) end
        if #lines == 0 then return end
        if live and result.removed == 0 then return message(table.concat(lines, "\n\n")) end
        table.insert(lines, t("fonts.restart"))
        UIManager:askForRestart(table.concat(lines, "\n\n"))
    end)
end

--- Fenêtre « Configurer la synchronisation »

local AUTO_RESULTS = {
    done = "auto.done", noNetwork = "auto.noNetwork", wifiOff = "auto.wifiOff", unreachable = "auto.unreachable",
    refused = "auto.refused", incomplete = "auto.incomplete", interrupted = "auto.interrupted", timeout = "auto.timeout",
    notConfigured = "auto.notConfigured", noFolder = "auto.noFolder", crashed = "auto.crashed",
}

local function autoSummary()
    local last, lines = Auto.last(), {}
    if not last then
        lines[1] = t("auto.never")
    else
        local result = last.result and t(AUTO_RESULTS[last.result] or "auto.crashed") or t("auto.running")
        lines[1] = t("auto.last", { date = formatDate(last.time), result = result })
        if (last.books or 0) > 0 then table.insert(lines, t("auto.books", { count = last.books })) end
        if (last.left or 0) > 0 then table.insert(lines, t("auto.left", { count = last.left })) end
        if last.wifi_on then table.insert(lines, t("auto.wifiLeftOn")) end
    end
    return table.concat(lines, "\n")
end

local function hoursLabel(hours)
    return hours == 0 and t("auto.everyNever") or t("auto.everyHours", { hours = hours })
end

function Elzevir:configureSync()
    local settings = Auto.settings()
    local dialog
    -- Une nouvelle fenêtre à chaque changement : elle est ainsi rafraîchie en entier.
    local function change(name, value)
        Auto.change(name, value)
        UIManager:close(dialog)
        self:configureSync()
    end
    local function toggle(name, label)
        return { {
            text = (settings[name] and "☑  " or "☐  ") .. t(label),
            align = "left",
            callback = function() change(name, not settings[name]) end,
        } }
    end
    local buttons = {
        toggle("start", "auto.start"),
        toggle("stop", "auto.stop"),
        { {
            text = t("auto.every", { interval = hoursLabel(settings.hours or 0) }),
            align = "left",
            callback = function() self:chooseInterval(settings.hours or 0, function(hours) change("hours", hours) end) end,
        } },
        { { text = t("button.close"), callback = function() UIManager:close(dialog) end } },
    }
    dialog = ButtonDialog:new{
        title = t("menu.autoSync") .. "\n\n" .. t("auto.help") .. "\n\n" .. autoSummary(),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function Elzevir:chooseInterval(current, callback)
    local dialog
    local buttons = {}
    for _i, hours in ipairs(Auto.HOURS) do
        table.insert(buttons, { {
            text = (hours == current and "◉  " or "○  ") .. hoursLabel(hours),
            align = "left",
            callback = function()
                UIManager:close(dialog)
                callback(hours)
            end,
        } })
    end
    dialog = ButtonDialog:new{ title = t("auto.chooseInterval"), buttons = buttons }
    UIManager:show(dialog)
end

-- Geste « Rafraîchir la bibliothèque ».
function Elzevir:onElzevirRefreshLibrary()
    Library.refresh()
    return true
end

-- Un refus n'est pas redemandé : l'entrée du menu Elzevir reste.
function Elzevir:offerRetirement()
    local names = Patches.list()
    if #names == 0 then return end
    UIManager:show(ConfirmBox:new{
        text = t("patches.confirm", { patches = "• " .. table.concat(names, "\n• ") }),
        dismissable = false, -- un appui à côté vaudrait un refus définitif
        cancel_text = t("button.keep"),
        cancel_callback = function()
            self.state:makeTrue("keep_patches")
            self.state:flush()
        end,
        ok_text = t("button.remove"),
        ok_callback = function()
            if Patches.retire() then
                UIManager:askForRestart(t("patches.removed"))
            else
                message(t("patches.failed"))
            end
        end,
    })
end

function Elzevir:setSimpleMode(enabled)
    UIManager:show(ConfirmBox:new{
        text = t(enabled and "simpleMode.confirmOn" or "simpleMode.confirmOff"),
        cancel_text = t("button.cancel"),
        ok_text = t(enabled and "button.activate" or "button.show"),
        ok_callback = function()
            local ok
            if enabled then ok = SimpleMenu.enable() else ok = SimpleMenu.disable() end
            if ok then
                UIManager:askForRestart(t("simpleMode.changed"))
            else
                message(t("simpleMode.failed"))
            end
        end,
    })
end

--- Nom de la liseuse

-- Nom prêt à enregistrer ; nil, après un message, s'il est trop long.
local function readName(input)
    local name = Identity.cleanName(input)
    if not name then message(t("name.tooLong", { max = Identity.MAX_NAME })) end
    return name
end

function Elzevir:rename()
    local dialog
    local function submit()
        local name = readName(dialog:getInputText())
        if not name then return end
        if not Identity.setName(self.state, name) then return message(t("name.failed")) end
        UIManager:close(dialog)
        message(t("name.done", { name = name }))
    end
    dialog = InputDialog:new{
        title = t("name.title"),
        description = t("name.description", { max = Identity.MAX_NAME }),
        input = Identity.name(self.state),
        input_hint = Identity.model(),
        enter_callback = submit,
        buttons = {
            {
                { text = t("button.cancel"), id = "close", callback = function() UIManager:close(dialog) end },
                { text = t("button.save"), callback = submit },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

--- Sauvegarde et restauration

-- Compte Elzevir enregistré pour le catalogue OPDS ; nil s'il n'y en a pas.
function Elzevir:account()
    local servers
    if self.ui.opds then
        self.ui.opds:loadSettings()
        servers = self.ui.opds.servers
    else
        servers = LuaSettings:open(DataStorage:getSettingsDir() .. "/opds.lua"):readSetting("servers")
    end
    local found
    for _i, server in ipairs(servers or {}) do
        local address = type(server.url) == "string" and server.url:match("^(https?://.+)" .. CATALOG_PATH .. "/*$")
        if address and (server.username or "") ~= "" and (server.password or "") ~= ""
                and (not found or server.title == CATALOG_TITLE) then
            found = { address = address, username = server.username, password = server.password, server = server }
        end
    end
    return found
end

-- Appelle `callback` avec le compte, une fois connecté ; sinon propose de configurer.
function Elzevir:withAccount(callback)
    Auto.yield()
    local account = self:account()
    if account then
        Connect.run(function() callback(account) end)
    elseif self.can_configure and self.ui.opds then
        self:offerSetup(t("account.notConfigured"))
    else
        message(t("account.noCatalog"))
    end
end

function Elzevir:offerSetup(text)
    UIManager:show(ConfirmBox:new{
        text = text,
        cancel_text = t("button.close"),
        ok_text = t("menu.setup"),
        ok_callback = function() self:showWindow() end,
    })
end

local function callBackups(account, method, path, body)
    return Net.request(method, account.address .. BACKUPS_PATH .. path, body,
        { Authorization = Net.basicAuth(account.username, account.password) })
end

function Elzevir:backup()
    self:withAccount(function(account)
        UIManager:broadcastEvent(Event:new("FlushSettings"))
        local code, data, headers, refused
        local ok, failure = pcall(busy, t("backup.running"), function()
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
            failure = t("backup.failed")
        elseif not failure and (code ~= 201 or not data) then
            failure = Net.explain(code, data, headers)
        end
        if failure then return message(failure) end
        self.state:saveSetting("last_backup", tonumber(data.created_at) or os.time())
        self.state:flush()
        message(t("backup.done") .. (refused > 0 and "\n\n" .. t("backup.skipped", { count = refused }) or ""))
    end)
end

-- « Salon (InkPad 4) », « InkPad 4 (non identifiée) ».
local function originLabel(origin)
    local detail = not origin.identified and t("restore.unidentified") or origin.model
    return detail and origin.name .. " (" .. detail .. ")" or origin.name
end

function Elzevir:chooseBackup()
    self:withAccount(function(account)
        local code, data, headers = busy(t("restore.loadingList"), function()
            return callBackups(account, "GET", "")
        end)
        if code ~= 200 or not data then return message(Net.explain(code, data, headers)) end
        local own_id = Identity.id(self.state)
        local own, others, menu = {}, {}, nil
        for _i, backup in ipairs(data) do
            if type(backup) == "table" and type(backup.id) == "number" and type(backup.created_at) == "number" then
                local origin = Identity.origin(backup, own_id)
                local label = formatDate(backup.created_at, true) .. " — " .. originLabel(origin)
                table.insert(origin.own and own or others, {
                    text = label,
                    mandatory = tostring(backup.koreader_version):sub(1, 40),
                    callback = function()
                        self:confirmRestore(account, backup.id, label, origin, function() UIManager:close(menu) end)
                    end,
                })
            end
        end
        if #own + #others == 0 then return message(t("restore.none")) end
        local items = {}
        for _i, section in ipairs{ { "restore.own", own }, { "restore.others", others } } do
            if #section[2] > 0 then
                table.insert(items, { text = t(section[1]), bold = true, select_enabled = false })
                for _j, item in ipairs(section[2]) do table.insert(items, item) end
            end
        end
        menu = Menu:new{
            title = t("menu.restore"),
            item_table = items,
            is_popout = false,
            is_borderless = true,
            covers_fullscreen = true,
            close_callback = function() UIManager:close(menu) end,
        }
        UIManager:show(menu)
    end)
end

-- `origin` : voir `Identity.origin`.
function Elzevir:confirmRestore(account, id, label, origin, close_list)
    local code, document, headers = busy(t("restore.loadingOne"), function()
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
    UIManager:show(ConfirmBox:new{
        text = table.concat(paragraphs, "\n\n"),
        cancel_text = t("button.cancel"),
        ok_text = t("button.restore"),
        ok_callback = function()
            UIManager:broadcastEvent(Event:new("FlushSettings"))
            local copied, folder = pcall(Backup.copyCurrent)
            if not copied or not folder then
                return message(t("restore.copyFailed"))
            end
            close_list()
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
    })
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
    if self.can_configure and self.ui.opds and not (self:account() and progress.userkey) then
        self:offerSetup(text .. "\n\n" .. t("restore.passwordsMissing"))
    else
        message(text)
    end
end

--- Inventaire

-- Dossier où « Synchroniser » range les livres ; nil s'il n'est pas choisi.
function Elzevir:syncFolder()
    if self.ui.opds then
        self.ui.opds:loadSettings()
        return self.ui.opds.opds_settings.sync_dir
    end
    local settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/opds.lua"):readSetting("settings")
    return settings and settings.sync_dir
end

--- Après une synchronisation : rien n'est affiché, un échec va seulement dans crash.log.
function Elzevir:sendInventoryQuietly()
    local account = self:account()
    if not account then return end
    local identity = Identity.fields(self.state)
    Inventory.start(self:syncFolder(), account, identity, function(result)
        Reading.start(account, identity, result)
        if result.code ~= 200 then
            logger.info("elzevir: inventaire non envoyé :", result.failure or result.code or "pas de réponse")
        end
    end)
end

-- Depuis le menu : un appui annule, un échec est affiché. `callback` reçoit le compte et la réponse.
function Elzevir:withInventory(callback)
    self:withAccount(function(account)
        local cancel
        local info = InfoMessage:new{
            text = t("inventory.running"),
            dismiss_callback = function()
                if not cancel then return end
                cancel()
                cancel = nil
                UIManager:nextTick(function() message(t("inventory.cancelled")) end)
            end,
        }
        UIManager:show(info)
        UIManager:forceRePaint()
        local identity = Identity.fields(self.state)
        cancel = Inventory.start(self:syncFolder(), account, identity, function(result)
            cancel = nil
            Reading.start(account, identity, result)
            UIManager:close(info)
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

function Elzevir:sendInventory()
    self:withInventory(function(_account, result)
        local data = result.data
        message(t("inventory.done", { received = data.received, matched = data.matched, unknown = data.unknown }))
    end)
end

--- Envoi des livres choisis parmi ceux que l'inventaire signale inconnus ou supprimés, puis nouvel inventaire.
function Elzevir:importBooks()
    self:withInventory(function(account, result)
        if not result.unknown_files then return message(t("import.unsupported")) end
        Import.choose(result.unknown_files, result.removed_files or {}, self.state, function(files, force)
            Auto.yield()
            Import.send(files, account, function(report)
                -- Serveur injoignable ou identifiants refusés : l'inventaire échouerait aussi.
                local code = report.result and report.result.code
                if not report.stopped or code and code ~= 401 then self:sendInventoryQuietly() end
            end, force)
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

-- Exécute `func` en arrière-plan ; un appui annule. `callback` reçoit son résultat, sauf s'il porte un échec.
local function runUpdateStep(text, func, callback)
    local cancel
    local info = InfoMessage:new{
        text = text,
        dismiss_callback = function()
            if not cancel then return end
            cancel()
            cancel = nil
            UIManager:nextTick(function() message(t("update.cancelled")) end)
        end,
    }
    UIManager:show(info)
    UIManager:forceRePaint()
    cancel = Task.run(func, function(result)
        cancel = nil
        UIManager:close(info)
        if not result or result.problem then return updateFailed(result and result.problem) end
        callback(result)
    end)
end

function Elzevir:update()
    if replaced then return UIManager:askForRestart(t("update.restartFirst")) end
    local path, current = self.path, self.version
    Auto.yield()
    Connect.run(function()
        runUpdateStep(t("update.checking"), function() return Update.check(current) end, function(release)
            if not Update.isNewer(release.version, current) then
                return message(t("update.upToDate", { version = current }))
            end
            local text = t("update.available", { version = release.version, current = current })
            if release.notes ~= "" then text = text .. "\n\n" .. release.notes end
            UIManager:show(ConfirmBox:new{
                text = text,
                cancel_text = t("button.cancel"),
                ok_text = t("button.update"),
                ok_callback = function() self:installUpdate(path, release.version, current) end,
            })
        end)
    end)
end

function Elzevir:installUpdate(path, version, current)
    runUpdateStep(t("update.downloading"), function() return Update.prepare(path, version, current) end, function()
        if not Update.install(path) then return updateFailed({ kind = "write" }) end
        replaced = true
        UIManager:askForRestart(t("update.done", { version = version, previous = current }))
    end)
end

function Elzevir:rollBack(version)
    if replaced then return UIManager:askForRestart(t("update.restartFirst")) end
    UIManager:show(ConfirmBox:new{
        text = t("rollback.confirm", { version = version, current = self.version }),
        cancel_text = t("button.cancel"),
        ok_text = t("button.replace"),
        ok_callback = function()
            local done, reason = Update.restore(self.path)
            if not done then return updateFailed({ kind = reason and "package" or "write", detail = reason }) end
            replaced = true
            UIManager:askForRestart(t("rollback.done", { version = version }))
        end,
    })
end

--- Configuration

-- Étapes 3 à 9 de la spec. Renvoie les lignes du bilan et vrai si tout a réussi ; rien en cas
-- de renoncement.
function Elzevir:apply(account, session)
    if not Trapper:confirm(t("setup.confirmKey"), t("button.cancel"), t("button.continue")) then
        return
    end

    local opds = self.ui.opds
    opds:loadSettings()
    local current = findCatalog(opds.servers, account.address .. CATALOG_PATH)
    local others = {}
    for _i, server in ipairs(opds.servers) do
        if server ~= current then table.insert(others, "• " .. (server.title or server.url or "?")) end
    end
    local delete_others = false
    if #others > 0 then
        local list = table.concat(others, "\n", 1, math.min(#others, MAX_LISTED))
        if #others > MAX_LISTED then list = list .. "\n" .. t("list.more", { count = #others - MAX_LISTED }) end
        delete_others = Trapper:confirm(t("setup.confirmOthers", { catalogs = list }), t("button.keep"), t("button.delete"))
    end

    if not backupCatalogs(opds) then
        return { t("setup.catalogsBackupFailed") }
    end
    if not saveCatalog(opds, current, account, delete_others) then
        return { t("setup.catalogFailed"), t("setup.keyUnchanged") }
    end
    local lines = { t(current and "setup.catalogUpdated" or "setup.catalogAdded", { title = CATALOG_TITLE }) }
    local named = Identity.setName(self.state, account.device_name)
    table.insert(lines, named and t("setup.name", { name = account.device_name }) or t("name.failed"))
    if delete_others then
        table.insert(lines, t("setup.othersDeleted", { count = #others }))
    end
    local dir = opds.opds_settings.sync_dir
    local found = lfs.attributes(dir, "mode") == "directory"
    table.insert(lines, t(found and "setup.syncFolder" or "setup.syncFolderMissing", { folder = dir }))

    local code, data = busy(t("setup.generatingKey"), function()
        return post(account.address .. "/api/auth/sync-key", { password = account.password }, session.cookie)
    end)
    local sync_key = code == 200 and data and data.sync_key
    if type(sync_key) ~= "string" or sync_key == "" then
        table.insert(lines, code and t("setup.keyRefused", { status = code }) or t("setup.keyLost"))
        return lines
    end

    if Device:hasSeamlessWifiToggle() and G_reader_settings:readSetting("wifi_enable_action") ~= "turn_on" then
        G_reader_settings:saveSetting("wifi_enable_action", "turn_on")
        G_reader_settings:flush()
        table.insert(lines, t("setup.wifiAction"))
    end
    if not saveProgress(self.kosync_class, self.ui.kosync, account, sync_key) then
        table.insert(lines, t("setup.progressFailed"))
        return lines
    end
    table.insert(lines, t("setup.progressDone"))
    return lines, true
end

-- Étapes 2 à 11, dans une coroutine de Trapper. `close_window` ferme la fenêtre de saisie, qui
-- reste ouverte tant que tout n'a pas réussi.
function Elzevir:configure(account, close_window)
    local session, failure = busy(t("login.running"), function()
        return login(account.address, account.username, account.password)
    end)
    if not session then
        message(failure)
        return
    end
    account.username = session.username -- casse enregistrée par Elzevir

    local ok, lines, complete = pcall(self.apply, self, account, session)
    local logout_ok, logout_code = pcall(busy, t("login.closing"), function()
        return post(account.address .. "/api/auth/logout", nil, session.cookie)
    end)
    if not ok then
        logger.warn("elzevir: configuration interrompue", lines)
        message(t("setup.interrupted"))
        return
    end
    if not lines then return end
    if not logout_ok or logout_code ~= 204 then
        table.insert(lines, t("setup.sessionLeftOpen"))
    end
    if complete then close_window() end
    message(t(complete and "setup.done" or "setup.incomplete") .. "\n\n" .. table.concat(lines, "\n\n"))
end

function Elzevir:showWindow()
    local dialog
    local attempt -- demande en cours ; fermer la fenêtre ou valider de nouveau annule l'attente du Wi-Fi

    local function close()
        attempt = nil
        UIManager:close(dialog)
    end

    local function submit()
        local address, username, password, name = unpack(dialog:getFields())
        username = util.trim(username)
        if util.trim(address) == "" or username == "" or password == "" then
            message(t("setup.missingField"))
            return
        end
        local account = { address = normalizeAddress(address), username = username, password = password }
        if not account.address then
            message(t("setup.invalidAddress", { example = "https://elzevir.example" }))
            return
        end

        account.device_name = readName(name)
        if not account.device_name then return end

        local this_attempt = {}
        attempt = this_attempt
        local function start()
            dialog:onCloseKeyboard()
            Connect.run(function()
                if attempt ~= this_attempt then return end
                attempt = nil
                Trapper:wrap(function() self:configure(account, close) end)
            end, function() return attempt == this_attempt end)
        end
        if account.address:find("^http:") then
            UIManager:show(ConfirmBox:new{
                text = t("setup.insecureAddress"),
                icon = "notice-warning",
                cancel_text = t("button.cancel"),
                ok_text = t("button.continue"),
                ok_callback = function() UIManager:nextTick(start) end,
            })
        else
            start()
        end
    end

    dialog = MultiInputDialog:new{
        title = t("menu.setup"),
        fields = {
            { description = t("setup.address"), hint = "elzevir.example" },
            -- Intitulés dans les champs : avec quatre au-dessus, le clavier couvrirait les boutons.
            { hint = t("setup.username") },
            { hint = t("setup.password"), text_type = "password" },
            { description = t("setup.deviceName"), text = Identity.name(self.state), hint = Identity.model() },
        },
        -- Touche Entrée : champ suivant, puis validation.
        enter_callback = function()
            local next_field = dialog.input_fields[dialog.focused_field_idx + 1]
            if next_field then dialog:onSwitchFocus(next_field) else submit() end
        end,
        buttons = {
            {
                { text = t("button.cancel"), id = "close", callback = close },
                { text = t("button.configure"), callback = submit },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

return Elzevir
