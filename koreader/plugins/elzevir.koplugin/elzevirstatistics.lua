--[[
Temps de lecture par livre et par jour, lu dans la base du plugin « Statistiques de lecture » de KOReader sans jamais la
modifier. Contrat : docs/SPEC-1.2.1-NOUVEAUTES.md §4 ; envoi : `elzevirreading.lua`.

COMMENT ÇA MARCHE
  · Rien n'est lu si ce plugin ou ses statistiques sont désactivés.
  · La base n'est pas ouverte sur place : un verrou pourrait faire échouer une écriture de KOReader. Elle est copiée, avec son
    journal (`-wal`), et c'est la copie qui est lue, puis effacée. Si KOReader y écrit pendant ce temps, la copie est refaite.
  · Les jours sont ceux de l'heure locale de la liseuse. Les secondes et les pages sont celles que KOReader a retenues.
  · Une base inchangée n'est pas relue.
]]

local DataStorage = require("datastorage")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local sha2 = require("ffi/sha2")

local QUIET_S = 2 -- une base modifiée depuis moins longtemps l'est peut-être encore : les dates sont à la seconde
local TRIES = 3
local MAX_DAYS = 10000 -- par livre, limite du serveur
local FIRST_DAY = "2010-01-01" -- avant, l'horloge était déréglée
local QUERY = [[
    SELECT lower(b.md5), date(p.start_time, 'unixepoch', 'localtime') AS day, sum(p.duration), count(DISTINCT p.page)
    FROM page_stat_data p JOIN book b ON b.id = p.id_book
    WHERE p.start_time < %d AND p.duration > 0 AND length(b.md5) = 32
    GROUP BY 1, 2 HAVING day >= '%s' ORDER BY 1, 2]]

local Statistics = {}

function Statistics.isEnabled()
    local settings = G_reader_settings:readSetting("statistics")
    local disabled = G_reader_settings:readSetting("plugins_disabled")
    return not (type(settings) == "table" and settings.is_enabled == false)
        and not (type(disabled) == "table" and disabled.statistics)
end

local function databasePath()
    return DataStorage:getSettingsDir() .. "/statistics.sqlite3"
end

-- Taille et date de la base et de ses journaux ; nil si elle est absente ou vide. En second, vrai si elle est au repos.
local function stampOf(path)
    local parts, quiet = {}, true
    for _i, suffix in ipairs{ "", "-wal", "-journal" } do
        local attr = lfs.attributes(path .. suffix)
        if suffix == "" and (not attr or attr.size == 0) then return end
        table.insert(parts, attr and attr.size .. "/" .. attr.modification or "-")
        if attr and attr.size > 0 and (suffix == "-journal" or math.abs(os.time() - attr.modification) < QUIET_S) then
            quiet = false
        end
    end
    table.insert(parts, os.date("%z")) -- un autre fuseau, d'autres jours
    return table.concat(parts, " "), quiet
end

local function erase(copy)
    for _i, suffix in ipairs{ "", "-wal", "-shm", "-journal" } do os.remove(copy .. suffix) end
end

local function copyFile(from, to)
    local size = lfs.attributes(from, "size")
    return not ffiUtil.copyFile(from, to) and lfs.attributes(to, "size") == size
end

-- Copie la base au repos ; renvoie son état, nil si KOReader ne cesse d'y écrire. `patient` : attendre qu'il ait fini.
local function snapshot(path, copy, patient)
    for try = 1, patient and TRIES or 1 do
        if try > 1 then ffiUtil.sleep(QUIET_S) end
        local before, quiet = stampOf(path)
        if not before then return end
        if quiet then
            local wal = (lfs.attributes(path .. "-wal", "size") or 0) > 0
            erase(copy)
            if copyFile(path, copy) and (not wal or copyFile(path .. "-wal", copy .. "-wal")) and stampOf(path) == before then
                return before
            end
        end
    end
end

--- Jours lus de la base `path` : liste de { book, days = { { jour, secondes, pages }, … } }, dans l'ordre.
function Statistics.read(path)
    local conn = require("lua-ljsqlite3/init").open(path, "rw")
    local ok, rows = pcall(conn.exec, conn, QUERY:format(os.time() + 86400, FIRST_DAY), "i")
    conn:close()
    if not ok then error(rows, 0) end
    local books = {}
    if not rows then return books end
    for i, md5 in ipairs(rows[1]) do
        if not md5:find("[^0-9a-f]") then
            local last = books[#books]
            if not last or last.book ~= md5 then
                last = { book = md5, days = {} }
                table.insert(books, last)
            end
            -- Au-delà, les plus anciens sont déjà partis.
            if #last.days == MAX_DAYS then table.remove(last.days, 1) end
            table.insert(last.days, { rows[2][i], math.min(86400, tonumber(rows[3][i])), math.min(100000, tonumber(rows[4][i])) })
        end
    end
    return books
end

local function encodeDays(days)
    local parts = {}
    for _i, day in ipairs(days) do
        table.insert(parts, ('["%s",%.0f,%.0f]'):format(day[1], math.floor(day[2]), day[3]))
    end
    return "[" .. table.concat(parts, ",") .. "]"
end

local function isUpToDate(kept, states)
    for book, state in pairs(kept) do
        if states[book] ~= state then return false end
    end
    return true
end

--- Livres dont les jours ne sont pas ceux que le serveur a déjà. `states` : empreinte → état chez lui ; `known` : { stamp,
--- states } gardé de la dernière lecture. Renvoie une liste de { book, state, days = texte JSON }, ce qu'il faut garder, et
--- vrai si cela a changé.
function Statistics.changed(states, known, patient)
    if not Statistics.isEnabled() then return {}, known, false end
    local path = databasePath()
    local stamp = stampOf(path)
    if not stamp then return {}, known, false end
    if known.stamp == stamp and type(known.states) == "table" and isUpToDate(known.states, states) then
        return {}, known, false
    end

    local copy = DataStorage:getSettingsDir() .. "/elzevir-statistiques.tmp"
    stamp = snapshot(path, copy, patient)
    local ok, books
    if stamp then ok, books = pcall(Statistics.read, copy) end
    erase(copy)
    if not ok then
        logger.info("elzevir: statistiques non lues :", stamp and books or "base en cours d'écriture ou copie impossible")
        return {}, known, false
    end

    local changed, all = {}, {}
    for _i, book in ipairs(books) do
        local days = encodeDays(book.days)
        local state = sha2.md5(days)
        all[book.book] = state
        if states[book.book] ~= state then table.insert(changed, { book = book.book, state = state, days = days }) end
    end
    return changed, { stamp = stamp, states = all }, true
end

--- Livre de `changed` écrit en JSON.
function Statistics.encode(book)
    return ('{"book":"%s","state":"%s","days":%s}'):format(book.book, book.state, book.days)
end

return Statistics
