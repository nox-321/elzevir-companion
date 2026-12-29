--[[
Surlignages ajoutés, modifiés ou supprimés sur le site d'Elzevir, reportés dans KOReader. Contrat : `docs/COMPANION.md` du
serveur, « Highlights from the site ». Demande : `elzevirsite.lua` ; envoi des surlignages d'ici : `elzevirhighlights.lua`.

COMMENT ÇA MARCHE
  · Seulement dans le livre ouvert, par les fonctions de KOReader : il écrit la fiche lui-même. Les changements des autres livres
    attendent leur ouverture, dans `settings/elzevir-surlignages.lua` (`pending`).
  · On n'intervient pas pendant une action de l'utilisateur (menu, sélection, fenêtre) : on attend.
  · Avant le premier changement d'un livre ouvert, ses annotations sont copiées dans `settings/elzevir-surlignages/`. Copie
    impossible : rien n'est changé.
  · Un ajout n'est fait que si le texte entre les deux positions est bien celui du site. Une modification ou une suppression,
    que si l'annotation est restée telle que le site la connaissait : sinon la version d'ici l'emporte.
  · Un ajout porte `elzevir_id`, que KOReader garde avec l'annotation : il n'est jamais fait deux fois, même si la liseuse
    s'éteint avant que son résultat soit noté.
  · Les résultats (`done`) partent à la synchronisation suivante. Un changement qui y est n'est plus appliqué.
]]

local DataStorage = require("datastorage")
local Event = require("ui/event")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local dump = require("dump")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local Highlights = require("elzevirhighlights")
local Text = require("elzevirtext")

local OPEN_DELAY_S = 2  -- laisser KOReader finir d'ouvrir le livre
local RETRY_S = 5       -- l'utilisateur est occupé
local MAX_BACKUPS = 3   -- par livre
local MAX_REPORTED = 5000 -- limite du serveur
local DRAWERS = { lighten = true, underscore = true, strikeout = true, invert = true }

local Annotations = {}

local current -- { ui, md5 } du livre ouvert

local function openFile()
    return LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-surlignages.lua")
end

local function read(file, name)
    local value = file:readSetting(name)
    return type(value) == "table" and value or {}
end

--- Liste reçue

--- Résultats à envoyer : liste de { change, result }.
function Annotations.results()
    local list = {}
    for change, result in pairs(read(openFile(), "done")) do
        if #list < MAX_REPORTED then table.insert(list, { change = change, result = result }) end
    end
    return list
end

--- `reported` : changements dont le serveur a reçu le résultat ; `lists` : empreinte → changements, qui remplacent les précédents ;
--- nil si la liste n'a pas été reçue.
function Annotations.store(reported, lists)
    local file = openFile()
    local done, pending = read(file, "done"), read(file, "pending")
    if #reported == 0 and lists and not next(lists) and not next(pending) then return end
    if lists then
        pending = {}
        for md5, changes in pairs(lists) do
            local left = {}
            for _i, change in ipairs(changes) do
                if not done[change.change] then table.insert(left, change) end
            end
            if #left > 0 then pending[md5] = left end
        end
    end
    -- Après le tri : la liste a pu être faite avant que le serveur les reçoive.
    for _i, change in ipairs(reported) do done[change] = nil end
    file:saveSetting("done", done)
    file:saveSetting("pending", pending)
    file:flush()
end

--- Un changement

-- Note comparable à celle du site : sans blancs au début ni à la fin, insécables compris ; nil si elle est vide.
local function trimmed(text)
    text = Highlights.clean(text, 20000)
    return text and Text.trim(text:gsub("\r\n?", "\n")) or nil
end

local function matches(item, state)
    return trimmed(item.note) == trimmed(state.note) and item.color == state.color
end

local function samePlace(document, item, change)
    if type(item.pos0) ~= "string" or type(item.pos1) ~= "string" then
        return not change.pos1 and not item.drawer and item.page == change.pos0
    end
    if not change.pos1 then return false end
    if item.pos0 == change.pos0 and item.pos1 == change.pos1 then return true end
    return document:compareXPointers(item.pos0, change.pos0) == 0 and document:compareXPointers(item.pos1, change.pos1) == 0
end

-- Rang de l'annotation visée par `change`. Plusieurs au même endroit : celle que le site connaît.
local function find(ui, change)
    local list, found = ui.annotation.annotations, nil
    if change.highlight then
        for i, item in ipairs(list) do
            if item.elzevir_id == change.highlight then return i end
        end
    end
    for i, item in ipairs(list) do
        if samePlace(ui.document, item, change) and (not change.created_at or item.datetime == change.created_at) then
            if matches(item, change.was) or change.set and matches(item, change.set) then return i end
            found = found or i
        end
    end
    return found
end

local function announce(ui, options)
    ui:handleEvent(Event:new("AnnotationsModified", options))
end

local function add(ui, change, prepare)
    for _i, item in ipairs(ui.annotation.annotations) do
        if item.elzevir_id == change.highlight or samePlace(ui.document, item, change) then return "exists" end
    end
    local document, from, to = ui.document, change.pos0, change.pos1
    if not to or not document:isXPointerInDocument(from) or not document:isXPointerInDocument(to)
            or document:compareXPointers(from, to) ~= 1 then
        return "invalid"
    end
    local text = document:getTextFromXPointers(from, to)
    if type(text) ~= "string" or Text.normalize(text) ~= Text.normalize(change.text) or Text.normalize(text) == "" then return "invalid" end
    prepare()
    local defaults = ui.view and ui.view.highlight or {}
    local item = {
        page = from, pos0 = from, pos1 = to,
        text = util.cleanupSelectedText(text),
        note = change.note,
        datetime = os.date("%Y-%m-%d %H:%M:%S", change.made_at),
        drawer = DRAWERS[change.drawer] and change.drawer or defaults.saved_drawer or "lighten",
        color = change.color or defaults.saved_color,
        chapter = ui.toc:getTocTitleByPage(from),
        elzevir_id = change.highlight,
    }
    local index = ui.annotation:addItem(item)
    announce(ui, { item, [item.note and "nb_notes_added" or "nb_highlights_added"] = 1, index_modified = index })
    return "applied"
end

local function update(ui, change, prepare)
    local item = ui.annotation.annotations[find(ui, change) or 0]
    if not item then return "missing" end
    if matches(item, change.set) then return "applied" end
    if not matches(item, change.was) then return "conflict" end
    prepare()
    local had_note = item.note ~= nil
    item.note, item.color = change.set.note, change.set.color or item.color
    local gained = item.drawer and (item.note ~= nil and 1 or 0) - (had_note and 1 or 0) or 0
    announce(ui, { item, nb_notes_added = gained ~= 0 and gained or nil, nb_highlights_added = gained ~= 0 and -gained or nil })
    return "applied"
end

local function delete(ui, change, prepare)
    local index = find(ui, change)
    local item = ui.annotation.annotations[index or 0]
    if not item then return "missing" end
    if not matches(item, change.was) then return "conflict" end
    prepare()
    ui.bookmark:removeItem(item, index)
    return "applied"
end

local ACTIONS = { add = add, update = update, delete = delete }

--- Sauvegarde

local function backup(ui, md5)
    local folder = DataStorage:getSettingsDir() .. "/elzevir-surlignages"
    util.makePath(folder)
    local base = ("%s/%s-%s"):format(folder, md5, os.date("%Y%m%d-%H%M%S"))
    local path, number = base .. ".lua", 1
    while lfs.attributes(path, "mode") do
        number = number + 1
        path = ("%s-%d.lua"):format(base, number)
    end
    local content = "return " .. dump({ file = ui.document.file, annotations = ui.annotation.annotations }) .. "\n"
    assert(util.writeToFile(content, path, true), "sauvegarde des surlignages impossible")
    assert(lfs.attributes(path, "size") == #content, "sauvegarde des surlignages incomplète")
    local list = {}
    for name in lfs.dir(folder) do
        if name:sub(1, #md5 + 1) == md5 .. "-" then table.insert(list, name) end
    end
    table.sort(list)
    for i = 1, #list - MAX_BACKUPS do os.remove(folder .. "/" .. list[i]) end
end

--- Déroulement

--- Applique au livre ouvert ce qui l'attend. Renvoie le nombre d'annotations changées, nil si rien n'attendait.
function Annotations.apply(ui, md5)
    local file = openFile()
    local pending, done = read(file, "pending"), read(file, "done")
    local changes = pending[md5]
    if not changes then return end
    local results, count, saved = {}, 0, false
    local function prepare()
        if not saved then backup(ui, md5) end
        saved, count = true, count + 1
    end
    local ok, problem = pcall(function()
        for _i, change in ipairs(changes) do
            if not done[change.change] then results[change.change] = ACTIONS[change.action](ui, change, prepare) end
        end
    end)
    if count > 0 then
        UIManager:setDirty(ui.dialog, "ui")
        ui:saveSettings() -- la fiche d'abord : un résultat noté est un changement écrit
    end
    for change, result in pairs(results) do done[change] = result end
    if ok then
        pending[md5] = nil
    else
        local left = {}
        for _i, change in ipairs(changes) do
            if not done[change.change] then table.insert(left, change) end
        end
        pending[md5] = left
        logger.warn("elzevir: surlignages du site non appliqués, à reprendre :", problem)
    end
    file:saveSetting("pending", pending)
    file:saveSetting("done", done)
    file:flush()
    logger.info("elzevir: surlignages du site :", count, "changement(s)")
    return count, ok
end

-- L'utilisateur ne fait que lire.
local function isIdle(ui)
    local highlight = ui.highlight or {}
    if highlight.hold_pos or highlight.select_mode or highlight.highlight_dialog then return false end
    if ui.bookmark and ui.bookmark.bookmark_menu then return false end
    local top = UIManager:getTopmostVisibleWidget()
    return top == ui or top == ui.show_parent or top == ui.dialog
end

local function try()
    if not current then return end
    if not isIdle(current.ui) then return UIManager:scheduleIn(RETRY_S, try) end
    local ok, problem = pcall(Annotations.apply, current.ui, current.md5)
    if not ok then logger.warn("elzevir: surlignages du site non appliqués", problem) end
end

--- Une liste vient d'arriver : applique ce qui concerne le livre ouvert, dès que possible.
function Annotations.wake()
    UIManager:unschedule(try)
    if not current then return end
    if current.state:nilOrTrue("sync_highlights") and read(openFile(), "pending")[current.md5] then UIManager:nextTick(try) end
end

--- Un livre vient de s'ouvrir.
function Annotations.open(ui, state)
    Annotations.close()
    if not ui.rolling or not ui.annotation or type(ui.annotation.annotations) ~= "table" then return end
    current = { ui = ui, state = state, md5 = util.partialMD5(ui.document.file) }
    if state:nilOrTrue("sync_highlights") and read(openFile(), "pending")[current.md5] then UIManager:scheduleIn(OPEN_DELAY_S, try) end
end

function Annotations.close()
    UIManager:unschedule(try)
    current = nil
end

return Annotations
