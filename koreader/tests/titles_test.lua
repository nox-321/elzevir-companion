-- Tests des titres et auteurs des livres à envoyer. Depuis koreader : luajit tests/titles_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local function utf8(code) return code < 128 and string.char(code) or string.char(192 + math.floor(code / 64), 128 + code % 64) end
package.loaded["util"] = { unicodeCodepointToUtf8 = utf8, trim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end }
package.loaded["logger"] = { info = function() end }
package.loaded["ffi/util"] = { strcoll = function(a, b) return a:lower() < b:lower() end }
local cards = {}
package.loaded["docsettings"] = {
    findCustomMetadataFile = function(_, path) return cards[path .. ".perso"] and path .. ".perso" end,
    findSidecarFile = function(_, path) return cards[path .. ".sdr"] and path .. ".sdr" end,
    openSettingsFile = function(file)
        if cards[file] == "abîmée" then error("illisible") end
        return { data = cards[file] or {} }
    end,
    open = function() error("DocSettings:open efface des fichiers") end,
}
-- Archives simulées : nom → contenu ; la lecture des vraies est dans cards_test.lua.
local archives = {}
package.loaded["elzevirzip"] = {
    entries = function() return archives.current end,
    extract = function(_, entry) return entry.data end,
}
local Titles = require("elzevirtitles")

--- OPF

local function opf(metadata, prefix)
    prefix = prefix or ""
    return ('<?xml version="1.0"?><%spackage version="2.0"><%smetadata xmlns:dc="x">%s</%smetadata><manifest><item title="non"/></manifest></%spackage>')
        :format(prefix, prefix, metadata, prefix, prefix)
end
local function parse(...)
    local title, authors = Titles.parseOpf(opf(...))
    return (title or "-") .. "|" .. table.concat(authors or {}, "+")
end
assert(parse('<dc:title id="t">Le Phare &amp; la mer</dc:title><dc:creator>Ana Un</dc:creator>') == "Le Phare & la mer|Ana Un")
assert(parse("<dc:title>\n  Un\n  titre </dc:title>", "opf:") == "Un titre|")
assert(parse("<title>Sans préfixe</title><creator>A</creator><creator>B</creator>") == "Sans préfixe|A+B")
assert(parse("<dc:title/><dc:title> </dc:title><dc:title>Second</dc:title><dc:titlepage>x</dc:titlepage>") == "Second|")
assert(parse('<!-- <dc:title>Commenté</dc:title> --><dc:title><![CDATA[A & B]]></dc:title>') == "A & B|")
assert(parse('<dc:creator opf:role="trl">Traducteur</dc:creator><dc:creator opf:role="aut">Autrice</dc:creator>') == "-|Autrice")
assert(parse('<dc:creator opf:role="ill">Seule</dc:creator>') == "-|Seule")
assert(Titles.parseOpf("n'importe quoi") == nil and Titles.parseOpf("<metadata><dc:title>coupé") == nil and Titles.parseOpf("") == nil)
assert(#Titles.parseOpf(opf("<dc:title>" .. ("a"):rep(5000) .. "</dc:title>")) == 300)

--- Ordre des sources

local function epub(metadata)
    archives.current = {
        { name = "META-INF/container.xml", data = '<container><rootfiles><rootfile media-type="x" full-path="OEBPS/a b.opf"/></rootfiles></container>' },
        { name = "OEBPS/a b.opf", data = opf(metadata) },
    }
end
local path = os.tmpname()
os.rename(path, path .. ".epub")
path = path .. ".epub"
local function show()
    local card = Titles.of(path)
    return (card.title or "-") .. "|" .. (card.authors or "-")
end
epub("<dc:title>Fichier</dc:title><dc:creator>F</dc:creator><dc:creator>G</dc:creator>")
assert(show() == "Fichier|F, G")
cards[path .. ".sdr"] = { doc_props = { title = "Fiche", authors = "A\nB" } }
assert(show() == "Fiche|A, B")
cards[path .. ".perso"] = { custom_props = { title = "Corrigé" } }
assert(show() == "Corrigé|A, B", "un champ après l'autre")
cards[path .. ".sdr"] = { doc_props = { title = "", authors = "" } }
assert(show() == "Corrigé|F, G", "champs vides : source suivante")
cards[path .. ".perso"], cards[path .. ".sdr"] = "abîmée", { doc_props = "x" }
assert(show() == "Fichier|F, G", "fiches illisibles")
cards = {}
epub(("<dc:creator>X</dc:creator>"):rep(8))
assert(show() == "-|X, X, X, X, X, …")
for _, entries in ipairs{ {}, { { name = "META-INF/container.xml", data = "<rootfile>" } }, { { name = "META-INF/container.xml" } },
        { { name = "META-INF/container.xml", data = '<rootfile full-path="absent.opf"/>' } } } do
    archives.current = entries
    assert(show() == "-|-")
end
archives.current = nil
assert(show() == "-|-")
os.remove(path)
assert(show() == "-|-", "fichier disparu")

--- Report et tri

local files = { { md5 = "1", name = "x/zebre.epub" }, { md5 = "2", name = "b.epub" }, { md5 = "3", name = "a.epub" }, { md5 = "4", name = "c.epub" } }
Titles.apply(files, { ["2"] = { title = "Le Phare", authors = "Ana" }, ["3"] = { title = "le phare" }, ["4"] = {} })
local order = {}
for _, file in ipairs(files) do table.insert(order, file.md5) end
assert(table.concat(order) == "4321" and files[3].authors == "Ana" and Titles.fromName(files[4]) == "zebre", table.concat(order))
Titles.apply(files, {})
assert(files[1].title == nil and files[1].md5 == "3")

print("titres des livres : OK")
