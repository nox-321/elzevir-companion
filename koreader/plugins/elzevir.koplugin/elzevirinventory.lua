--[[
Inventaire : les empreintes des EPUB présents dans le dossier de synchronisation, envoyées à Elzevir.
Aucun nom de fichier ni titre ne part. Contrat : docs/SPEC-INVENTAIRE.md §2.

COMMENT ÇA MARCHE
  · Tout se passe dans un sous-processus : ni la lecture des livres ni l'attente du serveur ne figent
    l'écran. `Trapper` ne convient pas ici : un appui n'importe où annulerait l'envoi.
  · L'empreinte est celle que KOReader donne au livre à sa première ouverture, et que la
    synchronisation de la progression envoie (`util.partialMD5`).
  · Les empreintes sont gardées par chemin, taille et date. Seul le sous-processus lit et écrit ce
    fichier ; le perdre ne coûte qu'un nouveau calcul.
  · Dans le doute (dossier absent, sous-dossier illisible, livres impossibles à lire), rien n'est
    envoyé : chaque envoi remplace le précédent, et un livre oublié passerait pour effacé.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local buffer = require("string.buffer")
local ffiUtil = require("ffi/util")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local Net = require("elzevirnet")

local FORMAT = 1
local PATH = "/device/inventory"
local MAX_BOOKS = 5000 -- limite du serveur
local CHECK_INTERVAL_S = 0.25

local Inventory = {}

--- EPUB du dossier, sous-dossiers compris : liste de { path, size, date }, triée. Nil et le dossier
--- en cause si l'un d'eux est absent ou illisible.
function Inventory.scan(root)
    local files = {}
    local function walk(dir)
        local ok, iterator, state = pcall(lfs.dir, dir)
        if not ok then return dir end
        for name in iterator, state do
            local path = dir .. "/" .. name
            -- Cachés : « . », « .. », et les « ._livre.epub » de macOS.
            local attr = name:sub(1, 1) ~= "." and lfs.attributes(path)
            if attr and attr.mode == "directory" then
                -- Un lien vers un dossier parent ferait tourner en rond.
                if not name:lower():find("%.sdr$") and lfs.symlinkattributes(path, "mode") ~= "link" then
                    local unreadable = walk(path)
                    if unreadable then return unreadable end
                end
            elseif attr and attr.mode == "file" and attr.size > 0 and name:lower():find("%.epub$") then
                table.insert(files, { path = path, size = attr.size, date = attr.modification })
            end
        end
    end
    if type(root) ~= "string" or root == "" then return nil, "?" end
    local unreadable = walk((root:gsub("(.)/+$", "%1")))
    if unreadable then return nil, unreadable end
    table.sort(files, function(a, b) return a.path < b.path end)
    return files
end

--- Empreintes sans doublon, entrées à garder pour la prochaine fois, et vrai si elles ont changé.
--- `known` : entrées gardées, chemin → { size, date, md5 }.
function Inventory.fingerprints(files, known)
    local books, entries, seen, changed = {}, {}, {}, false
    for _i, file in ipairs(files) do
        local entry = known[file.path]
        if type(entry) ~= "table" or entry.size ~= file.size or entry.date ~= file.date
                or type(entry.md5) ~= "string" then
            local md5 = util.partialMD5(file.path)
            entry = md5 and { size = file.size, date = file.date, md5 = md5 }
            changed = true
        end
        if entry then
            entries[file.path] = entry
            if not seen[entry.md5] then table.insert(books, entry.md5) end
            seen[entry.md5] = true
        end
    end
    for path in pairs(known) do changed = changed or not entries[path] end
    return books, entries, changed
end

-- Dans le sous-processus. Renvoie `failure` (« folder », « tooMany ») ou la réponse du serveur.
local function send(dir, account, device)
    local files, unreadable = Inventory.scan(dir)
    if not files then
        logger.warn("elzevir: inventaire non envoyé, dossier illisible :", unreadable)
        return { failure = "folder" }
    end
    local cache = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-inventaire.lua")
    local books, entries, changed = Inventory.fingerprints(files, cache:readSetting("books") or {})
    if changed then
        cache:saveSetting("books", entries)
        cache:flush()
    end
    if #files > 0 and #books == 0 then
        logger.warn("elzevir: inventaire non envoyé, aucun livre lisible dans", dir)
        return { failure = "folder" }
    end
    if #books > MAX_BOOKS then return { failure = "tooMany" } end

    -- `InitArray` : une table vide serait écrite `{}`, que le serveur refuse.
    local body = json.encode{ format = FORMAT, device = device, books = json.util.InitArray(books) }
    local code, data, headers = Net.request("PUT", account.address .. PATH, body,
        { Authorization = Net.basicAuth(account.username, account.password) })
    return { code = code, data = data, headers = headers }
end

local running -- envoi en cours

-- Un sous-processus terminé reste à ramasser.
local function collect(pid)
    if not ffiUtil.isSubProcessDone(pid) then UIManager:scheduleIn(1, function() collect(pid) end) end
end

--- Envoie l'inventaire sans attendre ; `callback` reçoit le résultat de `send`, ou {} en cas d'erreur.
--- Un envoi encore en cours est abandonné : celui-ci est plus récent. Renvoie une fonction qui annule.
function Inventory.start(dir, account, device, callback)
    if running then running() end

    local pid, fd = ffiUtil.runInSubProcess(function(_pid, child_fd)
        local ok, result = pcall(send, dir, account, device)
        if not ok then
            logger.warn("elzevir: inventaire interrompu", result)
            result = {}
        end
        ffiUtil.writeToFD(child_fd, buffer.encode(result), true)
    end, true)
    if not pid then
        logger.warn("elzevir: inventaire impossible", fd)
        callback({})
        return function() end
    end

    UIManager:preventStandby()
    local check, cancel
    local function finish()
        running = nil
        UIManager:unschedule(check)
        UIManager:allowStandby()
        collect(pid)
    end
    check = function()
        -- Dans cet ordre : une réponse écrite entre les deux lectures serait perdue.
        local done = ffiUtil.isSubProcessDone(pid)
        local has_result = (ffiUtil.getNonBlockingReadSize(fd) or 0) > 0
        if not done and not has_result then
            UIManager:scheduleIn(CHECK_INTERVAL_S, check)
            return
        end
        local ok, result = pcall(buffer.decode, ffiUtil.readAllFromFD(fd))
        finish()
        callback(ok and type(result) == "table" and result or {})
    end
    cancel = function()
        if running ~= cancel then return end
        ffiUtil.terminateSubProcess(pid)
        ffiUtil.readAllFromFD(fd) -- le ferme
        finish()
    end
    running = cancel
    UIManager:scheduleIn(CHECK_INTERVAL_S, check)
    return cancel
end

return Inventory
