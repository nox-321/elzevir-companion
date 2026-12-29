--[[
Journal de lecture : surlignages (`elzevirhighlights.lua`), corrections des fiches (`elzevircorrections.lua`), temps de
lecture (`elzevirstatistics.lua`), notes et avis (`elzevirreviews.lua`), envoyés à Elzevir après l'inventaire. Contrats :
docs/SPEC-1.2.1-NOUVEAUTES.md §3 et §4, docs/SPEC-METADONNEES.md §1, docs/SPEC-LOT-1.6.0.md §5 bis.

COMMENT ÇA MARCHE
  · La réponse à l'inventaire dit ce qu'Elzevir a déjà de cette liseuse (`annotations`, `metadata`, `statistics` : empreinte → état).
    Seuls les livres dont l'état diffère partent. Un serveur antérieur ne le dit pas : rien n'est envoyé.
  · Pour les notes et avis, il ne le dit pas : ils partent tous, et `metadata` signale un serveur qui les accepte (1.6.0).
  · Les surlignages, les corrections, les notes et les avis ne partent que pour les livres connus d'Elzevir ; le temps de lecture, pour tous, par
    empreinte.
  · Ensuite, ce qui vient du site est demandé (`elzevirsite.lua`), si le serveur sait le donner.
  · Tout se passe dans un sous-processus. Les envois sont bornés ; ce qui n'est pas parti part à la synchronisation suivante.
  · Un échec va dans crash.log et ne change pas le résultat de la synchronisation.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local logger = require("logger")

local Corrections = require("elzevircorrections")
local Highlights = require("elzevirhighlights")
local Net = require("elzevirnet")
local Reviews = require("elzevirreviews")
local Site = require("elzevirsite")
local Statistics = require("elzevirstatistics")
local Task = require("elzevirtask")

local BATCH_BYTES, BATCH_BOOKS = 1024 * 1024, 1000
local MAX_REQUESTS = 20 -- par synchronisation et par sorte

local Reading = {}

-- Envoie `books` en plusieurs fois s'il le faut. Faux s'il est inutile de continuer. `on_received` : appelée avec les livres
-- de chaque envoi accepté.
local function post(path, books, encode, account, identity, on_received)
    local parts, batch, size, requests = {}, {}, 0, 0
    local function flush()
        if #parts == 0 then return true end
        local body = ('{"format":1,"device_id":"%s","books":[%s]}'):format(identity.device_id, table.concat(parts, ","))
        local sent = batch
        parts, batch, size, requests = {}, {}, 0, requests + 1
        local code = Net.request("PUT", account.address .. path, body,
            { Authorization = Net.basicAuth(account.username, account.password) })
        if code ~= 200 then logger.info("elzevir: journal de lecture non envoyé :", path, code or "pas de réponse") end
        if code == 200 and on_received then on_received(sent) end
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
            table.insert(batch, book)
            size = size + #text + 1
        end
    end
    return flush()
end

--- Dans un sous-processus. `sent` : résultat de `Inventory.send`. `patient` : attendre que KOReader ait fini d'écrire ses
--- statistiques ; sinon elles partiront la fois suivante. `options` : { corrections = envoyer aussi celles des fiches, site =
--- voir `Site.options` }. Renvoie ce qui est à donner à `Site.receive`, nil s'il n'y a rien.
function Reading.send(account, identity, sent, patient, options)
    local data = sent.code == 200 and sent.data
    if not data or not identity.device_id or not sent.known_files then return end
    if type(data.annotations) ~= "table" or type(data.statistics) ~= "table" then return end

    local cache = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-lectures.lua")
    local function step(name, path, find, encode, received)
        local ok, books, kept, dirty = pcall(find, cache:readSetting(name) or {})
        if not ok then
            logger.warn("elzevir: journal de lecture illisible :", name, books)
            return true
        end
        if dirty then
            cache:saveSetting(name, kept)
            cache:flush()
        end
        return post(path, books, encode, account, identity, received and function(sent_books)
            if not received(sent_books, kept) then return end
            cache:saveSetting(name, kept)
            cache:flush()
        end)
    end
    -- Sans savoir ce que le serveur accepte, les surlignages partiraient tous, sous une forme puis sous l'autre.
    local features = Site.features(account)
    if not features then return end
    local result = {}
    if options.site then
        Site.sendPositions(account, identity, features, options.site.positions or {}, result)
        Site.fetchHighlights(account, identity, features, options.site, result)
    end
    local go_on = step("annotations", "/device/annotations", function(known)
        return Highlights.changed(sent.known_files, data.annotations, known, features.highlights)
    end, Highlights.encode)
    if go_on and options.corrections and type(data.metadata) == "table" then
        go_on = step("metadata", "/device/metadata", function(known)
            return Corrections.changed(sent.known_files, data.metadata, known)
        end, Corrections.encode)
    end
    if not go_on then return result end
    go_on = step("statistics", "/device/statistics", function(known)
        return Statistics.changed(data.statistics, known, patient)
    end, Statistics.encode)
    if not go_on or type(data.metadata) ~= "table" then return result end
    go_on = step("reviews", "/device/reviews", function(known)
        return Reviews.list(sent.known_files, known)
    end, Reviews.encode, Reviews.received)
    if go_on and options.site then Site.fetch(account, identity, sent.known_files, features, options.site, result) end
    return result
end

local running -- annule l'envoi en cours

--- Abandonne l'envoi en cours, s'il y en a un.
function Reading.cancel()
    if running then running() end
    running = nil
end

--- Envoie sans attendre ni rien afficher. `callback` reçoit ce qui vient du site.
function Reading.start(account, identity, sent, options, callback)
    Reading.cancel()
    if sent.code ~= 200 then return end
    running = Task.run(function()
        return { site = Reading.send(account, identity, sent, true, options) }
    end, function(result)
        running = nil
        if result and result.site then callback(result.site) end
    end)
end

return Reading
