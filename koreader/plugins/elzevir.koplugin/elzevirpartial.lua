--[[
Fichier d'un livre en cours de téléchargement, et reprise d'un CBZ coupé. Contrat : docs/SPEC-1.2.1-NOUVEAUTES.md §1.

COMMENT ÇA MARCHE
  · Un EPUB passe par `.elzevir.part`, effacé au moindre échec. Un CBZ a le sien, `.elzevir-<identifiant>.part`, gardé s'il
    est coupé. `settings/elzevir-reprises.lua` (`parts` : compte et identifiant → { path, tag, size }) dit de quelle version
    il vient (`ETag` : MD5 du fichier entier) et combien d'octets sont à coup sûr sur le disque.
  · La taille est notée tous les `STEP` octets, une fois ceux-ci écrits pour de bon : le sous-processus est tué sans préavis
    par « Annuler » ou la mise en veille, et une panne peut laisser un fichier plus long que ce qui a été écrit.
  · `If-Range` porte la version : si le livre a été corrigé, le serveur renvoie tout le fichier (200), écrit du début. Un
    serveur qui ne sait pas reprendre fait de même.
  · Le dernier octet reçu est toujours redemandé : le serveur confirme ainsi la version d'un fichier déjà entier.
  · L'empreinte d'un fichier repris est vérifiée en entier avant de le ranger. Fausse : il repart du début la fois suivante.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local ffiUtil = require("ffi/util")
local http = require("socket.http")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local md5 = require("ffi/MD5")

local STEP = 4 * 1024 * 1024

local Partial = {}
Partial.__index = Partial

-- Relu à chaque fois : chaque sous-processus de téléchargement l'écrit.
local function openJournal()
    local journal = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-reprises.lua")
    return journal, journal:readSetting("parts") or {}
end

local function note(key, part)
    local journal, parts = openJournal()
    if not part and not parts[key] then return end
    parts[key] = part
    journal:saveSetting("parts", parts)
    journal:flush()
end

--- Fichier partiel d'un livre qui ne se reprend pas.
function Partial.plainPath(dir)
    return dir .. "/.elzevir.part"
end

-- Clé et chemin d'un livre qui peut être repris ; nil pour un autre.
local function resumable(item, place)
    local id = item.url:find("%.cbz$") and place:idOf(item)
    if id then return place:keyOf(id), place.dir .. "/.elzevir-" .. id .. ".part" end
end

--- Pour télécharger `item` ({ url }) et le ranger avec `place` (`elzevirplace.lua`).
function Partial.new(item, place)
    local key, path = resumable(item, place)
    local self = setmetatable({ key = key, path = path or Partial.plainPath(place.dir), size = 0 }, Partial)
    if key then
        local _journal, parts = openJournal()
        local saved = parts[key]
        local size = lfs.attributes(path, "size")
        if saved and saved.path == path and saved.size > 0 and size and size >= saved.size then self.saved = saved end
    end
    return self
end

--- En-têtes à ajouter à la demande.
function Partial:headers()
    if not self.saved then return {} end
    return { ["Range"] = "bytes=" .. self.saved.size - 1 .. "-", ["If-Range"] = '"' .. self.saved.tag .. '"' }
end

--- Le serveur répond : ouvre le fichier au bon endroit. Autre chose qu'un livre : rien n'est touché.
function Partial:start(code, headers)
    if code == 200 then
        if self.key then note(self.key, nil) end -- avant d'effacer ce qu'il décrit
        self.saved = nil
        self.file = io.open(self.path, "wb")
        self.expected = tonumber(headers["content-length"])
        local tag = self.key and headers["accept-ranges"] == "bytes" and (headers["etag"] or ""):match('^"(%x+)"$')
        self.tag = tag and #tag == 32 and tag:lower() or nil
        self.unsure = self.tag and not self.expected
    elseif code == 206 and self.saved then
        local from, to, total = (headers["content-range"] or ""):match("^bytes (%d+)%-(%d+)/(%d+)$")
        from, to, total = tonumber(from), tonumber(to), tonumber(total)
        self.useless = not from or from ~= self.saved.size - 1 or to ~= total - 1 or headers["etag"] ~= '"' .. self.saved.tag .. '"'
        if self.useless then return end
        self.file = io.open(self.path, "r+b")
        if not self.file or not self.file:seek("set", from) then return end
        self.tag, self.expected, self.size, self.unsure = self.saved.tag, total, from, true
        logger.info("elzevir: livre repris à", from, "sur", total)
    else
        self.useless = code == 416
    end
    self.noted = self.size
end

-- Note ce qui est sur le disque ; faux s'il n'a pas pu l'écrire.
function Partial:checkpoint()
    if not self.file:flush() then return false end
    ffiUtil.fsyncOpenedFile(self.file)
    note(self.key, { path = self.path, tag = self.tag, size = self.size })
    self.noted = self.size
    return true
end

--- Écrit la suite ; faux pour arrêter le transfert.
function Partial:write(chunk)
    if not self.file then return false end
    if not self.file:write(chunk) then
        self.failed = true
        return false
    end
    self.size = self.size + #chunk
    if self.tag and self.size - self.noted >= STEP then self.failed = not self:checkpoint() end
    return not self.failed
end

--- Fin du transfert ; `done` : sans coupure. Vrai si le fichier est complet, à ranger puis à oublier (`discard`). Sinon il
--- n'est gardé que s'il peut être repris.
function Partial:finish(done)
    if not self.file then
        if self.useless then self:discard() end
        return false
    end
    local complete = done and not self.failed and self.size > 0 and (not self.expected or self.size == self.expected)
    if complete then
        complete = self.file:flush()
        ffiUtil.fsyncOpenedFile(self.file)
    elseif self.tag and not self.failed and self.size > 0 and self:checkpoint() then
        self.file:close()
        return false
    end
    complete = self.file:close() and complete
    if complete and self.unsure and md5.sumFile(self.path) ~= self.tag then
        logger.warn("elzevir: livre repris abîmé, à retélécharger en entier")
        complete = false
    end
    if not complete then self:discard() end
    return complete
end

--- Oublie ce téléchargement, et efface son fichier s'il est encore là.
function Partial:discard()
    os.remove(self.path)
    if self.key then note(self.key, nil) end
end

--- Efface les fichiers partiels de `place.dir` qui ne serviront plus : livres absents de `items`, la liste de ceux qui
--- restent à télécharger, et ceux d'un ancien dossier ou d'un ancien compte.
function Partial.prune(items, place)
    local journal, parts = openJournal()
    local wanted, kept, changed = {}, {}, false
    for _i, item in ipairs(items) do
        local key, path = resumable(item, place)
        if key then wanted[key] = path end
    end
    for key, part in pairs(parts) do
        if wanted[key] == part.path then
            kept[part.path] = true
        else
            os.remove(part.path)
            parts[key] = nil
            changed = true
        end
    end
    if changed then
        journal:saveSetting("parts", parts)
        journal:flush()
    end
    local ok, iterator, state = pcall(lfs.dir, place.dir)
    if not ok then return end
    local lost = {}
    for name in iterator, state do
        local path = place.dir .. "/" .. name
        if name:find("^%.elzevir%-%d+%.part$") and not kept[path] then table.insert(lost, path) end
    end
    for _i, path in ipairs(lost) do os.remove(path) end
end

--- Valeur de `create` pour `http.request` : `on_answer(code, headers)` est appelée avant le premier octet du contenu.
--- LuaSocket ne donne les en-têtes qu'à la fin, et jamais après une coupure.
function Partial.watch(url, on_answer)
    return function()
        local scheme = (http.PROXY or url):match("^(%a+):"):lower()
        local conn = http.schemes[scheme].create({})()
        local watched, code, headers, answered = {}, nil, {}, false
        function watched:receive(...) -- luacheck: ignore self
            local line, problem, rest = conn:receive(...)
            if answered or not line then return line, problem, rest end
            local status = line:match("^HTTP/%S+ (%d%d%d)")
            if status then
                code, headers = tonumber(status), {}
            elseif line == "" and code then
                answered = code ~= 100
                if answered then on_answer(code, headers) end
            elseif code then
                local name, value = line:match("^(.-):%s*(.-)%s*$")
                if name then headers[name:lower()] = value end
            end
            return line, problem, rest
        end
        -- Le reste (connect, send, close, getfd…) va à la vraie connexion.
        return setmetatable(watched, { __index = function(_, name)
            return function(_, ...) return conn[name](conn, ...) end
        end })
    end
end

return Partial
