-- Tests des corrections faites sur la liseuse. Depuis koreader : luajit tests/corrections_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

--- Faux KOReader

local customs, attributes, opened = {}, {}, 0
package.loaded["libs/libkoreader-lfs"] = { attributes = function(path) return attributes[path] end }
package.loaded["docsettings"] = {
    findCustomMetadataFile = function(_, path) return attributes[path .. ".perso"] and path .. ".perso" end,
    openSettingsFile = function(path)
        opened = opened + 1
        return { data = customs[path] or {} }
    end,
}
package.loaded["ffi/sha2"] = { md5 = function(text) return "<" .. text .. ">" end }
package.loaded["ffi/util"] = {}
package.loaded["util"] = { fixUtf8 = function(text) return text end }
package.loaded["logger"] = { info = function() end, warn = function() end }
package.loaded["json"] = { encode = function(fields)
    local parts = {}
    for _i, key in ipairs{ "title", "authors", "series", "series_index", "language", "description" } do
        local value = fields[key]
        if value then table.insert(parts, key .. "=" .. (type(value) == "table" and table.concat(value, "+") or tostring(value))) end
    end
    return "{" .. table.concat(parts, ",") .. "}"
end }
package.loaded["datastorage"], package.loaded["luasettings"] = {}, {}
package.loaded["elzevircomicinfo"], package.loaded["elzevirformats"], package.loaded["elzevirinventory"] = {}, {}, {}

local Corrections = require("elzevircorrections")

--- Choix

local fields = Corrections.pick({ title = "Le Titre", authors = "Ana Un\nBob Deux\n", series = "Cycle", series_index = 2.5,
    language = "fr", description = "Ligne 1\nLigne 2", keywords = "a", pages = 3 }, {})
check("champs repris", fields.title == "Le Titre" and #fields.authors == 2 and fields.authors[2] == "Bob Deux" and fields.series == "Cycle"
    and fields.series_index == 2.5 and fields.language == "fr" and fields.description == "Ligne 1\nLigne 2")
check("les autres non", fields.keywords == nil and fields.pages == nil)
check("ce que le module a mis n'est pas une correction", next(Corrections.pick({ title = "A", series_index = 2 }, { title = "A", series_index = 2 })) == nil)
check("mais sa modification, si", Corrections.pick({ title = "B" }, { title = "A" }).title == "B")
check("valeurs absurdes écartées", next(Corrections.pick({ title = {}, authors = 3, series = " ", series_index = "x", language = false, description = 1 }, {})) == nil)
check("numéros impossibles", next(Corrections.pick({ series_index = -1 }, {})) == nil and next(Corrections.pick({ series_index = 0 / 0 }, {})) == nil
    and next(Corrections.pick({ series_index = 1 / 0 }, {})) == nil)
check("trop long : écarté, pas coupé", Corrections.pick({ title = ("é"):rep(501) }, {}).title == nil and Corrections.pick({ title = ("é"):rep(500) }, {}).title ~= nil)
check("trop d'auteurs", Corrections.pick({ authors = ("x\n"):rep(31) }, {}).authors == nil)
check("état sans ambiguïté", Corrections.stateOf{ title = "a" } ~= Corrections.stateOf{ series = "a" } and Corrections.stateOf{} == "<>")

--- Livres à envoyer

local function custom(path, date, props, mark)
    attributes[path .. ".perso"] = props and { size = 1, modification = date } or nil
    customs[path .. ".perso"] = props and { custom_props = props, elzevir = mark }
end
local files = { { path = "/a", md5 = "1", id = "10" }, { path = "/b", md5 = "2", id = "20" }, { path = "/a2", md5 = "3", id = "10" } }
custom("/a2", 1, { title = "Neuf" })
custom("/b", 1, { title = "Fiche" }, { title = "Fiche" })
local changed, known, dirty = Corrections.changed(files, {}, {})
check("seul le livre corrigé part, sous l'empreinte de sa première copie", #changed == 1 and changed[1].book == "1" and dirty)
check("JSON", Corrections.encode(changed[1]) == '{"book":"1","state":"<title:4:Neuf>","fields":{title=Neuf}}')
local states = { ["1"] = changed[1].state }

opened = 0
changed, known, dirty = Corrections.changed(files, states, known)
check("rien de neuf : rien de relu", #changed == 0 and opened == 0 and not dirty)

custom("/a2", 2, { title = "Plus neuf" })
changed, known = Corrections.changed(files, states, known)
check("nouvelle correction", #changed == 1 and Corrections.encode(changed[1]):find("Plus neuf", 1, true) ~= nil)

custom("/a2", 3, nil)
changed, known, dirty = Corrections.changed(files, states, known)
check("tout annulé : envoyé vide", #changed == 1 and dirty and Corrections.encode(changed[1]) == '{"book":"1","state":"<>","fields":{}}')
check("puis plus rien", #Corrections.changed(files, { ["1"] = "<>" }, known) == 0)

attributes["/a2.perso"], customs["/a2.perso"] = { size = 0, modification = 4 }, nil
check("fichier abîmé : rien, et surtout pas un retrait", #Corrections.changed(files, states, known) == 0)

custom("/a", 1, { title = "Première" })
custom("/a2", 5, { title = "Seconde" })
changed = Corrections.changed(files, {}, {})
check("deux copies corrigées : la première", #changed == 1 and Corrections.encode(changed[1]):find("Première", 1, true) ~= nil)

print(failures == 0 and "corrections : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
