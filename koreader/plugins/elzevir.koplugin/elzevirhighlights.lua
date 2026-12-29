--[[
Surlignages et notes des livres, lus dans les fichiers de KOReader sans jamais les modifier.
Contrat : docs/SPEC-1.2.1-NOUVEAUTES.md §3 ; envoi : `elzevirreading.lua`.

COMMENT ÇA MARCHE
  · Ils sont dans la fiche du livre (`metadata.epub.lua`), liste `annotations` ; pour le livre ouvert, en mémoire.
  · `DocSettings:open` n'est pas utilisé : il efface les fiches qu'il juge abîmées.
  · Un signet simple est ignoré. Un signet annoté est envoyé sans le texte que KOReader lui donne (« dans tel chapitre »).
  · Dans le doute (fiche absente ou illisible, surlignages d'une ancienne version de KOReader pas encore convertis, ce
    qu'il fait à l'ouverture du livre), rien n'est envoyé : une liste vide effacerait les citations d'Elzevir.
  · L'état de chaque fiche est gardé selon sa taille et sa date, pour ne pas toutes les relire.
]]

local DocSettings = require("docsettings")
local ffiUtil = require("ffi/util")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local sha2 = require("ffi/sha2")
local util = require("util")

-- Limites du serveur, en caractères.
local MAX_TEXT, MAX_CHAPTER, MAX_PAGE = 20000, 500, 20
local MAX_ANNOTATIONS = 5000
local MAX_POSITION, MAX_COLOR, MAX_ID = 1000, 20, 64
local MAX_BYTES = 3 * 1024 * 1024 -- d'un livre ; le serveur accepte des envois de 4 Mo

local Highlights = {}

--- Texte lisible par le serveur, d'au plus `max` caractères ; nil s'il est vide. Un caractère hors du plan de base
--- (4 octets) compte double, comme chez lui.
function Highlights.clean(text, max)
    if type(text) ~= "string" then return end
    text = util.fixUtf8(text:sub(1, max * 4), "?"):gsub("[%z\1-\8\11-\31\127]", "")
    local count = 0
    for position, byte in text:gmatch("()([^\128-\191])") do
        count = count + (byte:byte() >= 240 and 2 or 1)
        if count > max then
            text = text:sub(1, position - 1)
            break
        end
    end
    return text:find("%S") and text or nil
end

-- « 2026-03-01 21:00:00 », nil si la date n'existe pas.
local function cleanDate(text)
    if type(text) ~= "string" then return end
    local year, month, day, hour, minute, second = text:match("^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d):(%d%d)$")
    if not year or tonumber(hour) > 23 or tonumber(minute) > 59 or tonumber(second) > 59 then return end
    local time = os.time{ year = tonumber(year), month = tonumber(month), day = tonumber(day), hour = 12 }
    return time and os.date("%Y-%m-%d", time) == text:sub(1, 10) and text or nil
end

-- Position d'un livre EPUB. Celle d'un PDF est un tableau : le site n'en fait rien.
local function position(value)
    return type(value) == "string" and #value <= MAX_POSITION and value or nil
end

--- Citations à envoyer, d'après la liste `annotations` de KOReader. `located` : avec leur place, leur aspect et leur
--- identifiant s'ils viennent du site ; un serveur antérieur à la 1.6.1 les refuserait.
function Highlights.pick(annotations, located)
    local picked = {}
    for _i, item in ipairs(annotations) do
        local text = item.drawer and Highlights.clean(item.text, MAX_TEXT) or nil
        local note = Highlights.clean(item.note, MAX_TEXT)
        if (text or note) and #picked < MAX_ANNOTATIONS then
            local page = item.pageref or item.pageno
            local pos0, pos1 = position(item.pos0), position(item.pos1)
            if not pos0 or not pos1 then pos0, pos1 = not item.drawer and position(item.page) or nil, nil end
            table.insert(picked, {
                pos0 = located and pos0 or nil,
                pos1 = located and pos1 or nil,
                color = located and pos0 and Highlights.clean(item.color, MAX_COLOR) or nil,
                drawer = located and pos0 and Highlights.clean(item.drawer, MAX_COLOR) or nil,
                id = located and Highlights.clean(item.elzevir_id, MAX_ID) or nil,
                text = text,
                note = note,
                chapter = Highlights.clean(item.chapter, MAX_CHAPTER),
                page = page and Highlights.clean(tostring(page), MAX_PAGE),
                created_at = cleanDate(item.datetime),
            })
        end
    end
    return picked
end

local FIELDS = { "text", "note", "chapter", "page", "created_at" }
local LOCATED_FIELDS = { "text", "note", "chapter", "page", "created_at", "pos0", "pos1", "color", "drawer", "id" }

--- Empreinte d'une liste rendue par `pick`. `located` la change toujours : le serveur reçoit alors tout une fois de plus.
function Highlights.stateOf(picked, located)
    local parts = {}
    for _i, item in ipairs(picked) do
        for _j, key in ipairs(located and LOCATED_FIELDS or FIELDS) do
            local value = item[key]
            table.insert(parts, value and #value .. ":" .. value or "-")
        end
    end
    return sha2.md5(table.concat(parts, "\n"))
end

--- Fiche la plus récente d'un livre et ses attributs ; nil s'il n'a jamais été ouvert.
function Highlights.findSidecar(path)
    local locations = { "doc", "dir" }
    if DocSettings.isHashLocationEnabled() then table.insert(locations, "hash") end
    local found, found_attr
    for _i, location in ipairs(locations) do
        local file = DocSettings:getSidecarDir(path, location) .. "/" .. DocSettings.getSidecarFilename(path)
        local attr = lfs.attributes(file)
        if attr and attr.mode == "file" and (not found or attr.modification > found_attr.modification) then
            found, found_attr = file, attr
        end
    end
    return found, found_attr
end

-- Annotations du livre ouvert : plus à jour que sa fiche, écrite à la fermeture.
local function openBook()
    local reader = (package.loaded["apps/reader/readerui"] or {}).instance
    local file = reader and reader.document and reader.document.file
    local annotations = reader and reader.annotation and reader.annotation.annotations
    if file and type(annotations) == "table" then return ffiUtil.realpath(file), annotations end
end

local function readSidecar(sidecar, located)
    local annotations = DocSettings.openSettingsFile(sidecar).data.annotations
    if type(annotations) ~= "table" then return end
    local ok, picked = pcall(Highlights.pick, annotations, located)
    if ok then return picked end
    logger.warn("elzevir: surlignages illisibles :", sidecar, picked)
end

--- Livres dont les citations ne sont pas celles que le serveur a déjà. `files` : fichiers connus du serveur, liste de
--- { path, md5, id } ; `states` : empreinte → état chez lui ; `known` : états gardés, fiche → { size, date, state }.
--- Renvoie une liste de { book, state, read }, les états à garder, et vrai s'ils ont changé. `read()` rend les citations de
--- toutes les copies du livre, nil si l'une ne se lit plus. `located` : voir `pick`.
function Highlights.changed(files, states, known, located)
    located = located or nil
    local open_path, open_annotations = openBook()
    local kept, dirty, groups, order = {}, false, {}, {}
    for _i, file in ipairs(files) do
        local state, read
        if open_path and ffiUtil.realpath(file.path) == open_path then
            local ok, picked = pcall(Highlights.pick, open_annotations, located)
            state, read = ok and Highlights.stateOf(picked, located), function() return picked end
        else
            local sidecar, attr = Highlights.findSidecar(file.path)
            if sidecar then
                local entry = known[sidecar]
                if type(entry) ~= "table" or entry.size ~= attr.size or entry.date ~= attr.modification
                        or entry.located ~= located then
                    local picked = readSidecar(sidecar, located)
                    -- Faux : illisible, inutile d'y revenir tant qu'elle ne change pas.
                    entry = { size = attr.size, date = attr.modification, located = located,
                        state = picked and Highlights.stateOf(picked, located) or false }
                    dirty = true
                end
                kept[sidecar] = entry
                state, read = entry.state, function() return readSidecar(sidecar, located) end
            end
        end
        if state ~= nil then
            local group = groups[file.id]
            if not group then
                group = { book = file.md5, copies = {} }
                groups[file.id] = group
                table.insert(order, group)
            end
            group.unreadable = group.unreadable or not state
            table.insert(group.copies, { state = state, read = read })
        end
    end
    for sidecar in pairs(known) do dirty = dirty or not kept[sidecar] end

    local changed = {}
    for _i, group in ipairs(order) do
        if not group.unreadable then
            local list = {}
            for _j, copy in ipairs(group.copies) do table.insert(list, copy.state) end
            local state = #list == 1 and list[1] or sha2.md5(table.concat(list))
            if states[group.book] ~= state then
                table.insert(changed, { book = group.book, state = state, read = function()
                    local all = {}
                    for _j, copy in ipairs(group.copies) do
                        local picked = copy.read()
                        if not picked then return end
                        for _k, item in ipairs(picked) do table.insert(all, item) end
                    end
                    return all
                end })
            end
        end
    end
    return changed, kept, dirty
end

--- Livre de `changed` écrit en JSON, nil s'il ne se lit plus.
function Highlights.encode(book)
    local list = book.read()
    if not list then return end
    local parts, size = {}, 0
    for _i, item in ipairs(list) do
        local text = json.encode(item)
        size = size + #text + 1
        if size > MAX_BYTES or #parts == MAX_ANNOTATIONS then
            logger.warn("elzevir: trop de surlignages, la fin n'est pas envoyée :", book.book)
            break
        end
        table.insert(parts, text)
    end
    return ('{"book":"%s","state":"%s","annotations":[%s]}'):format(book.book, book.state, table.concat(parts, ","))
end

return Highlights
