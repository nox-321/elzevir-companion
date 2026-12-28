--[[
Notes (1 à 5) et avis donnés à un livre dans KOReader (« État du livre »), envoyés à Elzevir, où ils restent privés.
Contrat : docs/SPEC-LOT-1.6.0.md §5 bis ; envoi : `elzevirreading.lua`.

COMMENT ÇA MARCHE
  · Ils sont dans la fiche du livre, sous `summary` (`rating`, `note`) ; pour le livre ouvert, en mémoire.
  · Tous partent à chaque synchronisation : le serveur ne retient que ce qui a changé depuis le dernier envoi. Une note saisie
    sur le site n'est donc remplacée que si celle de la liseuse change ensuite.
  · Une note ou un avis effacés ici partent vides, une fois : le serveur ne retire que ce qui venait de cette liseuse.
  · Une fiche absente ou illisible ne dit rien : rien n'est envoyé pour ce livre.
]]

local ffiUtil = require("ffi/util")
local json = require("json")
local logger = require("logger")
local DocSettings = require("docsettings")

local Highlights = require("elzevirhighlights")

local MAX_REVIEW = 20000 -- limite du serveur, en caractères

local Reviews = {}

--- Note et avis à envoyer, d'après `summary` : { rating, review }, sans ce qui n'est pas donné.
function Reviews.pick(summary)
    if type(summary) ~= "table" then return {} end
    local rating = summary.rating
    local valid = type(rating) == "number" and rating >= 1 and rating <= 5 and rating % 1 == 0
    return { rating = valid and rating or nil, review = Highlights.clean(summary.note, MAX_REVIEW) }
end

-- Fiche du livre ouvert : plus à jour que le fichier, écrit à la fermeture.
local function openBook()
    local reader = (package.loaded["apps/reader/readerui"] or {}).instance
    local file = reader and reader.document and reader.document.file
    local settings = reader and reader.doc_settings
    if file and settings and type(settings.data) == "table" then return ffiUtil.realpath(file), settings.data.summary end
end

--- `files` : fichiers connus du serveur, liste de { path, md5 } ; `known` : { cards = fiche → { size, date, rating, review },
--- sent = empreinte → vrai si une note ou un avis a été reçu }. Renvoie les livres à envoyer, liste de { book, rating, review },
--- ce qui est à garder, et vrai si cela a changé.
function Reviews.list(files, known)
    local open_path, open_summary = openBook()
    local cards, sent = known.cards or {}, known.sent or {}
    local kept, dirty, books, order = {}, false, {}, {}
    for _i, file in ipairs(files) do
        local found
        if open_path and ffiUtil.realpath(file.path) == open_path then
            found = Reviews.pick(open_summary)
        else
            local sidecar, attr = Highlights.findSidecar(file.path)
            if sidecar then
                local entry = cards[sidecar]
                if type(entry) ~= "table" or entry.size ~= attr.size or entry.date ~= attr.modification then
                    local ok, data = pcall(function() return DocSettings.openSettingsFile(sidecar).data end)
                    entry = { size = attr.size, date = attr.modification }
                    if ok and type(data) == "table" and next(data) then
                        local picked = Reviews.pick(data.summary)
                        entry.rating, entry.review = picked.rating, picked.review
                    else
                        logger.warn("elzevir: note et avis illisibles :", sidecar)
                        entry.unreadable = true
                    end
                    dirty = true
                end
                kept[sidecar] = entry
                found = not entry.unreadable and entry or nil
            end
        end
        if found then
            -- Deux copies identiques ont la même empreinte : la première qui a une note ou un avis compte.
            local book = books[file.md5]
            if not book then
                book = { book = file.md5 }
                books[file.md5] = book
                table.insert(order, book)
            end
            if not book.rating and not book.review then book.rating, book.review = found.rating, found.review end
        end
    end
    for sidecar in pairs(cards) do dirty = dirty or not kept[sidecar] end

    local list = {}
    for _i, book in ipairs(order) do
        if book.rating or book.review or sent[book.book] then table.insert(list, book) end
    end
    return list, { cards = kept, sent = sent }, dirty
end

--- Livre de `list` écrit en JSON.
function Reviews.encode(book)
    return ('{"partial_md5":"%s","rating":%s,"review":%s}'):format(book.book, book.rating and ("%d"):format(book.rating) or "null",
        book.review and json.encode(book.review) or "null")
end

--- Le serveur a reçu ces livres : note dans `kept` ce qu'il faudra retirer plus tard. Vrai si cela a changé.
function Reviews.received(books, kept)
    local changed = false
    for _i, book in ipairs(books) do
        local given = (book.rating or book.review) and true or nil
        changed = changed or kept.sent[book.book] ~= given
        kept.sent[book.book] = given
    end
    return changed
end

return Reviews
