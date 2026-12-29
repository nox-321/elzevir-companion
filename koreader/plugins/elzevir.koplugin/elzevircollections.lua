--[[
Étagères d'Elzevir dans les collections de KOReader : une collection par étagère qui a des livres sur la liseuse.
Contrat : `docs/COMPANION.md` du serveur, « Shelves, read books and ratings ». Demande : `elzevirsite.lua`.

COMMENT ÇA MARCHE
  · Une collection faite ici porte `elzevir = identifiant de l'étagère` dans ses réglages : KOReader les garde, même renommée.
    Aucune autre n'est touchée. Une étagère du même nom qu'une collection prend un autre nom.
  · `settings/elzevir-etageres.lua` retient, par étagère, son nom sur le site et les livres mis ici. Un livre ajouté par
    l'utilisateur reste ; un livre qu'il a retiré n'est pas remis ; une collection qu'il a effacée n'est pas refaite, ni
    renommée si l'étagère garde son nom.
  · Étagère supprimée ou vide : nos livres sont retirés, et la collection avec eux s'il n'y en a pas d'autres.
  · Dans le processus principal : KOReader garde les collections en mémoire et les réécrit. Rien ne change tant qu'une
    fenêtre de collections est ouverte ; ce sera à la synchronisation suivante.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local ffiUtil = require("ffi/util")
local util = require("util")

local MARK = "elzevir"

local Collections = {}

local function openRecords()
    return LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-etageres.lua")
end

--- L'utilisateur vient de réactiver les étagères : refaire aussi les collections qu'il avait effacées.
function Collections.forget()
    local file = openRecords()
    local records = file:readSetting("shelves") or {}
    for id, record in pairs(records) do
        if record.dropped then records[id] = nil end
    end
    file:saveSetting("shelves", records)
    file:flush()
end

local function isBusy(ui)
    local shown = ui and ui.collections
    return shown and (shown.coll_list or shown.booklist_menu) and true or false
end

local function nameOf(ReadCollection, id)
    for name, settings in pairs(ReadCollection.coll_settings) do
        if settings[MARK] == id then return name end
    end
end

-- Nom libre pour l'étagère `name`.
local function freeName(ReadCollection, name)
    local base, candidate, number = name, name, 1
    while ReadCollection.coll[candidate] or candidate == "favorites" do -- nom interne des favoris
        candidate = number == 1 and ("%s (Elzevir)"):format(base) or ("%s (Elzevir %d)"):format(base, number)
        number = number + 1
    end
    return candidate
end

local function existing(paths)
    local list = {}
    for _i, path in ipairs(paths) do
        local real = ffiUtil.realpath(path)
        if real then table.insert(list, real) end
    end
    return list
end

-- Met la collection `name` d'accord avec l'étagère. `adopt` : ses livres sont à nous. Vrai si elle a changé.
local function fill(ReadCollection, name, record, books, adopt)
    local coll, changed, wanted, order = ReadCollection.coll[name], false, {}, {}
    for _i, book in ipairs(books) do
        local paths, there = existing(book.paths), nil
        for _j, path in ipairs(paths) do there = there or coll[path] and path end
        local ours = record.files[book.md5]
        wanted[book.md5] = true
        if there then
            if ours or adopt then record.files[book.md5] = there end -- renommé par KOReader
        elseif paths[1] and (not ours or not ffiUtil.realpath(ours)) then
            -- Jamais mis ici, ou déplacé sans KOReader. Sinon : retiré par l'utilisateur.
            ReadCollection:addItem(paths[1], name)
            record.files[book.md5], there, changed = paths[1], paths[1], true
        end
        if there then table.insert(order, there) end
    end
    for md5, path in pairs(record.files) do
        if not wanted[md5] then
            if coll[path] then
                ReadCollection:removeItem(path, name, true)
                changed = true
            end
            record.files[md5] = nil
        end
    end
    -- Ordre de l'étagère, quand il change sur le site ou qu'un livre arrive ; les livres de l'utilisateur suivent. Une collection triée
    -- autrement n'a pas d'ordre.
    local site_order = {}
    for _i, book in ipairs(books) do table.insert(site_order, book.md5) end
    site_order = table.concat(site_order, " ")
    if (changed or record.order ~= site_order) and not ReadCollection.coll_settings[name].collate then
        local rank, items = {}, {}
        for i, path in ipairs(order) do rank[path] = rank[path] or i end
        for i, item in ipairs(ReadCollection:getOrderedCollection(name)) do
            rank[item.file] = rank[item.file] or #order + i
            table.insert(items, item)
        end
        table.sort(items, function(a, b) return rank[a.file] < rank[b.file] end)
        ReadCollection:updateCollectionOrder(name, items)
        changed = true
    end
    record.order = site_order
    return changed
end

-- Retire ce qui a été mis par ici. La collection reste si l'utilisateur y a d'autres livres : elle est alors à lui.
local function release(ReadCollection, name, record)
    for _md5, path in pairs(record.files) do
        if ReadCollection.coll[name][path] then ReadCollection:removeItem(path, name, true) end
    end
    if next(ReadCollection.coll[name]) then
        ReadCollection.coll_settings[name][MARK] = nil
    else
        ReadCollection:removeCollection(name)
    end
end

--- `shelves` : liste de { id, name, books = { { md5, paths } } }, dans l'ordre du site. `owner` : compte du serveur ; les
--- étagères d'un autre compte sont retirées. Renvoie vrai si une collection a changé, nil si une fenêtre l'empêche.
function Collections.apply(shelves, owner, ui)
    if isBusy(ui) then return end
    local ReadCollection = require("readcollection")
    local file = openRecords()
    local records = file:readSetting("shelves") or {}
    local before = util.tableDeepCopy(records)
    local updated, listed = {}, {}
    for _i, shelf in ipairs(shelves) do
        if #shelf.books > 0 then listed[owner .. " " .. shelf.id] = true end
    end
    for id, record in pairs(records) do
        if not listed[id] then
            local name = nameOf(ReadCollection, id)
            if name then
                release(ReadCollection, name, record)
                updated[name] = true
            end
            records[id] = nil
        end
    end
    for _i, shelf in ipairs(shelves) do
        local id = owner .. " " .. shelf.id
        local record, name = records[id], nameOf(ReadCollection, id)
        local adopt = not record -- collection rendue par une sauvegarde
        if listed[id] and not record then
            record = { name = shelf.name, files = {} }
            records[id] = record
            if not name then
                name = freeName(ReadCollection, shelf.name)
                ReadCollection:addCollection(name)
                ReadCollection.coll_settings[name][MARK] = id
                updated[name] = true
            end
        end
        if record and not name then record.dropped = true end -- effacée par l'utilisateur
        if record and name then
            record.dropped = nil
            if record.name ~= shelf.name then
                local new_name = freeName(ReadCollection, shelf.name)
                ReadCollection:renameCollection(name, new_name)
                name, record.name, updated[new_name] = new_name, shelf.name, true
            end
            if fill(ReadCollection, name, record, shelf.books, adopt) then updated[name] = true end
        end
    end
    local changed = next(updated) ~= nil
    if changed then ReadCollection:write(updated) end
    if not util.tableEquals(before, records, true) then
        file:saveSetting("shelves", records)
        file:flush()
    end
    return changed
end

return Collections
