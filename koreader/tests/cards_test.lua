-- Tests des fiches de bandes dessinées : lecture de ComicInfo.xml, archives abîmées, modifications manuelles.
-- Depuis koreader : luajit tests/cards_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local bit = require("bit")
local ffi = require("ffi")
local dir = os.tmpname()
os.remove(dir)
assert(os.execute("mkdir -p '" .. dir .. "'") == 0)

--- KOReader factice

ffi.cdef[[
unsigned long crc32(unsigned long, const unsigned char *, unsigned);
int uncompress(unsigned char *, unsigned long *, const unsigned char *, unsigned long);
]]
ffi.loadlib = function(name, version) return ffi.load("lib" .. name .. ".so." .. version) end
package.loaded["ffi/zlib_h"] = true

local function utf8(c)
    if c < 0x80 then return string.char(c) end
    local tail = {}
    local first = c < 0x800 and 0xC0 or c < 0x10000 and 0xE0 or 0xF0
    for _ = 1, c < 0x800 and 1 or c < 0x10000 and 2 or 3 do
        table.insert(tail, 1, string.char(bit.bor(0x80, bit.band(c, 0x3F))))
        c = bit.rshift(c, 6)
    end
    return string.char(bit.bor(first, c)) .. table.concat(tail)
end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = copy(v) end
    return result
end
package.loaded["util"] = { unicodeCodepointToUtf8 = utf8, trim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end,
    tableDeepCopy = copy }
local warnings = 0
package.loaded["logger"] = { warn = function() warnings = warnings + 1 end }
package.loaded["datastorage"] = { getSettingsDir = function() return dir end }

local disk = {} -- fichiers de réglages, par chemin
local Settings = {}
Settings.__index = Settings
function Settings:readSetting(key) return self.data[key] end
function Settings:saveSetting(key, value) self.data[key] = value end
function Settings:hasNot(key) return self.data[key] == nil end
function Settings:flush() disk[self.file] = copy(self.data) end
package.loaded["luasettings"] = { open = function(_self, file)
    return setmetatable({ file = file, data = copy(disk[file] or {}) }, Settings)
end }
local refused = false
local DocSettings = {
    findCustomMetadataFile = function(_self, path) return disk[path .. ".fiche"] and path .. ".fiche" end,
    findSidecarFile = function(_self, path) return disk[path .. ".sdr"] and path .. ".sdr" end,
    getSidecarDir = function(_self, path) return "hash-" .. (disk[path .. ".md5"] or "1") end,
    openSettingsFile = function(file)
        local settings = setmetatable({ data = copy(disk[file] or {}) }, Settings)
        settings.flushCustomMetadata = function(self, path)
            if refused then return end
            disk[path .. ".fiche"] = copy(self.data)
            return true
        end
        return settings
    end,
}
package.loaded["docsettings"] = DocSettings
local files
package.loaded["elzevirinventory"] = { scan = function() return files end }
package.loaded["libs/libkoreader-lfs"] = { attributes = function(path) return disk[path] and "file" end }
local location = "doc"
G_reader_settings = { readSetting = function() return location end }

local ComicInfo = require("elzevircomicinfo")
local Cards = require("elzevircards")

--- Archives

local function le(value, size)
    local out = {}
    for i = 1, size do
        out[i] = string.char(value % 256)
        value = math.floor(value / 256)
    end
    return table.concat(out)
end
local z = ffi.load("libz.so.1")
local function crc(data) return tonumber(z.crc32(0, data, #data)) end
-- `items` : { name, data, … } ; champs facultatifs pour mentir : size, packed, method, flags, crc, offset, raw.
local function zip(items, options)
    options = options or {}
    local body, listing = "", ""
    for _, item in ipairs(items) do
        local raw = item.raw or item.data
        local sizes = le(item.crc or crc(item.data), 4) .. le(item.packed or #raw, 4) .. le(item.size or #item.data, 4)
        local method, flags = le(item.method or 0, 2), le(item.flags or 0, 2)
        listing = listing .. "PK\1\2" .. le(20, 2) .. le(20, 2) .. flags .. method .. le(0, 4) .. sizes
            .. le(#item.name, 2) .. le(0, 6) .. le(0, 6) .. le(item.offset or #body, 4) .. item.name
        body = body .. "PK\3\4" .. le(20, 2) .. flags .. method .. le(0, 4) .. sizes .. le(#item.name, 2) .. le(0, 2)
            .. item.name .. raw
    end
    local count = options.count or #items
    return body .. listing .. "PK\5\6" .. le(0, 4) .. le(count, 2) .. le(count, 2) .. le(options.listing or #listing, 4)
        .. le(options.start or #body, 4) .. le(#(options.comment or ""), 2) .. (options.comment or "")
end
local function put(name, content)
    local path = dir .. "/" .. name
    local file = assert(io.open(path, "wb"))
    file:write(content)
    file:close()
    return path
end
local function read(items, options) return ComicInfo.read(put("essai.cbz", zip(items, options))) end

local function info(fields) return "<?xml version=\"1.0\"?>\n<ComicInfo xmlns:xsi=\"a>b\">" .. fields .. "</ComicInfo>\n" end
local XML = info("<Title>Le Phare</Title>")
local page = { name = "1.jpg", data = ("image"):rep(50) }
local function comic(extra)
    local item = { name = "ComicInfo.xml", data = XML }
    for key, value in pairs(extra or {}) do item[key] = value end
    return item
end

assert(read{ page, comic() } == XML)
assert(read({ comic(), page }, { comment = "PK\5\6 commentaire" }) == XML)
assert(read{ comic{ name = "dossier/COMICINFO.XML", data = "autre" }, comic() } == XML, "le plus proche de la racine")
assert(read{ comic{ name = "__MACOSX/ComicInfo.xml" }, page } == nil)
assert(read{ comic{ name = "MonComicInfo.xml" }, page } == nil)
assert(read{ page } == nil)
-- « Le Phare », compressé par bloc non compressé (deflate, type 0).
local stored = "\1" .. le(#XML, 2) .. le(65535 - #XML, 2) .. XML
assert(read{ comic{ method = 8, raw = stored }, page } == XML)

-- Archives hostiles ou abîmées : rien, et jamais d'erreur.
for label, items in pairs{
    crc = { comic{ crc = 1 } }, chiffrée = { comic{ flags = 1 } }, methode = { comic{ method = 14 } },
    demesuree = { comic{ size = 600 * 1024 } }, enorme = { comic{ size = 4294967295, packed = 4294967295 } },
    ["bombe : plus long qu'annoncé"] = { comic{ method = 8, raw = stored, size = 10 } },
    ["plus court qu'annoncé"] = { comic{ method = 8, raw = stored, size = 5000 } },
    deflate = { comic{ method = 8, raw = "n'importe quoi" } }, position = { comic{ offset = 4294967295 } },
    ["position fausse"] = { comic{ offset = 3 } }, vide = { comic{ data = "" } },
} do assert(read(items) == nil, label) end
assert(read({ comic() }, { count = 65535 }) == nil and read({ comic() }, { count = 9 }) == nil)
assert(read({ comic() }, { listing = 4294967295 }) == nil and read({ comic() }, { start = 4294967295 }) == nil)
assert(ComicInfo.read(dir .. "/absent.cbz") == nil and ComicInfo.read(put("essai.cbz", "")) == nil)
local whole = zip{ page, comic() }
for i = 0, #whole - 1 do ComicInfo.read(put("essai.cbz", whole:sub(1, i))) end -- coupée n'importe où
for i = 1, #whole do ComicInfo.read(put("essai.cbz", whole:sub(1, i - 1) .. "\255" .. whole:sub(i + 1))) end

-- Seule l'entrée voulue est lue : ni les images, ni tout le fichier.
local big = put("gros.cbz", zip{ { name = "1.jpg", data = ("x"):rep(8 * 1024 * 1024) }, comic() })
local open, total = io.open, 0
io.open = function(...)
    local file = assert(open(...))
    return { seek = function(_, ...) return file:seek(...) end, close = function() file:close() end,
        read = function(_, size) total = total + size return file:read(size) end }
end
assert(ComicInfo.read(big) == XML and total < 70000, "octets lus : " .. total)
io.open = open

--- Fiche

local function parse(fields) return ComicInfo.parse(info(fields)) end
local card = parse([=[
  <Title> L&#39;&#xC9;toile &amp; l&apos;ombre </Title><Series>S&#233;rie</Series><Number>2,5</Number><Volume>1999</Volume>
  <Summary>Un
deux <![CDATA[<b>&amp;</b>]]></Summary><!-- <Title>Faux</Title> --><Writer>Ana Un, Bob Deux</Writer><Penciller>Bob Deux; Cy Trois</Penciller>
  <LanguageISO>fr</LanguageISO><Pages><Page Image="0"/><Title>Faux</Title></Pages><Title>Second</Title>]=])
assert(card.title == "L'Étoile & l'ombre" and card.series == "Série" and card.series_index == 2.5 and card.language == "fr")
assert(card.description == "Un\ndeux <b>&amp;</b>", card.description)
assert(card.authors == "Ana Un\nBob Deux\nCy Trois")
card = parse("<Title/><Series>S</Series><Volume>3</Volume>")
assert(card.title == nil and card.series_index == 3 and card.authors == nil)
assert(parse("<Series>S</Series><Volume>2005</Volume>").series_index == nil and parse("<Number>4</Number>").series_index == nil)
assert(parse("<Series>S</Series><Number>1e9</Number>").series_index == nil)
assert(parse("<Title>" .. ("é"):rep(900) .. "</Title>").title == ("é"):rep(500))
assert(parse("<Title>a\0\7b&#0;&#xD800;&lol;</Title>").title:find("^ab"))
assert(next(parse("")) == nil)
assert(ComicInfo.parse("<ns:ComicInfo><ns:Title>Oui</ns:Title></ns:ComicInfo>").title == "Oui")
assert(ComicInfo.parse("<ComicInfo><Title>\233t\233</Title></ComicInfo>").title == "été", "latin-1")
assert(ComicInfo.parse("\239\187\191" .. info("<Title>Oui</Title>")).title == "Oui")
assert(ComicInfo.parse("\255\254" .. ("<ComicInfo><Title>\233</Title></ComicInfo>"):gsub(".", "%0\0")).title == "é", "UTF-16")
for _, bad in ipairs{ "", "texte", "<a/>", "<ComicInfo>", "<ComicInfo><Title>x</ComicInfo>", "<ComicInfo></ComicInfo><a/>",
    "<!DOCTYPE a [<!ENTITY b 'c'>]><ComicInfo><Title>&b;</Title></ComicInfo>", "<ComicInfo a='", "<ComicInfo><!--",
    ("<ComicInfo>"):rep(1000) } do assert(ComicInfo.parse(bad) == nil, bad) end

--- Fiches personnalisées

local path = dir .. "/bd.cbz"
local date = 0
local function arrive(fields)
    date = date + 1
    put("bd.cbz", zip{ page, { name = "ComicInfo.xml", data = fields and info(fields) or "abîmé" } })
    files = { { path = path, name = "bd.cbz", size = 1, date = date }, { path = dir .. "/a.epub", name = "a.epub", size = 1, date = 1 } }
    return Cards.update(dir)[path]
end
local function current() return (disk[path .. ".fiche"] or {}).custom_props end
local function edit(field, value) disk[path .. ".fiche"].custom_props[field] = value end

assert(not Cards.hasRun())
assert(arrive() == nil and not current(), "ComicInfo illisible : pas de fiche")
assert(Cards.hasRun())
disk[path .. ".sdr"] = { doc_props = { keywords = "origine" } }
local shown = arrive("<Title>A</Title><Series>S</Series><Number>1</Number>")
assert(shown.title == "A" and shown.series_index == 1 and shown.authors == false)
assert(current().title == "A" and disk[path .. ".fiche"].doc_props.keywords == "origine", "copie de la fiche d'origine")

local reads, readInfo = 0, ComicInfo.read
ComicInfo.read = function(...) reads = reads + 1 return readInfo(...) end
assert(next(Cards.update(dir)) == nil and reads == 0, "livre inchangé : pas relu")

-- Corrigé dans Elzevir, puis renvoyé.
shown = arrive("<Title>B</Title><Writer>W</Writer>")
assert(current().title == "B" and current().authors == "W" and current().series == nil and shown.series == false)

-- Modifié à la main : seul ce champ est laissé.
edit("title", "Le mien")
arrive("<Title>C</Title><Writer>X</Writer>")
assert(current().title == "Le mien" and current().authors == "X")
arrive("<Title>Le mien</Title><Writer>X</Writer>")
arrive("<Title>D</Title><Writer>X</Writer>")
assert(current().title == "Le mien", "même après une valeur identique venue du serveur")
edit("authors", nil) -- « Réinitialiser »
arrive("<Title>D</Title><Writer>Y</Writer><Summary>R</Summary>")
assert(current().authors == nil and current().description == "R")
assert(arrive() == nil and current().description == "R", "ComicInfo devenu illisible : rien ne change")

-- Livre déplacé : la fiche le suit, le journal non.
disk[dir .. "/elzevir-fiches.lua"] = nil
arrive("<Title>E</Title><Summary>R2</Summary>")
assert(current().title == "Le mien" and current().description == "R2")

-- Fiche entièrement réinitialisée : KOReader la supprime.
disk[path .. ".fiche"] = nil
assert(arrive("<Title>F</Title><Summary>R3</Summary><Series>N</Series>").title == false)
assert(current().description == nil and current().series == "N", "seul un champ jamais rempli l'est")
Cards.forget(path) -- livre effacé, puis retéléchargé
disk[path .. ".fiche"] = nil
arrive("<Title>G</Title>")
assert(current().title == "G")

-- Écriture impossible : réessayé, sans prendre l'échec pour une modification manuelle.
disk[path .. ".fiche"], refused = nil, true
Cards.forget(path)
assert(arrive("<Title>H</Title>") == nil and warnings == 1)
refused = false
assert(Cards.update(dir)[path].title == "H")
edit("title", nil)
disk[path .. ".fiche"] = {}
assert(arrive("<Title>I</Title>") == nil and next(disk[path .. ".fiche"]) == nil, "fiche abîmée : pas écrasée")

-- Fiches rangées par empreinte : un livre corrigé est un nouveau livre pour KOReader.
location = "hash"
disk[path .. ".fiche"] = nil
arrive("<Title>J</Title>")
disk[path .. ".fiche"], disk[path .. ".md5"] = nil, "2"
arrive("<Title>K</Title>")
assert(current().title == "K")

files = {}
Cards.update(dir)
assert(next(disk[dir .. "/elzevir-fiches.lua"].books) == nil, "livre effacé : oublié")
files = nil
assert(next(Cards.update(dir)) == nil)

os.execute("rm -r '" .. dir .. "'")
print("fiches des bandes dessinées : OK")
