--[[
Configuration du catalogue OPDS et de la progression de lecture : avec le mot de passe (`Setup.withPassword`), ou avec
l'accès reçu d'une association par code (`Setup.withAccess`, voir `elzevirpair.lua`).

COMMENT ÇA MARCHE
  · Mot de passe : connexion à Elzevir (session à cookie), questions, écriture du catalogue, génération de la clé de
    synchronisation, écriture des réglages de progression, déconnexion. Rien n'est écrit avant les questions.
  · Code : l'accès sert de mot de passe au catalogue, et son MD5 de clé de progression. La clé des autres liseuses ne change
    pas, et les autres catalogues sont gardés. Il n'est donné qu'une fois : il est enregistré avant toute autre chose.
  · Les réglages passent par les objets déjà chargés par les plugins : `ui.opds` pour l'OPDS,
    et `settings_obj`, partagé par la classe, pour kosync (qui n'a pas d'instance hors
    lecture). Un enregistrement ultérieur de KOReader ne peut donc pas les écraser.
  · Le catalogue est écrit avant la génération de la clé : si l'écriture échoue, la clé des
    autres liseuses reste valable.

LIMITES
  · Le mot de passe, ou l'accès, est enregistré en clair dans `settings/opds.lua`, comme à la saisie manuelle, donc aussi
    dans la copie `opds.lua.avant-elzevir` si le catalogue y figurait déjà.
]]

local Device = require("device")
local LuaSettings = require("luasettings")
local dump = require("dump")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local sha2 = require("ffi/sha2")
local util = require("util")

local Auto = require("elzevirauto")
local Dialog = require("elzevirdialog")
local Home = require("elzevirhome")
local Https = require("elzevirhttps")
local Identity = require("elzevirdevice")
local Net = require("elzevirnet")
local News = require("elzevirnews")
local t = require("elzevirlang").t

local CATALOG_TITLE = "Elzevir"
local CATALOG_PATH = "/opds/recent"
local BACKUP_SUFFIX = ".avant-elzevir"
local CHECKSUM_BINARY = 0 -- CHECKSUM_METHOD.BINARY, local au plugin kosync
local MAX_LISTED = 12     -- au-delà, la question déborderait de l'écran
local ACCEPTED_KEY = "unverified_servers" -- propre à la liseuse : ni sauvegardé, ni restauré
local ACCESS_PREFIX = "^elz_dev_"

local Setup = { CATALOG_TITLE = CATALOG_TITLE, CATALOG_PATH = CATALOG_PATH }

--- Adresses

--- Adresse sans barre finale, `https://` par défaut ; nil si elle est inutilisable.
function Setup.normalizeAddress(input)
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

--- Nom du serveur à afficher : « elzevir.example ».
function Setup.hostOf(address)
    return (address:gsub("^https://", ""))
end

--- Cette liseuse a-t-elle son propre accès, reçu par un code ?
function Setup.isPaired(account)
    return account.password:find(ACCESS_PREFIX) ~= nil
end

--- Compte enregistré pour le catalogue OPDS d'Elzevir parmi `servers` ; nil s'il n'y en a pas.
function Setup.findAccount(servers)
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

--- Accepte, ou non, le certificat non vérifié du serveur `address` (`elzevirhttps.lua`). Désactivé pour toute autre adresse.
function Setup.acceptCertificate(state, address, accept)
    local origins = state:readSetting(ACCEPTED_KEY) or {}
    origins[Https.origin(address)] = accept or nil
    state:saveSetting(ACCEPTED_KEY, origins)
    state:flush()
    Https.setAccepted(origins)
end

--- Au démarrage du module.
function Setup.loadCertificates(state)
    Https.setAccepted(state:readSetting(ACCEPTED_KEY))
end

--- Échanges

local function post(url, payload, cookie)
    return Net.request("POST", url, payload and json.encode(payload) or "", { Cookie = cookie })
end

-- Renvoie la session, ou nil et le message à afficher.
local function login(address, username, password)
    local code, data, headers = post(address .. "/api/auth/login", { username = username, password = password })
    if not code then
        return nil, headers and headers.certificate and Net.explainCertificate(headers.certificate, true) or t("login.unreachable")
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

--- Réglages de progression de KOReader ; `kosync_class` : classe du plugin kosync.
function Setup.progressSettings(kosync_class)
    if not kosync_class.settings_obj then
        kosync_class.settings_obj = LuaSettings:open(kosync_class.settings_file)
    end
    return kosync_class.settings_obj:readSetting("settings", kosync_class.default_settings)
end

-- Écrit les réglages de progression ; renvoie false si l'écriture échoue.
local function saveProgress(kosync_class, kosync, account, sync_key)
    local settings = Setup.progressSettings(kosync_class)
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

--- Étapes communes

-- Bilan : `lines`, liste de { nom, valeur } ; `remarks`, ce qui demande une explication.
local function newReport()
    return { lines = {}, remarks = {} }
end

-- Configuré : proposer la suite.
local function showReport(plugin, report, complete)
    local buttons = { { label = t("button.close"), primary = not complete, cancel = true } }
    if complete then
        if Home.state() == "absent" then
            table.insert(buttons, 1, { label = t("home.add"), callback = function() plugin:addToHome(true) end })
        end
        table.insert(buttons, 1, { label = t("menu.sync"), primary = true, callback = function() plugin:synchronize() end })
    end
    Dialog.show{
        title = t(complete and "setup.done" or "setup.incomplete"),
        lines = report.lines,
        after = #report.remarks > 0 and table.concat(report.remarks, "\n\n") or nil,
        buttons = buttons,
    }
end

local function accountChanged(plugin)
    Auto.forgetRefusal()
    News.forgetServer(plugin.state)
end

-- Écrit le catalogue. Faux si rien n'a été changé.
local function writeCatalog(plugin, account, current, others, delete_others, report)
    local opds = plugin.ui.opds
    if not backupCatalogs(opds) then
        table.insert(report.remarks, t("setup.catalogsBackupFailed"))
        return false
    end
    if not saveCatalog(opds, current, account, delete_others) then
        table.insert(report.remarks, t("setup.catalogFailed"))
        return false
    end
    table.insert(report.lines, { t("setup.catalog"), t(current and "setup.updated" or "setup.added") })
    if delete_others then table.insert(report.lines, { t("setup.othersDeleted"), tostring(#others) }) end
    if account.device_name then
        if Identity.setName(plugin.state, account.device_name) then
            table.insert(report.lines, { t("name.title"), account.device_name })
        else
            table.insert(report.remarks, t("name.failed"))
        end
    end
    local dir = opds.opds_settings.sync_dir
    local found = lfs.attributes(dir, "mode") == "directory"
    table.insert(report.remarks, t(found and "setup.syncFolder" or "setup.syncFolderMissing", { folder = dir }))
    return true
end

-- Écrit la progression. Faux si elle n'a pas pu l'être.
local function writeProgress(plugin, account, sync_key, report)
    if Device:hasSeamlessWifiToggle() and G_reader_settings:readSetting("wifi_enable_action") ~= "turn_on" then
        G_reader_settings:saveSetting("wifi_enable_action", "turn_on")
        G_reader_settings:flush()
        table.insert(report.lines, { t("setup.wifiAction"), t("setup.wifiOn") })
    end
    if not saveProgress(plugin.kosync_class, plugin.ui.kosync, account, sync_key) then
        table.insert(report.remarks, t("setup.progressFailed"))
        return false
    end
    table.insert(report.lines, { t("setup.progress"), t("setup.automatic") })
    return true
end

--- Mot de passe

-- Renvoie le bilan et vrai si tout a réussi ; rien en cas de renoncement.
local function apply(plugin, account, session)
    if not Dialog.ask{ title = t("setup.keyTitle"), text = t("setup.confirmKey"), ok = t("button.continue") } then return end

    local opds = plugin.ui.opds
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
        delete_others = Dialog.ask{ title = t("setup.othersTitle"), text = t("setup.confirmOthers", { catalogs = list }),
            cancel = t("button.keep"), ok = t("button.delete") }
    end

    local report = newReport()
    if not writeCatalog(plugin, account, current, others, delete_others, report) then
        table.insert(report.remarks, t("setup.keyUnchanged"))
        return report
    end
    local code, data = Dialog.busy(t("setup.generatingKey"), function()
        return post(account.address .. "/api/auth/sync-key", { password = account.password }, session.cookie)
    end)
    local sync_key = code == 200 and data and data.sync_key
    if type(sync_key) ~= "string" or sync_key == "" then
        table.insert(report.remarks, code and t("setup.keyRefused", { status = code }) or t("setup.keyLost"))
        return report
    end
    return report, writeProgress(plugin, account, sync_key, report)
end

--- Configure `plugin` avec `account` ({ address, username, password, device_name }). Dans une coroutine. Renvoie vrai si
--- tout a réussi.
function Setup.withPassword(plugin, account)
    local session, failure = Dialog.busy(t("login.running"), function()
        return login(account.address, account.username, account.password)
    end)
    if not session then
        Dialog.message(failure, t("setup.failedTitle"))
        return false
    end
    account.username = session.username -- casse enregistrée par Elzevir

    -- `pcall` ne gêne pas les questions : LuaJIT sait suspendre une coroutine à travers lui.
    local ok, report, complete = pcall(apply, plugin, account, session)
    local logout_ok, logout_code = pcall(Dialog.busy, t("login.closing"), function()
        return post(account.address .. "/api/auth/logout", nil, session.cookie)
    end)
    if not ok then
        logger.warn("elzevir: configuration interrompue", report)
        Dialog.message(t("setup.interrupted"))
        return false
    end
    if not report then return false end
    if not logout_ok or logout_code ~= 204 then table.insert(report.remarks, t("setup.sessionLeftOpen")) end
    if complete then accountChanged(plugin) end
    showReport(plugin, report, complete)
    return complete
end

--- Accès reçu par un code

--- Configure `plugin` avec un accès propre à cette liseuse : `account.password` est cet accès. Aucune question, rien à
--- demander au serveur. Renvoie vrai si tout a réussi.
function Setup.withAccess(plugin, account)
    local opds = plugin.ui.opds
    opds:loadSettings()
    local report = newReport()
    local current = findCatalog(opds.servers, account.address .. CATALOG_PATH)
    local complete = writeCatalog(plugin, account, current, {}, false, report)
        and writeProgress(plugin, account, account.password, report)
    if complete then accountChanged(plugin) end
    showReport(plugin, report, complete)
    return complete
end

return Setup
