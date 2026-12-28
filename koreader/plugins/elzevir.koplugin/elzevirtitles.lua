--[[
Titre et auteurs des livres proposés à l'envoi (`elzevirimport.lua`).

COMMENT ÇA MARCHE
  · Dans l'ordre : la fiche corrigée à la main (« Informations sur le livre »), celle que KOReader a gardée à la première
    ouverture, puis le fichier lui-même. À défaut, la liste montre le nom du fichier.
  · Un EPUB n'est pas ouvert avec le moteur de KOReader, lent et qu'un fichier abîmé peut arrêter : seuls ses `container.xml` et
    OPF sont lus. Le fichier peut venir de n'importe où : tout est borné.
  · Tout se passe dans un sous-processus, en un temps limité. Rien n'est écrit.
]]

local DocSettings = require("docsettings")
local ffiUtil = require("ffi/util")
local logger = require("logger")

local ComicInfo = require("elzevircomicinfo")
local Formats = require("elzevirformats")
local Zip = require("elzevirzip")

local MAX_XML = 2 * 1024 * 1024
local MAX_TITLE, MAX_NAME, MAX_AUTHORS = 300, 200, 5 -- pour l'écran
local MAX_SECONDS = 20

local Titles = {}

local function findEntry(entries, name)
    for _i, entry in ipairs(entries) do
        if entry.name == name then return entry end
    end
end

-- Attribut d'une balise, avec ou sans préfixe.
local function attribute(tag, name)
    local _quote, value = tag:match("[%s:]" .. name .. "%s*=%s*([\"'])(.-)%1")
    return value
end

local function withoutComments(xml)
    return (xml:gsub("<!%-%-.-%-%->", ""))
end

--- Titre et auteurs (liste) d'un document OPF ; nil pour ce qui manque.
function Titles.parseOpf(data)
    local xml = withoutComments(ComicInfo.decode(data))
    local start = xml:find("<[%w_%-]*:?metadata[%s>]")
    local stop = start and xml:find("</[%w_%-]*:?metadata%s*>", start)
    if not stop then return end
    xml = xml:sub(start, stop - 1)
    local function elements(name)
        local position = 1
        return function()
            while true do
                local from, to, tag = xml:find("<([%w_%-]*:?" .. name .. "[^>]*)>", position)
                if not from then return end
                position = to + 1
                -- « <dc:title/> » est vide ; « <dc:titlepage> » est autre chose.
                if tag:find("^[%w_%-]*:?" .. name .. "%f[%s%z/]") and tag:sub(-1) ~= "/" then
                    local text = xml:match("^(.-)</", position)
                    if text then return tag, (text:gsub("<!%[CDATA%[(.-)%]%]>", function(raw) return (raw:gsub("&", "&amp;")) end)) end
                end
            end
        end
    end
    local title
    for _tag, text in elements("title") do title = title or ComicInfo.clean(text, MAX_TITLE) end
    local authors, others = {}, {}
    for tag, text in elements("creator") do
        local name, role = ComicInfo.clean(text, MAX_NAME), attribute(tag, "role")
        if name then table.insert((not role or role == "aut") and authors or others, name) end
    end
    return title, #authors > 0 and authors or #others > 0 and others or nil
end

local function readEpub(path)
    local file = io.open(path, "rb")
    if not file then return end
    local ok, title, authors = pcall(function()
        local entries = Zip.entries(file)
        local container = entries and findEntry(entries, "META-INF/container.xml")
        local xml = container and Zip.extract(file, container, MAX_XML)
        if not xml then return end
        local tag = withoutComments(ComicInfo.decode(xml)):match("<[%w_%-]*:?rootfile%s[^>]*>")
        local name = tag and attribute(tag, "full%-path")
        local package = name and findEntry(entries, ComicInfo.clean(name, 1000))
        local data = package and Zip.extract(file, package, MAX_XML)
        if data then return Titles.parseOpf(data) end
    end)
    file:close()
    if not ok then error(title, 0) end
    return title, authors
end

local function text(value)
    return type(value) == "string" and value:find("%S") and value or nil
end

-- « Ana Un\nBob Deux » → liste.
local function names(value)
    local list = {}
    for name in (text(value) or ""):gmatch("[^\r\n]+") do
        if name:find("%S") then table.insert(list, name) end
    end
    return #list > 0 and list or nil
end

-- Champs d'une fiche de KOReader ; jamais `DocSettings:open`, qui efface les fiches qu'il juge abîmées.
local function readCard(file, key)
    local props = file and DocSettings.openSettingsFile(file).data[key]
    if type(props) == "table" then return props.title, props.authors end
end

--- Titre et auteurs d'un livre : { title, authors = « Ana Un, Bob Deux » }, sans ce qui n'est pas trouvé.
function Titles.of(path)
    local title, authors
    local function complete(get)
        if title and authors then return end
        local ok, found_title, found_authors = pcall(get)
        if not ok then return logger.info("elzevir: titre illisible :", path, found_title) end
        title = title or text(found_title)
        authors = authors or type(found_authors) == "table" and found_authors or names(found_authors)
    end
    complete(function() return readCard(DocSettings:findCustomMetadataFile(path), "custom_props") end)
    complete(function() return readCard(DocSettings:findSidecarFile(path), "doc_props") end)
    complete(function()
        if Formats.of(path).id == "epub" then return readEpub(path) end
        local data = ComicInfo.read(path)
        local card = data and ComicInfo.parse(data)
        if card then return card.title, card.authors end
    end)
    if authors and #authors > MAX_AUTHORS then authors = { unpack(authors, 1, MAX_AUTHORS) } authors[MAX_AUTHORS + 1] = "…" end
    return { title = title, authors = authors and table.concat(authors, ", ") or nil }
end

--- Dans un sous-processus. Empreinte → titre et auteurs, pour les livres lus dans le temps imparti.
function Titles.read(files)
    local found, stop = {}, os.time() + MAX_SECONDS
    for _i, file in ipairs(files) do
        if os.time() > stop then break end
        found[file.md5] = Titles.of(file.path)
    end
    return found
end

--- Titre à défaut : le nom du fichier.
function Titles.fromName(file)
    return ((file.name:match("([^/]+)$") or file.name):gsub("%.[^.]*$", ""))
end

--- Reporte dans `files` ce que rend `read`, et les trie par titre.
function Titles.apply(files, found)
    for _i, file in ipairs(files) do
        local card = found[file.md5] or {}
        file.title, file.authors = card.title, card.authors
    end
    table.sort(files, function(a, b)
        local first, second = a.title or Titles.fromName(a), b.title or Titles.fromName(b)
        if ffiUtil.strcoll(first, second) then return true end
        return not ffiUtil.strcoll(second, first) and a.name < b.name
    end)
end

return Titles
