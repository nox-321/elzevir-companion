--[[
Journal de lecture : surlignages (`elzevirhighlights.lua`) et temps de lecture (`elzevirstatistics.lua`), envoyés à Elzevir
après l'inventaire. Contrat : docs/SPEC-1.2.1-NOUVEAUTES.md §3 et §4.

COMMENT ÇA MARCHE
  · La réponse à l'inventaire dit ce qu'Elzevir a déjà de cette liseuse (`annotations`, `statistics` : empreinte → état).
    Seuls les livres dont l'état diffère partent. Un serveur antérieur ne le dit pas : rien n'est envoyé.
  · Les surlignages ne partent que pour les livres connus d'Elzevir ; le temps de lecture, pour tous, par empreinte.
  · Tout se passe dans un sous-processus. Les envois sont bornés ; ce qui n'est pas parti part à la synchronisation suivante.
  · Un échec va dans crash.log et ne change pas le résultat de la synchronisation.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local logger = require("logger")

local Highlights = require("elzevirhighlights")
local Net = require("elzevirnet")
local Statistics = require("elzevirstatistics")
local Task = require("elzevirtask")

local BATCH_BYTES, BATCH_BOOKS = 1024 * 1024, 1000
local MAX_REQUESTS = 20 -- par synchronisation et par sorte

local Reading = {}

-- Envoie `books` en plusieurs fois s'il le faut. Faux s'il est inutile de continuer.
local function post(path, books, encode, account, identity)
    local parts, size, requests = {}, 0, 0
    local function flush()
        if #parts == 0 then return true end
        local body = ('{"format":1,"device_id":"%s","books":[%s]}'):format(identity.device_id, table.concat(parts, ","))
        parts, size, requests = {}, 0, requests + 1
        local code = Net.request("PUT", account.address .. path, body,
            { Authorization = Net.basicAuth(account.username, account.password) })
        if code ~= 200 then logger.info("elzevir: journal de lecture non envoyé :", path, code or "pas de réponse") end
        -- 400, 413 : ces livres-là sont refusés, pas forcément les suivants.
        return code == 200 or code == 400 or code == 413
    end
    for _i, book in ipairs(books) do
        local text = encode(book)
        if text then
            if #parts == BATCH_BOOKS or #parts > 0 and size + #text > BATCH_BYTES then
                if not flush() then return false end
                if requests == MAX_REQUESTS then return true end
            end
            table.insert(parts, text)
            size = size + #text + 1
        end
    end
    return flush()
end

--- Dans un sous-processus. `sent` : résultat de `Inventory.send`. `patient` : attendre que KOReader ait fini d'écrire ses
--- statistiques ; sinon elles partiront la fois suivante.
function Reading.send(account, identity, sent, patient)
    local data = sent.code == 200 and sent.data
    if not data or not identity.device_id or not sent.known_files then return end
    if type(data.annotations) ~= "table" or type(data.statistics) ~= "table" then return end

    local cache = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-lectures.lua")
    local function step(name, path, find, encode)
        local ok, books, kept, dirty = pcall(find, cache:readSetting(name) or {})
        if not ok then
            logger.warn("elzevir: journal de lecture illisible :", name, books)
            return true
        end
        if dirty then
            cache:saveSetting(name, kept)
            cache:flush()
        end
        return post(path, books, encode, account, identity)
    end
    local go_on = step("annotations", "/device/annotations", function(known)
        return Highlights.changed(sent.known_files, data.annotations, known)
    end, Highlights.encode)
    if not go_on then return end
    step("statistics", "/device/statistics", function(known)
        return Statistics.changed(data.statistics, known, patient)
    end, Statistics.encode)
end

local running -- annule l'envoi en cours

--- Abandonne l'envoi en cours, s'il y en a un.
function Reading.cancel()
    if running then running() end
    running = nil
end

--- Envoie sans attendre ni rien afficher.
function Reading.start(account, identity, sent)
    Reading.cancel()
    if sent.code ~= 200 then return end
    running = Task.run(function()
        Reading.send(account, identity, sent, true)
        return {}
    end, function() running = nil end)
end

return Reading
