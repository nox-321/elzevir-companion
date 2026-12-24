--[[
Fiche contenue dans un CBZ : lecture de son `ComicInfo.xml`, que KOReader ignore. Mêmes règles que le serveur Elzevir
(docs/SPEC-CBZ.md, lot 5).

COMMENT ÇA MARCHE
  · Seuls la fin de l'archive (liste des fichiers) et `ComicInfo.xml` sont lus, jamais les images.
  · Le fichier peut venir de n'importe où : tout est borné avant d'être lu. Au moindre doute, il n'y a pas de fiche.
  · KOReader ne donne accès qu'à `uncompress` de zlib, qui attend un en-tête et une somme de contrôle absents d'un ZIP.
    L'en-tête est ajouté ; la somme manque, mais les données sont alors déjà écrites, et le CRC du ZIP les vérifie.
]]

local bit = require("bit")
local ffi = require("ffi")
local util = require("util")

local Zip = require("elzevirzip")

local MAX_XML = 512 * 1024
local MAX_TITLE, MAX_NAME, MAX_NAMES, MAX_DESCRIPTION = 500, 200, 2000, 20000 -- en caractères
local MAX_AUTHORS = 30
local MAX_VOLUME = 1000 -- au-delà, `Volume` est l'année de la série
local MAX_DEPTH = 32

local HEADER_SIZE = 30

local ComicInfo = {}

--- Archive

--- Ce fichier d'une archive est-il un `ComicInfo.xml` ?
function ComicInfo.isCard(name)
    local dir = name:lower():match("^(.*)comicinfo%.xml$")
    return dir ~= nil and (dir == "" or dir:sub(-1) == "/") and not dir:find("__macosx/", 1, true)
end

-- Le `ComicInfo.xml` le plus proche de la racine.
local function findEntry(entries)
    local found
    for _i, entry in ipairs(entries) do
        if ComicInfo.isCard(entry.name) and (not found or #entry.name < #found.name) then found = entry end
    end
    return found
end

local function inflate(data, size)
    require("ffi/zlib_h")
    local zlib = ffi.loadlib("z", 1)
    local output, length = ffi.new("uint8_t[?]", size), ffi.new("unsigned long[1]", size)
    local input = "\120\1" .. data .. "\0\0\0\0"
    zlib.uncompress(output, length, input, #input)
    return tonumber(length[0]) == size and ffi.string(output, size) or nil
end

local function crc32(data)
    require("ffi/zlib_h")
    return tonumber(ffi.loadlib("z", 1).crc32(0, data, #data))
end

--- Contenu du `ComicInfo.xml` d'une archive ; nil s'il est absent, abîmé ou démesuré.
function ComicInfo.read(path)
    local file = io.open(path, "rb")
    if not file then return end
    local entries = Zip.entries(file)
    local entry = entries and findEntry(entries)
    local data
    if entry and bit.band(entry.flags, 1) == 0 and entry.size > 0 and entry.size <= MAX_XML and entry.packed <= 2 * MAX_XML then
        local header = Zip.readAt(file, entry.offset, HEADER_SIZE)
        if header and header:sub(1, 4) == "PK\3\4" then
            data = Zip.readAt(file, entry.offset + HEADER_SIZE + Zip.u16(header, 26) + Zip.u16(header, 28), entry.packed)
        end
    end
    file:close()
    if not data then return end
    if entry.method == 8 then
        data = inflate(data, entry.size)
    elseif entry.method ~= 0 then
        return
    end
    return data and #data == entry.size and crc32(data) == entry.crc and data or nil
end

--- XML

local function isUtf8(text)
    local at = 1
    while at <= #text do
        local _start, stop = text:find("^[%z\1-\127]+", at)
        if not stop then _start, stop = text:find("^[\194-\223][\128-\191]", at) end
        if not stop then _start, stop = text:find("^[\224-\239][\128-\191][\128-\191]", at) end
        if not stop then _start, stop = text:find("^[\240-\244][\128-\191][\128-\191][\128-\191]", at) end
        if not stop then return false end
        at = stop + 1
    end
    return true
end

local function fromUtf16(data, big_endian)
    local out, high = {}, nil
    for at = 3, #data - 1, 2 do
        local a, b = data:byte(at, at + 1)
        local unit = big_endian and a * 256 + b or b * 256 + a
        if unit >= 0xD800 and unit < 0xDC00 then
            high = unit
        else
            if high and unit >= 0xDC00 and unit < 0xE000 then
                unit = 0x10000 + (high - 0xD800) * 1024 + unit - 0xDC00
            end
            high = nil
            table.insert(out, util.unicodeCodepointToUtf8(unit))
        end
    end
    return table.concat(out)
end

-- Texte en UTF-8. Ni UTF-8 ni UTF-16 : lu comme du latin-1.
local function decode(data)
    local mark = data:sub(1, 2)
    if mark == "\255\254" or mark == "\254\255" then return fromUtf16(data, mark == "\254\255") end
    data = data:gsub("^\239\187\191", "")
    if isUtf8(data) then return data end
    return (data:gsub("[\128-\255]", function(char) return util.unicodeCodepointToUtf8(char:byte()) end))
end

local ENTITIES = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'" }

local function decodeEntities(text)
    return (text:gsub("&(#?%w+);", function(name)
        local digits, hexadecimal = name:match("^#(%d+)$"), name:match("^#[xX](%x+)$")
        local code = digits and tonumber(digits) or hexadecimal and tonumber(hexadecimal, 16)
        if code then return code > 0 and code < 0x110000 and util.unicodeCodepointToUtf8(code) or "" end
        return ENTITIES[name]
    end))
end

-- Les `max` premiers caractères.
local function cut(text, max)
    local count = 0
    for at in text:gmatch("()[%z\1-\127\194-\244]") do
        count = count + 1
        if count > max then return text:sub(1, at - 1) end
    end
    return text
end

-- Textes des enfants directs de `ComicInfo`, encore codés : nom → texte. Nil si le XML est mal formé.
local function readElements(xml)
    local values, stack, text, closed = {}, {}, nil, false
    local at = 1
    while true do
        local start = xml:find("<", at, true)
        local before = xml:sub(at, (start or 0) - 1)
        if #stack == 2 and text then
            table.insert(text, before)
        elseif #stack == 0 and before:find("%S") then
            return
        end
        if not start then break end
        local stop
        if xml:sub(start, start + 3) == "<!--" then
            _, stop = xml:find("-->", start + 4, true)
        elseif xml:sub(start, start + 8) == "<![CDATA[" then
            _, stop = xml:find("]]>", start + 9, true)
            if stop and #stack == 2 and text then
                table.insert(text, (xml:sub(start + 9, stop - 3):gsub("&", "&amp;")))
            end
        elseif xml:sub(start, start + 1) == "<?" then
            _, stop = xml:find("?>", start + 2, true)
        else
            local slash, name, last = xml:match("^<(/?)([%w_:][%w_:.-]*)()", start)
            if not name then return end -- y compris un DOCTYPE, qui ne servirait qu'à déclarer des entités
            stop = last
            while true do -- un attribut peut contenir « > »
                stop = xml:find("[\"'>]", stop)
                if not stop then return end
                local quote = xml:sub(stop, stop)
                if quote == ">" then break end
                stop = xml:find(quote, stop + 1, true)
                if not stop then return end
                stop = stop + 1
            end
            if slash == "/" then
                if stack[#stack] ~= name then return end
                if #stack == 2 and text then
                    local key = name:match("[^:]*$")
                    values[key] = values[key] or table.concat(text)
                    text = nil
                end
                stack[#stack] = nil
                closed = #stack == 0
            else
                if closed or #stack == 0 and name:match("[^:]*$") ~= "ComicInfo" or #stack >= MAX_DEPTH then return end
                if xml:sub(stop - 1, stop - 1) ~= "/" then
                    table.insert(stack, name)
                    text = #stack == 2 and {} or nil
                end
            end
        end
        if not stop then return end
        at = stop + 1
    end
    return closed and values or nil
end

--- Fiche

local function number(text)
    text = text and text:gsub(",", ".")
    local value = text and (text:find("^%d+$") or text:find("^%d+%.%d+$")) and tonumber(text)
    return value and value < 100000 and value or nil
end

--- Fiche d'un `ComicInfo.xml`, sous les noms de KOReader : { title, authors, series, series_index, language, description },
--- sans les champs absents. Nil s'il est illisible.
function ComicInfo.parse(data)
    local values = readElements(decode(data))
    if not values then return end
    local function field(name, max)
        local text = decodeEntities(cut(values[name] or "", max * 2))
        text = text:gsub("[%z\1-\8\11-\31\127]", "")
        if name ~= "Summary" then text = text:gsub("%s+", " ") end
        text = util.trim(cut(util.trim(text), max))
        return text ~= "" and text or nil
    end
    local authors, seen = {}, {}
    for _i, role in ipairs({ "Writer", "Penciller" }) do
        for name in (field(role, MAX_NAMES) or ""):gmatch("[^,;]+") do
            name = cut(util.trim(name), MAX_NAME)
            if name ~= "" and not seen[name] and #authors < MAX_AUTHORS then
                seen[name] = true
                table.insert(authors, name)
            end
        end
    end
    local series = field("Series", MAX_NAME)
    local volume = number(field("Volume", MAX_NAME))
    return {
        title = field("Title", MAX_TITLE),
        authors = #authors > 0 and table.concat(authors, "\n") or nil, -- un par ligne, comme KOReader
        series = series,
        series_index = series and (number(field("Number", MAX_NAME)) or volume and volume < MAX_VOLUME and volume) or nil,
        language = field("LanguageISO", MAX_NAME),
        description = field("Summary", MAX_DESCRIPTION),
    }
end

return ComicInfo
