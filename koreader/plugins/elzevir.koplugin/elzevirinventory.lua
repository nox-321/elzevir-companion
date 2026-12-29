--[[
Inventaire : les empreintes des livres (EPUB et CBZ) présents dans le dossier de synchronisation, envoyées à Elzevir.
Aucun nom de fichier ni titre ne part. Contrat : docs/SPEC-INVENTAIRE.md §2.

COMMENT ÇA MARCHE
  · Tout se passe dans un sous-processus (`elzevirtask.lua`), sans figer l'écran.
  · L'empreinte est celle que KOReader donne au livre à sa première ouverture, et que la
    synchronisation de la progression envoie (`util.partialMD5`) : quelques extraits, jamais tout le fichier.
  · Les empreintes sont gardées par chemin, taille et date. Seul le sous-processus lit et écrit ce
    fichier ; le perdre ne coûte qu'un nouveau calcul.
  · Dans le doute (dossier absent, sous-dossier illisible, livres impossibles à lire), rien n'est
    envoyé : chaque envoi remplace le précédent, et un livre oublié passerait pour effacé.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local Identity = require("elzevirdevice")
local Formats = require("elzevirformats")
local Net = require("elzevirnet")
local Receipt = require("elzevirreceipt")
local Task = require("elzevirtask")

local FORMAT = 1
local PATH = "/device/inventory"
local MAX_BOOKS = 5000 -- limite du serveur

local Inventory = {}

--- Livres du dossier, sous-dossiers compris : liste de { path, name, size, date }, triée ; `name` est le
--- chemin depuis ce dossier. Nil et le dossier en cause si l'un d'eux est absent ou illisible.
function Inventory.scan(root)
    if type(root) ~= "string" or root == "" then return nil, "?" end
    root = root:gsub("(.)/+$", "%1")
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
            elseif attr and attr.mode == "file" and attr.size > 0 and Formats.of(name) then
                table.insert(files, { path = path, name = (path:sub(#root + 1):gsub("^/+", "")), size = attr.size,
                    date = attr.modification })
            end
        end
    end
    local unreadable = walk(root)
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

--- Fichiers dont l'empreinte est dans `hashes`, un seul par empreinte : liste de { path, name, size, md5 }.
function Inventory.select(files, entries, hashes)
    local wanted, selected = {}, {}
    for _i, hash in ipairs(hashes) do wanted[hash] = true end
    for _i, file in ipairs(files) do
        local entry = entries[file.path]
        if entry and wanted[entry.md5] then
            wanted[entry.md5] = nil
            table.insert(selected, { path = file.path, name = file.name, size = file.size, md5 = entry.md5 })
        end
    end
    return selected
end

--- Livre de chaque fichier selon la réponse `data` : chemin → identifiant (texte). Faux pour un fichier que le serveur
--- connaît sans l'attribuer à un seul livre ; absent s'il ne le connaît pas. Nil avec un serveur qui ne le dit pas.
function Inventory.identify(files, entries, data)
    if type(data.book_ids) ~= "table" or type(data.unknown_books) ~= "table" then return end
    local unknown, found = {}, {}
    for _i, hash in ipairs(data.unknown_books) do unknown[hash] = true end
    for _i, file in ipairs(files) do
        local entry = entries[file.path]
        local id = entry and data.book_ids[entry.md5]
        if type(id) == "number" then
            found[file.path] = string.format("%.0f", id)
        elseif entry and not unknown[entry.md5] then
            found[file.path] = false
        end
    end
    return found
end

local function accountKey(account)
    return account.address .. " " .. account.username
end

-- Garde le livre de chaque fichier, pour ouvrir depuis la bibliothèque du serveur un livre déjà là.
local function keepIds(cache, account, book_files)
    local files = {}
    for path, id in pairs(book_files) do files[path] = id or nil end
    local old = cache:readSetting("ids")
    local same = type(old) == "table" and old.account == accountKey(account)
    for path, id in pairs(files) do same = same and old.files[path] == id end
    for path in pairs(same and old.files or {}) do same = same and files[path] ~= nil end
    if same then return end
    cache:saveSetting("ids", { account = accountKey(account), files = files })
    cache:flush()
end

--- Dans un sous-processus. Renvoie `failure` (« folder », « tooMany ») ou la réponse du serveur, avec
--- dans `unknown_files` les livres absents de sa bibliothèque, et dans `removed_files` ceux qui en ont été
--- supprimés et peuvent y revenir (nil si le serveur ne les indique pas). `book_files` : voir `Inventory.identify`.
--- `known_files` : fichiers des livres de la bibliothèque, liste de { path, md5, id }, dans l'ordre des chemins.
function Inventory.send(dir, account, identity)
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

    local code, data, headers = Identity.send(identity, function(fields)
        -- `InitArray` : une table vide serait écrite `{}`, que le serveur refuse.
        local document = { format = FORMAT, books = json.util.InitArray(books) }
        for key, value in pairs(fields) do document[key] = value end
        return Net.request("PUT", account.address .. PATH, json.encode(document),
            { Authorization = Net.basicAuth(account.username, account.password) })
    end)
    local function listed(key)
        local hashes = code == 200 and data and data[key]
        return type(hashes) == "table" and Inventory.select(files, entries, hashes) or nil
    end
    local book_files = code == 200 and data and Inventory.identify(files, entries, data) or nil
    if book_files then keepIds(cache, account, book_files) end
    local known_files = book_files and {}
    for _i, file in ipairs(book_files and files or {}) do
        local id = book_files[file.path]
        if id then table.insert(known_files, { path = file.path, md5 = entries[file.path].md5, id = id }) end
    end
    return {
        code = code,
        data = data,
        headers = headers,
        unknown_files = listed("unknown_books"),
        removed_files = listed("removed_books"),
        book_files = book_files,
        known_files = known_files,
    }
end

--- Livres de la liseuse d'après le dernier inventaire, relu dans son fichier : { paths = empreinte → chemins triés, ids =
--- identifiant (texte) → chemin }. Les identifiants sont ceux du compte `account` : un autre serveur a les siens. Un
--- fichier effacé depuis n'y est pas.
function Inventory.known(account)
    local cache = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-inventaire.lua")
    local books, ids = cache:readSetting("books") or {}, cache:readSetting("ids") or {}
    local ordered, known = {}, { paths = {}, ids = {} }
    for path in pairs(books) do table.insert(ordered, path) end
    table.sort(ordered)
    for _i, path in ipairs(ordered) do
        local md5 = type(books[path]) == "table" and books[path].md5
        if md5 and lfs.attributes(path, "mode") == "file" then
            known.paths[md5] = known.paths[md5] or {}
            table.insert(known.paths[md5], path)
            local id = ids.account == accountKey(account) and ids.files[path]
            if id and not known.ids[id] then known.ids[id] = path end
        end
    end
    return known
end

local running -- annule l'envoi en cours

--- Abandonne l'envoi en cours, s'il y en a un.
function Inventory.cancel()
    if running then running() end
    running = nil
end

--- Envoie l'inventaire sans attendre, avec l'identité `identity` (`elzevirdevice.lua`) ; `callback` reçoit le résultat de `Inventory.send`, ou {} en cas d'erreur.
--- Les accusés de réception en attente partent d'abord.
--- Un envoi encore en cours est abandonné : celui-ci est plus récent. Renvoie une fonction qui annule.
function Inventory.start(dir, account, identity, callback)
    Inventory.cancel()
    running = Task.run(function()
        Receipt.send(account)
        return Inventory.send(dir, account, identity)
    end, function(result)
        callback(result or {})
    end)
    return running
end

return Inventory
