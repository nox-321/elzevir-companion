--[[
Fiches des bandes dessinées : KOReader n'affiche que le nom de fichier d'un CBZ. Le module remplit donc sa fiche
personnalisée (`custom_metadata.lua`, celle d'« Informations sur le livre ») d'après le `ComicInfo.xml` du fichier, qui
n'est pas modifié. Contrat : docs/SPEC-CBZ.md, lot 5.

COMMENT ÇA MARCHE
  · Tout CBZ nouveau ou changé du dossier de synchronisation est traité, dans un sous-processus. `settings/elzevir-fiches.lua`
    (`books` : chemin → { size, date, written, place }) retient ceux qui l'ont été ; le perdre ne coûte qu'une relecture.
  · Un champ n'est écrit que s'il contient encore ce que le module y avait mis (`written`). Sinon, il a été modifié ou
    réinitialisé à la main : il n'est plus jamais touché.
  · `written` est aussi gardé dans la fiche, sous `elzevir` : il suit le livre déplacé ou renommé. Le journal, lui, sert quand
    toute la fiche a été réinitialisée : KOReader supprime alors ce fichier.
  · Sans `ComicInfo.xml` lisible, rien ne change.
]]

local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local ComicInfo = require("elzevircomicinfo")
local Formats = require("elzevirformats")
local Inventory = require("elzevirinventory")

local Cards = {
    FIELDS = { "title", "authors", "series", "series_index", "language", "description" },
    MARK = "elzevir",
}

local function journalPath()
    return DataStorage:getSettingsDir() .. "/elzevir-fiches.lua"
end

--- Faux tant qu'aucun dossier n'a été parcouru.
function Cards.hasRun()
    return lfs.attributes(journalPath(), "mode") == "file"
end

--- Oublie un livre qui n'est plus là : retéléchargé, il sera traité comme un nouveau.
function Cards.forget(path)
    if not Cards.hasRun() then return end
    local journal = LuaSettings:open(journalPath())
    local books = journal:readSetting("books") or {}
    if not books[path] then return end
    books[path] = nil
    journal:saveSetting("books", books)
    journal:flush()
end

--- Reporte `found` dans `card`, sauf ce qui a été modifié à la main ; `written` retient ce qui vient d'ici.
--- Vrai si `card` a changé.
function Cards.merge(card, written, found)
    local changed = false
    for _i, field in ipairs(Cards.FIELDS) do
        if card[field] == written[field] then
            changed = changed or card[field] ~= found[field]
            card[field], written[field] = found[field], found[field]
        end
    end
    return changed
end

-- Fiche d'origine, dont KOReader garde une copie à côté de la fiche personnalisée.
local function originalCard(path)
    local sidecar = DocSettings:findSidecarFile(path)
    return sidecar and DocSettings.openSettingsFile(sidecar):readSetting("doc_props") or {}
end

-- Renvoie ce que le module a écrit, et la fiche à afficher si elle a changé.
local function fill(path, written)
    local data = ComicInfo.read(path)
    local found = data and ComicInfo.parse(data)
    if not found then return written end

    local file = DocSettings:findCustomMetadataFile(path)
    local settings = DocSettings.openSettingsFile(file)
    if file and not next(settings.data) then return written end -- fiche abîmée : ne pas l'écraser
    local card = settings:readSetting("custom_props") or {}
    -- Une copie : en cas d'échec, le journal doit rester tel quel.
    written = util.tableDeepCopy(settings:readSetting(Cards.MARK) or written or {})
    if not Cards.merge(card, written, found) then return written end

    if settings:hasNot("doc_props") then settings:saveSetting("doc_props", originalCard(path)) end
    settings:saveSetting("custom_props", card)
    settings:saveSetting(Cards.MARK, written)
    if not settings:flushCustomMetadata(path) then error("fiche non enregistrée") end

    local shown, original = {}, settings:readSetting("doc_props")
    -- `false` : champ à vider.
    for _i, field in ipairs(Cards.FIELDS) do shown[field] = card[field] or original[field] or false end
    return written, shown
end

--- Dans un sous-processus. Remplit les fiches des CBZ de `dir` ; renvoie celles qui ont changé : chemin → champs affichés.
function Cards.update(dir)
    local files = Inventory.scan(dir)
    if not files then return {} end
    -- Rangées par empreinte du fichier, les fiches d'un livre corrigé repartent de zéro : KOReader le croit nouveau.
    local by_hash = G_reader_settings:readSetting("document_metadata_folder") == "hash"
    local journal = LuaSettings:open(journalPath())
    local known, books, changed = journal:readSetting("books") or {}, {}, {}
    for _i, file in ipairs(files) do
        if Formats.of(file.name).id == "cbz" then
            local entry = known[file.path]
            local place = by_hash and DocSettings:getSidecarDir(file.path, "hash") or nil
            if not entry or entry.size ~= file.size or entry.date ~= file.date or entry.place ~= place then
                local ok, written, shown = pcall(fill, file.path, entry and entry.place == place and entry.written)
                if ok then
                    entry = { size = file.size, date = file.date, place = place, written = written or nil }
                    changed[file.path] = shown
                else
                    logger.warn("elzevir: fiche non remplie :", written) -- réessayé la prochaine fois
                end
            end
            books[file.path] = entry
        end
    end
    journal:saveSetting("books", books)
    journal:flush()
    return changed
end

return Cards
