--[[
Plugin Elzevir — « Configurer Elzevir » : catalogue OPDS et synchronisation de la progression,
en une seule fenêtre. Installation : voir device/README.md.

COMMENT ÇA MARCHE
  · Connexion à Elzevir (session à cookie), confirmation, écriture du catalogue, génération
    de la clé de synchronisation, écriture des réglages de progression, déconnexion.
    Rien n'est écrit sur la liseuse avant la confirmation.
  · Les réglages passent par les objets déjà chargés par les plugins : `ui.opds` pour l'OPDS,
    et `settings_obj`, partagé par la classe, pour kosync (qui n'a pas d'instance hors
    lecture). Un enregistrement ultérieur de KOReader ne peut donc pas les écraser.
  · Le catalogue est écrit avant la génération de la clé : si l'écriture échoue, la clé des
    autres liseuses reste valable.

LIMITES CONNUES
  · Le mot de passe est enregistré en clair dans `settings/opds.lua`, comme à la saisie
    manuelle, donc aussi dans la sauvegarde `opds.lua.avant-elzevir` si le catalogue y
    figurait déjà.
  · KOReader ne vérifie pas les certificats HTTPS (réglage par défaut de LuaSec) ; ce plugin
    n'y change rien.
  · Dépend d'API internes des plugins OPDS et kosync.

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

local ConfirmBox = need("ui/widget/confirmbox", "new")
local Device = need("device", "hasSeamlessWifiToggle")
local InfoMessage = need("ui/widget/infomessage", "new")
local LuaSettings = need("luasettings", "open", "flush")
local MultiInputDialog = need("ui/widget/multiinputdialog", "new", "getFields", "onSwitchFocus")
local NetworkMgr = need("ui/network/manager", "runWhenConnected")
local PluginLoader = need("pluginloader")
local Trapper = need("ui/trapper", "wrap", "confirm")
local UIManager = need("ui/uimanager", "show", "close", "forceRePaint", "nextTick")
local WidgetContainer = need("ui/widget/container/widgetcontainer", "extend")
local dump = need("dump")
local filemanagerutil = need("apps/filemanager/filemanagerutil", "getHomeFolder")
local http = need("socket.http", "request")
local json = need("json")
local lfs = need("libs/libkoreader-lfs", "attributes")
local ltn12 = need("ltn12")
local sha2 = need("ffi/sha2", "md5")
local socket = need("socket", "skip")
local socketutil = need("socketutil", "set_timeout", "reset_timeout")
local util = need("util", "trim", "writeToFile")

if missing then
    logger.warn("elzevir: API de KOReader absente, configuration non proposée :", missing)
    return { disabled = true }
end

local CATALOG_TITLE = "Elzevir"
local CATALOG_PATH = "/opds/recent"
local BACKUP_SUFFIX = ".avant-elzevir"
local CHECKSUM_BINARY = 0 -- CHECKSUM_METHOD.BINARY, local au plugin kosync
local MAX_LISTED = 12     -- au-delà, la question déborderait de l'écran

local function message(text)
    UIManager:show(InfoMessage:new{ text = text })
end

-- Affiche `text` pendant l'exécution (bloquante) de `func`.
local function busy(text, func)
    local info = InfoMessage:new{ text = text, dismissable = false }
    UIManager:show(info)
    UIManager:forceRePaint()
    local ok, a, b = pcall(func)
    UIManager:close(info)
    if not ok then error(a, 0) end
    return a, b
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

-- POST JSON. Renvoie le statut (nil sans réponse), le corps JSON (nil si autre chose) et les
-- en-têtes. Rien n'est journalisé : les échanges contiennent le mot de passe et la clé.
local function post(url, payload, cookie)
    local body = payload and json.encode(payload) or ""
    local chunks = {}
    socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
    local ok, code, headers = pcall(function()
        return socket.skip(1, http.request{
            url = url,
            method = "POST",
            headers = {
                ["Content-Type"] = "application/json",
                ["Content-Length"] = tostring(#body),
                ["Accept"] = "application/json",
                ["Cookie"] = cookie,
            },
            source = ltn12.source.string(body),
            sink = ltn12.sink.table(chunks),
        })
    end)
    socketutil:reset_timeout()
    if not ok or type(code) ~= "number" then return nil end
    local decoded, data = pcall(json.decode, table.concat(chunks))
    return code, decoded and type(data) == "table" and data or nil, headers or {}
end

-- Renvoie la session, ou nil et le message à afficher.
local function login(address, username, password)
    local code, data, headers = post(address .. "/api/auth/login", { username = username, password = password })
    if not code then
        return nil, "Serveur injoignable.\n\nVérifier l'adresse et la connexion Wi-Fi."
    end
    local from_elzevir = data and type(data.error) == "string"
    if code == 401 and from_elzevir then
        return nil, "Identifiant ou mot de passe refusé par Elzevir."
    elseif code == 429 and from_elzevir then
        return nil, string.format("Trop d'essais refusés : Elzevir bloque les connexions.\n\nRéessayer dans %d min.",
            math.ceil((tonumber(headers["retry-after"]) or 900) / 60))
    elseif code >= 500 and from_elzevir or code >= 502 and code <= 504 then
        return nil, string.format("Le serveur a répondu par une erreur (%d).\n\nRéessayer plus tard.", code)
    end
    local cookie = (headers["set-cookie"] or ""):match("elzevir_session=[^;,%s]+")
    if code ~= 200 or not cookie or not data or type(data.username) ~= "string" then
        return nil, "Cette adresse répond, mais ce n'est pas Elzevir.\n\nVérifier l'adresse."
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
    if self:checkPlugins() then self.ui.menu:registerToMainMenu(self) end
end

function Elzevir:addToMainMenu(menu_items)
    if not self.ui.opds then return end
    menu_items.elzevir = {
        text = "Configurer Elzevir",
        sorting_hint = "tools",
        callback = function() self:showWindow() end,
    }
end

-- Étapes 3 à 9 de la spec. Renvoie les lignes du bilan et vrai si tout a réussi ; rien en cas
-- de renoncement.
function Elzevir:apply(account, session)
    if not Trapper:confirm("La clé de synchronisation sera remplacée : les autres liseuses déjà configurées devront être reconfigurées.",
            "Annuler", "Continuer") then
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
        if #others > MAX_LISTED then list = list .. string.format("\n… et %d de plus", #others - MAX_LISTED) end
        delete_others = Trapper:confirm("Supprimer les autres catalogues OPDS ?\n\n" .. list, "Garder", "Supprimer")
    end

    if not backupCatalogs(opds) then
        return { "ÉCHEC : sauvegarde des catalogues OPDS impossible. Rien n'a été modifié." }
    end
    if not saveCatalog(opds, current, account, delete_others) then
        return { "ÉCHEC : catalogue non enregistré (mémoire pleine ?).",
            "La clé de synchronisation n'a pas été remplacée." }
    end
    local lines = { "Catalogue OPDS « " .. CATALOG_TITLE .. " » : " .. (current and "mis à jour." or "ajouté.") }
    if delete_others then
        table.insert(lines, string.format("Autres catalogues supprimés : %d.", #others))
    end
    local dir = opds.opds_settings.sync_dir
    table.insert(lines, "Dossier de synchronisation : " .. dir
        .. (lfs.attributes(dir, "mode") == "directory" and "" or " (INTROUVABLE : le choisir dans le menu du catalogue OPDS)"))

    local code, data = busy("Génération de la clé de synchronisation…", function()
        return post(account.address .. "/api/auth/sync-key", { password = account.password }, session.cookie)
    end)
    local sync_key = code == 200 and data and data.sync_key
    if type(sync_key) ~= "string" or sync_key == "" then
        table.insert(lines, code and string.format("ÉCHEC : progression non configurée, Elzevir n'a pas fourni la clé (%d).", code)
            or "ÉCHEC : progression non configurée, connexion perdue. L'ancienne clé a peut-être été remplacée : recommencer.")
        return lines
    end

    if Device:hasSeamlessWifiToggle() and G_reader_settings:readSetting("wifi_enable_action") ~= "turn_on" then
        G_reader_settings:saveSetting("wifi_enable_action", "turn_on")
        G_reader_settings:flush()
        table.insert(lines, "Réglage modifié : « Action quand le Wi-Fi est coupé » est maintenant sur « activer ».")
    end
    if not saveProgress(self.kosync_class, self.ui.kosync, account, sync_key) then
        table.insert(lines, "ÉCHEC : réglages de progression non enregistrés (mémoire pleine ?). Recommencer.")
        return lines
    end
    table.insert(lines, "Progression de lecture : synchronisation automatique activée.")
    return lines, true
end

-- Étapes 2 à 11, dans une coroutine de Trapper. `close_window` ferme la fenêtre de saisie, qui
-- reste ouverte tant que tout n'a pas réussi.
function Elzevir:configure(account, close_window)
    local session, failure = busy("Connexion à Elzevir…", function()
        return login(account.address, account.username, account.password)
    end)
    if not session then
        message(failure)
        return
    end
    account.username = session.username -- casse enregistrée par Elzevir

    local ok, lines, complete = pcall(self.apply, self, account, session)
    local logout_ok, logout_code = pcall(busy, "Déconnexion…", function()
        return post(account.address .. "/api/auth/logout", nil, session.cookie)
    end)
    if not ok then
        logger.warn("elzevir: configuration interrompue", lines)
        message("La configuration a été interrompue par une erreur (voir crash.log).")
        return
    end
    if not lines then return end
    if not logout_ok or logout_code ~= 204 then
        table.insert(lines, "La session ouverte sur Elzevir n'a pas pu être fermée ; elle expirera d'elle-même.")
    end
    if complete then close_window() end
    message((complete and "Elzevir est configuré." or "Configuration incomplète.") .. "\n\n" .. table.concat(lines, "\n\n"))
end

function Elzevir:showWindow()
    local dialog
    local attempt -- demande en cours ; fermer la fenêtre ou valider de nouveau annule l'attente du Wi-Fi

    local function close()
        attempt = nil
        UIManager:close(dialog)
    end

    local function submit()
        local address, username, password = unpack(dialog:getFields())
        username = util.trim(username)
        if util.trim(address) == "" or username == "" or password == "" then
            message("Remplir les trois champs : adresse, identifiant et mot de passe.")
            return
        end
        local account = { address = normalizeAddress(address), username = username, password = password }
        if not account.address then
            message("Adresse invalide.\n\nExemple : https://elzevir.example")
            return
        end

        local this_attempt = {}
        attempt = this_attempt
        local function start()
            dialog:onCloseKeyboard()
            NetworkMgr:runWhenConnected(function()
                if attempt ~= this_attempt then return end
                attempt = nil
                Trapper:wrap(function() self:configure(account, close) end)
            end)
        end
        if account.address:find("^http:") then
            UIManager:show(ConfirmBox:new{
                text = "Adresse en http:// : le mot de passe circulera en clair sur le réseau.\n\nSauf réglage contraire, Elzevir refuse aussi le catalogue et la progression sans HTTPS.",
                icon = "notice-warning",
                cancel_text = "Annuler",
                ok_text = "Continuer",
                ok_callback = function() UIManager:nextTick(start) end,
            })
        else
            start()
        end
    end

    dialog = MultiInputDialog:new{
        title = "Configurer Elzevir",
        fields = {
            { description = "Adresse", hint = "elzevir.example" },
            { description = "Identifiant" },
            { description = "Mot de passe", text_type = "password" },
        },
        -- Touche Entrée : champ suivant, puis validation.
        enter_callback = function()
            local next_field = dialog.input_fields[dialog.focused_field_idx + 1]
            if next_field then dialog:onSwitchFocus(next_field) else submit() end
        end,
        buttons = {
            {
                { text = "Annuler", id = "close", callback = close },
                { text = "Configurer", callback = submit },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

return Elzevir
