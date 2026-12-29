--[[
Reprise d'un EPUB entre la liseuse et le lecteur du site, par le texte du début de la page : les deux ne numérotent pas les
positions de la même façon. Contrat : `docs/COMPANION.md` du serveur, « Resuming an EPUB ».

COMMENT ÇA MARCHE
  · « Synchronisation de la progression » de KOReader fait tout le reste : quand envoyer, quand demander, avancer ou reculer, avec ou
    sans question. Ce module complète seulement les deux demandes de son client (`KOSyncClient`).
  · Envoi : le texte à la position que KOReader envoie part juste après elle, dans un sous-processus. Il est gardé dans
    `settings/elzevir-positions.lua` jusqu'à ce que le serveur l'ait : à la mise en veille ou sans réseau, il part à l'envoi suivant ou à la
    synchronisation.
  · Reprise : si le site a une position plus récente que toutes les autres, elle remplace la réponse donnée à KOReader, une fois retrouvée
    dans le livre. La position convertie par le serveur sert si le texte y est bien ; sinon le texte est cherché : même
    chapitre d'abord, puis le pourcentage le plus proche.
  · Rien de sûr : la page ne bouge pas. Le pourcentage est proposé, une fois.
  · Autre serveur de progression, PDF ou bande dessinée : rien n'est changé.
]]

local DataStorage = require("datastorage")
local Event = require("ui/event")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local util = require("util")

local Dialog = require("elzevirdialog")
local Identity = require("elzevirdevice")
local Site = require("elzevirsite")
local Task = require("elzevirtask")
local Text = require("elzevirtext")
local t = require("elzevirlang").t

local LENGTH = 200       -- caractères du début de la page, sans les espaces
local MAX_LENGTH = 1000  -- limite du serveur, espaces compris
local WORDS_STEP, MAX_WORDS = 20, 400
local MAX_HITS = 200
local MAX_KEPT = 200     -- livres en attente d'envoi
local DISABLED = 3       -- `SYNC_STRATEGY.DISABLE` de KOReader
-- Morceaux cherchés du texte sans espaces : { début, longueur }. Les premiers mots ; plus loin aussi, car la recherche de KOReader ne
-- passe ni une mise en forme ni un paragraphe.
local WINDOWS = { { 0, 24 }, { 0, 12 }, { 12, 14 }, { 26, 14 }, { 45, 14 }, { 80, 14 } }
-- Ce que `Text.normalize` confond.
local VARIANTS = { ["'"] = "['‘’‛′ʼ]", ['"'] = '["“”„‟«»″]', ["-"] = "[-‐‑‒–—―]", ["."] = "[.…]" }

local Positions = {}

local current   -- livre ouvert : { app, ui, md5, interactive }
local features  -- du serveur `features_of`
local features_of
local offered = {} -- pourcentages déjà proposés : empreinte → date

--- Texte

--- Texte du livre à partir de `from`, d'au moins `LENGTH` caractères sans les espaces s'il en reste assez ; nil s'il n'y en a pas.
function Positions.textAt(document, from)
    local to, text = from, nil
    for _i = 1, MAX_WORDS / WORDS_STEP do
        local before = to
        for _j = 1, WORDS_STEP do to = document:getNextVisibleWordEnd(to) or to end
        if to == before then break end
        text = document:getTextFromXPointers(from, to) or text
        if text and Text.length(Text.normalize(text)) >= LENGTH then break end
    end
    if text and text:find("%S") then return Text.head(util.fixUtf8(text, "?"), MAX_LENGTH) end
end

local function fragmentOf(xpointer)
    return tonumber(xpointer:match("DocFragment%[(%d+)%]"))
end

-- Expression qui trouve `text`, normalisé, quels que soient les espaces du livre.
local function patternOf(text)
    local parts = {}
    for char in text:gsub("%.%.%.", "…"):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        table.insert(parts, char == "…" and "(?:…|\\.\\.\\.)" or VARIANTS[char] or (char:gsub("^[%^%$%\\%*%+%?%(%)%[%]{}|/]$", "\\%0")))
    end
    return table.concat(parts, "\\s*")
end

-- Le site n'envoie pas toujours les espaces : le texte est cherché sans eux.
local function search(document, position)
    local wanted = Text.normalize(position.text)
    local best, best_distance
    for _i, window in ipairs(WINDOWS) do
        local rest = wanted:sub(#Text.head(wanted, window[1]) + 1)
        local pattern = Text.agree(rest, rest) and patternOf(Text.head(rest, window[2])) -- assez long
        local hits = pattern and document:findAllText(pattern, false, 0, MAX_HITS, true) or {}
        for _j, hit in ipairs(hits) do
            local text = Positions.textAt(document, hit.start)
            if text and Text.agree(Text.normalize(text), rest) then
                local distance = math.abs(document:getPageFromXPointer(hit.start) / document:getPageCount() - position.percentage)
                if position.fragment and fragmentOf(hit.start) ~= position.fragment then distance = distance + 1 end
                if not best or distance < best_distance then best, best_distance = hit.start, distance end
            end
        end
        -- Trouvé dans un autre chapitre seulement : le bon passage est peut-être coupé, essayer plus loin.
        if best and best_distance < 1 then break end
    end
    return best
end

--- Place de `position` (réponse du serveur) dans ce livre ; nil si rien n'est sûr.
function Positions.locate(document, position)
    local progress = position.progress
    if progress and document:isXPointerInDocument(progress) then
        if not position.text then return progress end -- le serveur ne donne une position convertie que s'il en est certain
        local text = Positions.textAt(document, progress)
        if text and Text.agree(Text.normalize(text), Text.normalize(position.text)) then return progress end
    end
    if not position.text then return end
    local ok, found = pcall(search, document, position)
    if document.clearSelection then document:clearSelection() end
    if ok then return found end
    logger.warn("elzevir: recherche de la position impossible", found)
end

--- Envoi

local function openFile()
    return LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-positions.lua")
end

--- Positions pas encore reçues par le serveur : liste de { book, progress, percentage, text }.
function Positions.pending()
    local list = {}
    for md5, position in pairs(openFile():readSetting("pending") or {}) do
        table.insert(list, { book = md5, progress = position.progress, percentage = position.percentage, text = position.text })
    end
    return list
end

--- Le serveur a reçu `sent`. Une position changée depuis reste à envoyer.
function Positions.received(sent)
    local file = openFile()
    local pending = file:readSetting("pending") or {}
    for _i, position in ipairs(sent) do
        local kept = pending[position.book]
        if kept and kept.progress == position.progress then pending[position.book] = nil end
    end
    file:saveSetting("pending", pending)
    file:flush()
end

local function remember(percentage)
    local ui = current.ui
    local progress = ui.rolling:getLastProgress()
    if type(progress) ~= "string" then return end
    -- À `progress` même : c'est le début de la page, sauf juste après un saut au milieu d'une page.
    local text = Positions.textAt(ui.document, progress)
    if not text then return end
    local file = openFile()
    local pending = file:readSetting("pending") or {}
    if not pending[current.md5] and util.tableSize(pending) >= MAX_KEPT then pending = {} end -- jamais reçues : le serveur n'en veut pas
    pending[current.md5] = { progress = progress, percentage = percentage or ui.rolling:getLastPercent(), text = text }
    file:saveSetting("pending", pending)
    file:flush()
end

-- Le client de KOReader s'adresse-t-il au compte d'Elzevir ? Rend ce compte.
local function accountOf(client, username)
    local account = current and current.app:account()
    local address = type(client.custom_url) == "string" and client.custom_url:gsub("/+$", "")
    return account and address == account.address and username == account.username and account or nil
end

local function send(account, app)
    local list = Positions.pending()
    if #list == 0 then return end
    local identity, known = Identity.fields(app.state), features_of == account.address and features or nil
    Task.run(function()
        local having = known or Site.features(account)
        local result = { features = having }
        if having then Site.sendPositions(account, identity, having, list, result) end
        return result
    end, function(result)
        if not result then return end
        features, features_of = result.features, account.address
        if result.positions then Positions.received(result.positions) end
    end)
end

--- Reprise

-- Position du site à la place de la réponse `body` ; `body` s'il n'y en a pas, nil s'il ne faut pas bouger.
local function answer(book, position, body)
    if not position then return body end
    local ui, kosync = book.ui, book.ui.kosync
    local found = Positions.locate(ui.document, position)
    logger.info("elzevir: position du site :", position.percentage, found or "introuvable")
    if found then
        -- Déjà à cette page : que KOReader le voie.
        local same = ui.document:getPageFromXPointer(found) == ui.document:getCurrentPage()
        return { percentage = position.percentage, progress = same and ui.rolling:getLastProgress() or found, timestamp = position.updated_at,
            device = "Elzevir", device_id = "elzevir-web" }
    end
    local settings = kosync.settings or {}
    local newer = position.updated_at > (kosync.last_page_turn_timestamp or 0) and settings.sync_forward ~= DISABLED
    if book.interactive or newer and offered[book.md5] ~= position.updated_at then
        offered[book.md5] = position.updated_at
        Dialog.confirm{
            title = t("position.title"),
            text = t("position.notFound", { percent = math.floor(position.percentage * 100 + 0.5) }),
            ok = t("position.go"),
            on_ok = function() if current == book then ui:handleEvent(Event:new("GotoPercent", position.percentage * 100)) end end,
        }
    end
end

local function fetch(account, book, body, ok, callback)
    local app, known = book.app, features_of == account.address and features or nil
    local identity = Identity.fields(app.state)
    Task.run(function()
        local having = known or Site.features(account)
        return { features = having, position = having and Site.position(account, identity, having, book.md5) }
    end, function(result)
        if current ~= book then return end -- livre fermé entre-temps
        if result then features, features_of = result.features, account.address end
        local position = result and result.position
        if not position then return callback(ok, body) end
        local done, new_body = pcall(answer, book, position, body)
        if not done then
            logger.warn("elzevir: position du site ignorée", new_body)
            return
        end
        if new_body then callback(true, new_body) end
    end)
end

--- Accroches

local function install()
    local found, Client = pcall(require, "KOSyncClient")
    if not found or type(Client) ~= "table" or Client._elzevir then return end
    local get, update = Client.get_progress, Client.update_progress
    if type(get) ~= "function" or type(update) ~= "function" then return logger.warn("elzevir: client de progression incompatible") end
    Client._elzevir = true

    Client.get_progress = function(client, username, password, document, callback)
        local book = current and current.md5 == document and current or nil
        local known, account = pcall(accountOf, client, username)
        if not book or not known or not account then return get(client, username, password, document, callback) end
        return get(client, username, password, document, function(ok, body)
            if not ok then return callback(ok, body) end
            fetch(account, book, body, ok, callback)
        end)
    end

    Client.update_progress = function(client, username, password, document, metadata, progress, percentage, ...)
        local result = update(client, username, password, document, metadata, progress, percentage, ...)
        local done, problem = pcall(function()
            local account = accountOf(client, username)
            if not account then return end
            if current.md5 == document and progress == current.ui.rolling:getLastProgress() then remember(percentage) end
            send(account, current.app)
        end)
        if not done then logger.warn("elzevir: texte de la page non envoyé", problem) end
        return result
    end
end

--- Un livre vient de s'ouvrir dans `app.ui`.
function Positions.open(app)
    current = nil
    local ui, kosync = app.ui, app.ui.kosync
    if not ui.rolling or type(kosync) ~= "table" or type(kosync.getProgress) ~= "function" then return end
    install()
    local book = { app = app, ui = ui, md5 = util.partialMD5(ui.document.file), interactive = false }
    current = book
    local getProgress = kosync.getProgress
    kosync.getProgress = function(self, ensure_networking, interactive, ...)
        book.interactive = interactive == true
        return getProgress(self, ensure_networking, interactive, ...)
    end
end

--- Le livre se ferme ; il est encore là. KOReader n'envoie sa position que s'il est connecté : sinon, plus tard.
function Positions.close()
    local book = current
    if not book then return end
    local settings = book.ui.kosync.settings or {}
    local account = settings.auto_sync and accountOf({ custom_url = settings.custom_server }, settings.username)
    if account then remember() end
    -- Après les autres modules, dont celui qui envoie la position.
    UIManager:nextTick(function() if current == book then current = nil end end)
end

return Positions
