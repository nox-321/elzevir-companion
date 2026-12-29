--[[
Livres marqués lus et notes données sur le site d'Elzevir, reportés dans KOReader. Le texte d'un avis ne revient jamais.
Contrat : `docs/COMPANION.md` du serveur, « Shelves, read books and ratings ». Demande : `elzevirsite.lua`.

COMMENT ÇA MARCHE
  · Ils vont dans la fiche du livre, sous `summary` (`status`, `rating`), par la fonction de KOReader ; pour le livre ouvert,
    en mémoire : KOReader l'écrit à la fermeture.
  · « Lu » : une seule fois par marquage (`settings/elzevir-marques.lua` retient sa date), et jamais si l'état a été changé ici depuis.
  · Note : seulement si celle de la liseuse est encore la dernière envoyée. Sinon elle est plus récente, et partira.
  · Fiche illisible : rien n'est écrit, `DocSettings:open` l'effacerait.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local ffiUtil = require("ffi/util")
local logger = require("logger")
local DocSettings = require("docsettings")

local Highlights = require("elzevirhighlights")

local Marks = {}

local function ratingOf(summary)
    local rating = summary.rating
    return type(rating) == "number" and rating >= 1 and rating <= 5 and rating or nil
end

-- Vrai si « lu », marqué sur le site à `read_at`, est plus récent que l'état de la liseuse.
local function isReadNewer(summary, read_at)
    if summary.status == "complete" then return false end
    local day, modified = os.date("%Y-%m-%d", read_at), type(summary.modified) == "string" and summary.modified or ""
    if modified == day then return summary.status == nil or summary.status == "new" or summary.status == "reading" end
    return modified < day
end

--- Change `summary` d'après `mark` ({ read_at, rating = { set, was } }). `applied` : date du dernier « lu » déjà reporté.
--- Renvoie les champs changés : { status, rating }, vide s'il n'y en a pas.
function Marks.merge(summary, mark, applied)
    local changes = {}
    if mark.read_at and mark.read_at > (applied or 0) and isReadNewer(summary, mark.read_at) then
        summary.status, changes.status = "complete", "complete"
    end
    if mark.rating and ratingOf(summary) == mark.rating.was and mark.rating.set ~= mark.rating.was then
        summary.rating, changes.rating = mark.rating.set, mark.rating.set or 0
    end
    return changes
end

-- Réglages du livre ouvert, si c'est `path`.
local function openSettings(path)
    local reader = (package.loaded["apps/reader/readerui"] or {}).instance
    local file = reader and reader.document and reader.document.file
    if file and reader.doc_settings and ffiUtil.realpath(file) == ffiUtil.realpath(path) then return reader.doc_settings end
end

-- Contenu de `summary` ; nil si la fiche est illisible.
local function readSummary(path)
    local sidecar = Highlights.findSidecar(path)
    if not sidecar then return {} end
    local ok, data = pcall(function() return DocSettings.openSettingsFile(sidecar).data end)
    if not ok or type(data) ~= "table" or not next(data) then return end
    return type(data.summary) == "table" and data.summary or {}
end

-- Vrai si le livre a changé, nil s'il est illisible.
local function applyTo(path, mark, applied)
    local open = openSettings(path)
    local summary = open and (open:readSetting("summary") or {}) or not open and readSummary(path)
    if not summary then return end
    local changes = Marks.merge(summary, mark, applied)
    if not next(changes) then return false end
    if open then
        summary.modified = os.date("%Y-%m-%d")
        open:saveSetting("summary", summary)
    else
        require("apps/filemanager/filemanagerutil").saveSummary(path, summary)
    end
    local BookList = require("ui/widget/booklist")
    for name, value in pairs(changes) do BookList.setBookInfoCacheProperty(path, name, value) end
    if not open then BookList.resetBookInfoCache(path) end -- relue en entier à la prochaine demande
    return true
end

--- `marks` : liste de { read_at, rating = { set, was }, files = { { md5, paths } } }. Vrai si un livre a changé.
function Marks.apply(marks)
    local file = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-marques.lua")
    local read, dirty, changed = file:readSetting("read") or {}, false, false
    for _i, mark in ipairs(marks) do
        for _j, book in ipairs(mark.files) do
            local applied, known = read[book.md5], true
            for _k, path in ipairs(book.paths) do
                local ok, done = pcall(applyTo, path, mark, applied)
                if not ok then logger.warn("elzevir: état ou note non reportés :", path, done) end
                if not ok or done == nil then known = false end
                changed = changed or ok and done == true
            end
            if known and mark.read_at and mark.read_at > (applied or 0) then
                read[book.md5], dirty = mark.read_at, true
            end
        end
    end
    if dirty then
        file:saveSetting("read", read)
        file:flush()
    end
    return changed
end

return Marks
