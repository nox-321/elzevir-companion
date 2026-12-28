--[[
Corrections faites sur la liseuse (« Informations sur le livre »), signalées à Elzevir, qui les propose sur son site.
Contrat : docs/SPEC-METADONNEES.md §1 ; envoi : `elzevirreading.lua`.

COMMENT ÇA MARCHE
  · KOReader ne modifie pas le livre : il écrit ses corrections à côté, dans `custom_metadata.lua`, lu ici et jamais modifié.
  · Pour un CBZ, ce fichier contient aussi ce que le module y a mis lui-même (`elzevircards.lua`) : seul ce qui en diffère
    vient du lecteur.
  · Un livre part avec toutes ses corrections, quand elles ne sont plus celles du dernier envoi accepté. Une fois toutes
    annulées, il part sans aucune : Elzevir retire ses propositions.
  · De plusieurs copies d'un livre, la première corrigée compte.
  · Une valeur trop longue pour Elzevir n'est pas envoyée : coupée, elle remplacerait la bonne.
]]

local DocSettings = require("docsettings")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local sha2 = require("ffi/sha2")

local Cards = require("elzevircards")
local Highlights = require("elzevirhighlights")

-- Limites du serveur, en caractères.
local MAX = { title = 500, series = 200, language = 35, description = 20000 }
local MAX_AUTHORS, MAX_AUTHOR = 30, 200
local MAX_INDEX = 100000
local NONE = sha2.md5("")

local Corrections = {}

-- Texte à envoyer ; nil s'il est vide ou trop long.
local function text(value, max)
    local cleaned = Highlights.clean(value, max)
    return cleaned and cleaned == Highlights.clean(value, max + 1) and cleaned or nil
end

-- Un nom par ligne, comme KOReader les sépare.
local function authors(value)
    if type(value) ~= "string" then return end
    local names = {}
    for line in value:gmatch("[^\r\n]+") do
        if line:find("%S") then
            local name = text(line, MAX_AUTHOR)
            if not name then return end
            table.insert(names, name)
        end
    end
    return #names > 0 and #names <= MAX_AUTHORS and names or nil
end

local function index(value)
    value = tonumber(value)
    return value and value >= 0 and value <= MAX_INDEX and value or nil -- « nan » ne passe pas non plus
end

--- Corrections du lecteur, d'après une fiche personnalisée : `card`, ses champs ; `written`, ceux que le module y a mis.
function Corrections.pick(card, written)
    local fields = {}
    for _i, field in ipairs(Cards.FIELDS) do
        local value = card[field]
        if value ~= nil and value ~= written[field] then
            if field == "authors" then
                fields[field] = authors(value)
            elseif field == "series_index" then
                fields[field] = index(value)
            else
                fields[field] = text(value, MAX[field])
            end
        end
    end
    return fields
end

--- Empreinte de ce que rend `pick`.
function Corrections.stateOf(fields)
    local parts = {}
    for _i, field in ipairs(Cards.FIELDS) do
        local value = fields[field]
        if value ~= nil then
            value = type(value) == "table" and table.concat(value, "\n") or tostring(value)
            table.insert(parts, field .. ":" .. #value .. ":" .. value)
        end
    end
    return sha2.md5(table.concat(parts, "\n"))
end

-- nil si le fichier ne se lit pas.
local function read(file)
    local data = DocSettings.openSettingsFile(file).data
    if type(data.custom_props) ~= "table" then return end
    return Corrections.pick(data.custom_props, type(data[Cards.MARK]) == "table" and data[Cards.MARK] or {})
end

--- Livres dont les corrections ne sont pas celles que le serveur a déjà. Mêmes arguments et résultats que
--- `Highlights.changed` ; `read()` rend les corrections du livre.
function Corrections.changed(files, states, known)
    local kept, dirty, groups, order = {}, false, {}, {}
    for _i, file in ipairs(files) do
        local group = groups[file.id]
        if not group then
            group = { book = file.md5, state = NONE, read = function() return {} end }
            groups[file.id] = group
            table.insert(order, group)
        end
        local custom = DocSettings:findCustomMetadataFile(file.path)
        local attr = custom and lfs.attributes(custom)
        if attr then
            local entry = known[custom]
            if type(entry) ~= "table" or entry.size ~= attr.size or entry.date ~= attr.modification then
                local ok, fields = pcall(read, custom)
                if not ok or not fields then logger.warn("elzevir: corrections illisibles :", custom, fields) end
                -- Faux : illisible, inutile d'y revenir tant qu'il ne change pas.
                entry = { size = attr.size, date = attr.modification, state = ok and fields and Corrections.stateOf(fields) or false }
                dirty = true
            end
            kept[custom] = entry
            group.unreadable = group.unreadable or not entry.state
            if group.state == NONE and entry.state then
                group.state, group.read = entry.state, function() return read(custom) end
            end
        end
    end
    for custom in pairs(known) do dirty = dirty or not kept[custom] end

    local changed = {}
    for _i, group in ipairs(order) do
        -- Jamais corrigé et inconnu du serveur : rien à dire.
        if not group.unreadable and group.state ~= (states[group.book] or NONE) then table.insert(changed, group) end
    end
    return changed, kept, dirty
end

--- Livre de `changed` écrit en JSON, nil s'il ne se lit plus.
function Corrections.encode(book)
    local ok, fields = pcall(book.read)
    if not ok or not fields then return end
    -- Relu : l'état doit être celui de ce qui part.
    return ('{"book":"%s","state":"%s","fields":%s}'):format(book.book, Corrections.stateOf(fields), next(fields) and json.encode(fields) or "{}")
end

return Corrections
