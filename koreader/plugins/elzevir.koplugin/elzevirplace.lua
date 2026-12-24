--[[
Où ranger un livre téléchargé : à la place du fichier du même livre s'il est déjà là, sinon sous le nom donné par le
plugin OPDS. Ce nom vient du catalogue : après une correction, le même livre arrive sous un autre. Contrat :
docs/SPEC-DOUBLON.md.

COMMENT ÇA MARCHE
  · L'identifiant du livre, dans son adresse, ne sert qu'à trouver un fichier : celui que le module a écrit
    (`settings/elzevir-livres.lua`, `books` : compte et identifiant → chemin), sinon ceux que le serveur y rattache dans sa
    réponse à l'inventaire. Un serveur réinstallé redonne les mêmes identifiants à d'autres livres.
  · Seul le contenu autorise à remplacer un fichier : Elzevir ne corrige que la fiche (OPF, `ComicInfo.xml`), tout le reste
    de l'archive doit être identique. Archive illisible, livre modifié sur la liseuse : pas de remplacement.
  · Nom déjà pris par un autre livre, ou par la progression (`.sdr`) d'un livre disparu : « Titre (2).epub ».
  · Le chemin ne change pas : KOReader garde progression, annotations et fiche, rangées d'après lui. Exception : son réglage
    qui les range par empreinte (« hash »), où tout fichier modifié est un nouveau livre.
]]

local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local LuaSettings = require("luasettings")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")

local ComicInfo = require("elzevircomicinfo")
local Inventory = require("elzevirinventory")
local Zip = require("elzevirzip")

local MAX_COPIES = 99

local Place = {}
Place.__index = Place

--- Journal

-- Relu à chaque fois : le sous-processus de téléchargement l'écrit, l'écran le lit.
local function openJournal()
    local journal = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-livres.lua")
    return journal, journal:readSetting("books") or {}
end

local function take(key)
    local journal = openJournal()
    local value = journal:readSetting(key)
    if value ~= nil then
        journal:delSetting(key)
        journal:flush()
    end
    return value
end

--- Fichiers remplacés depuis le dernier appel : liste de chemins.
function Place.takeReplaced()
    return take("replaced") or {}
end

--- Vrai si, depuis le dernier appel, un livre ouvert n'a pas été remplacé (`Place.noteOpen`).
function Place.takeOpen()
    return take("open") == true
end

--- Contenu

-- Fichiers d'une archive, sans la fiche : nom, somme de contrôle et taille → nombre. Nil si elle est illisible ou vide.
local function contentOf(path)
    local file = io.open(path, "rb")
    if not file then return end
    local entries = Zip.entries(file)
    file:close()
    local content, has_text = {}, false
    for _i, entry in ipairs(entries or {}) do
        local name = entry.name:lower()
        if name ~= "mimetype" and name:sub(-1) ~= "/" and not name:find("%.opf$") and not ComicInfo.isCard(name) then
            local key = entry.name .. "\0" .. entry.crc .. "\0" .. entry.size
            content[key] = (content[key] or 0) + 1
            has_text = has_text or entry.size > 0 and not name:find("^meta%-inf/")
        end
    end
    return has_text and content or nil
end

--- Ces deux archives sont-elles le même livre, à sa fiche près ?
function Place.isSameBook(path, other)
    local a, b = contentOf(path), contentOf(other)
    if not a or not b then return false end
    for key, count in pairs(a) do
        if b[key] ~= count then return false end
    end
    for key in pairs(b) do
        if not a[key] then return false end
    end
    return true
end

--- Rangement

local function suffixOf(path)
    return path:lower():match("%.(%w+)$")
end

-- Un fichier vide ne vaut pas un livre.
local function isBook(path)
    local attr = lfs.attributes(path)
    return attr ~= nil and attr.mode == "file" and attr.size > 0
end

-- « Titre (2).epub » ; le nom lui-même pour 1.
local function numbered(path, number)
    if number == 1 then return path end
    local stem, suffix = path:match("^(.*)(%.%w+)$")
    return stem .. " (" .. number .. ")" .. suffix
end

-- Date de la dernière lecture ; 0 pour un livre jamais ouvert.
local function lastRead(path)
    local sidecar = DocSettings:findSidecarFile(path)
    return sidecar and lfs.attributes(sidecar, "modification") or 0
end

--- `options` : { dir = dossier de synchronisation, account, identity, open_file = livre ouvert }. À utiliser dans un
--- sous-processus : l'inventaire est envoyé au premier besoin.
function Place.new(options)
    options.dir = options.dir:gsub("(.)/+$", "%1")
    return setmetatable(options, Place)
end

-- Chemin donné par le plugin OPDS, écrit comme ceux de l'inventaire.
function Place:usualPath(item)
    return self.dir .. "/" .. item.file:match("[^/]+$")
end

--- Identifiant du livre dans son adresse de téléchargement ; nil si ce n'en est pas une.
function Place:idOf(item)
    local address = self.account.address .. "/opds/download/"
    if item.url:sub(1, #address) ~= address then return end
    return item.url:sub(#address + 1):match("^(%d+)%.%w+$")
end

function Place:keyOf(id)
    return self.account.username .. " " .. self.account.address .. " " .. id
end

-- Chemin → identifiant selon le serveur ; faux pour un fichier qu'il connaît sans pouvoir l'attribuer à un seul livre.
function Place:serverIds()
    if not self.ids then
        local ok, result = pcall(Inventory.send, self.dir, self.account, self.identity)
        self.ids = ok and result.book_files or {}
    end
    return self.ids
end

-- Ce fichier peut-il être le livre `id` ? Le serveur fait foi, puis le journal.
function Place:mayBe(path, id)
    local known = self:serverIds()[path]
    if known then return known == id end
    local _journal, books = openJournal()
    if books[self:keyOf(id)] == path then return true end
    local prefix = self:keyOf("")
    for key, file in pairs(books) do
        if file == path and key:sub(1, #prefix) == prefix and key:sub(#prefix + 1):find("^%d+$") then return false end
    end
    return known == nil
end

-- Fichiers où le livre peut se trouver, le plus sûr d'abord.
function Place:candidates(item, id)
    local paths, seen, usual = {}, {}, self:usualPath(item)
    local function add(path)
        if path and not seen[path] and path:sub(1, #self.dir + 1) == self.dir .. "/" and suffixOf(path) == suffixOf(usual)
                and isBook(path) and self:mayBe(path, id) then
            table.insert(paths, path)
        end
        if path then seen[path] = true end
    end
    local _journal, books = openJournal()
    add(books[self:keyOf(id)])
    local listed = {}
    for path, known in pairs(self:serverIds()) do
        if known == id then table.insert(listed, { path = path, read = lastRead(path) }) end
    end
    -- Doublons laissés par les versions précédentes : garder celui qui sert.
    table.sort(listed, function(a, b)
        if a.read ~= b.read then return a.read > b.read end
        return a.path < b.path
    end)
    for _i, file in ipairs(listed) do add(file.path) end
    add(usual)
    return paths
end

local function isOpen(self, path)
    return self.open_file ~= nil and (path == self.open_file
        or ffiUtil.realpath(path) == (ffiUtil.realpath(self.open_file) or self.open_file))
end

--- Ce livre est-il celui qui est ouvert ? À demander avant de le télécharger : le remplacer gênerait la lecture.
function Place:isOpen(item)
    if not self.open_file then return false end
    local id = self:idOf(item)
    for _i, path in ipairs(id and self:candidates(item, id) or { self:usualPath(item) }) do
        if isOpen(self, path) then return true end
    end
    return false
end

--- Retient, pour l'écran, qu'un livre ouvert n'a pas été remplacé.
function Place.noteOpen()
    local journal = openJournal()
    journal:saveSetting("open", true)
    journal:flush()
end

-- Nom libre ? Ni fichier, ni livre du même nom dans l'autre format (KOReader leur donne le même `.sdr`), ni progression d'un
-- livre disparu, sauf si c'était exactement celui-ci.
local function isFree(path, md5)
    local attr = lfs.attributes(path)
    if attr and (attr.mode ~= "file" or attr.size > 0) then return false end
    local stem = path:match("^(.*)%.%w+$")
    for _i, suffix in ipairs({ "epub", "cbz" }) do
        if suffix ~= suffixOf(path) and lfs.attributes(stem .. "." .. suffix) then return false end
    end
    for _i, location in ipairs({ "doc", "dir" }) do
        local sidecar = DocSettings:getSidecarDir(path, location)
        if lfs.attributes(sidecar, "mode") == "directory" then
            for name in lfs.dir(sidecar) do
                if name:find("^metadata%..*%.lua") and
                        DocSettings.openSettingsFile(sidecar .. "/" .. name):readSetting("partial_md5_checksum") ~= md5 then
                    return false
                end
            end
        end
    end
    return true
end

--- Range le livre complet `part`. Renvoie son chemin, et vrai s'il a remplacé un fichier ; nil si rien n'a été fait.
function Place:put(item, part)
    local id = self:idOf(item)
    local target
    for _i, path in ipairs(id and self:candidates(item, id) or {}) do
        if not target and Place.isSameBook(path, part) then target = path end
    end
    local replaces = target ~= nil
    local md5 = not target and util.partialMD5(part)
    local number = 1
    while not target and number <= MAX_COPIES do
        local path = numbered(self:usualPath(item), number)
        if isBook(path) then
            replaces = (not id or self:mayBe(path, id)) and Place.isSameBook(path, part)
            target = replaces and path or nil
        elseif isFree(path, md5) then
            target = path
        end
        number = number + 1
    end
    if not target or isOpen(self, target) or not os.rename(part, target) then return end

    local journal, books = openJournal()
    for key, path in pairs(books) do
        if path == target then books[key] = nil end
    end
    if id then
        books[self:keyOf(id)] = target
        if self.ids then self.ids[target] = id end
    end
    journal:saveSetting("books", books)
    if replaces then
        local replaced = journal:readSetting("replaced") or {}
        table.insert(replaced, target)
        journal:saveSetting("replaced", replaced)
    end
    journal:flush()
    return target, replaces
end

--- Le livre est-il déjà arrivé, d'après `arrived` (chemin → vrai) ? Sans réseau.
function Place:hasArrived(item, arrived)
    local id = self:idOf(item)
    local _journal, books = openJournal()
    local path = id and books[self:keyOf(id)]
    if path then return arrived[path] ~= nil end
    local usual = self:usualPath(item)
    if not arrived[usual] then return false end
    for _key, file in pairs(books) do
        if file == usual then return false end -- arrivé, mais c'est un autre livre
    end
    return true
end

return Place
