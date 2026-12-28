--[[
Polices déposées dans Elzevir, installées dans `fonts/elzevir/` de KOReader. Contrat : docs/SPEC-POLICES.md.

COMMENT ÇA MARCHE
  · Tout se passe dans un sous-processus, après les livres : `Fonts.sync` compare la liste du compte à `elzevir.lua`, le
    journal de ce que le module a rangé dans ce dossier. Un fichier absent du journal n'est ni remplacé ni effacé, un fichier
    changé à la main non plus.
  · KOReader ouvre toutes ses polices au démarrage, dans son propre processus : une police qui le ferait planter
    l'empêcherait de démarrer. Chacune est donc d'abord essayée, sous un nom qu'il ignore, dans un sous-processus à elle
    (`probe`), avec les mêmes bibliothèques. S'il plante, traîne ou refuse le fichier, la police n'est pas rangée.
  · Le nom contient le début de l'empreinte : KOReader cherche certaines de ses polices d'interface par nom de fichier, et
    prendrait sinon une « NotoSans-Bold.ttf » déposée ici pour la sienne.
  · Une police ajoutée sert tout de suite (`Fonts.register`). Une police retirée reste dans les menus jusqu'au redémarrage :
    crengine ne sait pas en oublier une.
  · Pour une police disparue, crengine prend la plus ressemblante, pas la police par défaut : `Fonts.replaceGone` s'en charge.
]]

local DataStorage = require("datastorage")
local Device = require("device")
local FontList = require("fontlist")
local LuaSettings = require("luasettings")
local buffer = require("string.buffer")
local ffi = require("ffi")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local sha2 = require("ffi/sha2")

local Net = require("elzevirnet")

local FORMAT = 1
local PATH = "/device/fonts"
local FOLDER = "elzevir"
local JOURNAL = "elzevir.lua"
local MAX_SIZE = 10 * 1024 * 1024 -- limite du serveur
local MAX_NAME = 60
local PROBE_S = 60       -- au-delà, la police est refusée
local GLYPHS_S = 10      -- sur ce temps, au plus, pour dessiner tous les caractères
local PROBE_SIZE = 40
local SIGNATURES = { ["\0\1\0\0"] = "ttf", ["OTTO"] = "otf" }

local SAMPLE = [[<html><head><meta charset="utf-8"/></head><body><h1>Elzévir 0123456789</h1>
<p>Voix ambiguë d’un cœur qui, au zéphyr, préfère les jattes de kiwis. AVATAR, To, fi fl ffi — « œuvre » ; ß ñ ç.</p>
<p><b>Voix ambiguë d’un cœur</b> <i>qui, au zéphyr,</i> <b><i>préfère les jattes</i></b> <small>de kiwis.</small></p></body></html>]]

local Fonts = {}

--- Dossier

-- Sous Android, « ./fonts » est dans l'application ; KOReader lit aussi celui de son dossier de données.
local function directory()
    local root = Device:isAndroid() and DataStorage:getDataDir() .. "/fonts" or FontList.fontdir
    return root .. "/" .. FOLDER
end

local function mode(path)
    return lfs.symlinkattributes(path, "mode")
end

local function openJournal(dir)
    local journal = LuaSettings:open(dir .. "/" .. JOURNAL)
    return journal, {
        files = journal:readSetting("files") or {},     -- nom → { sha256, size, family }
        refused = journal:readSetting("refused") or {}, -- empreinte → version de KOReader qui n'en a pas voulu
        refused_names = journal:readSetting("refused_names") or {}, -- empreinte → nom, pour l'écran
        gone = journal:readSetting("gone") or {},       -- familles retirées
    }
end

local function save(journal, state)
    for key, value in pairs(state) do journal:saveSetting(key, value) end
    journal:flush()
end

-- Restes d'une installation interrompue.
local function cleanUp(dir)
    for name in lfs.dir(dir) do
        if name:find("%.part$") or name:find("%.part%.html$") then os.remove(dir .. "/" .. name) end
    end
end

local function hashOf(path)
    local file = io.open(path, "rb")
    if not file then return end
    local digest = sha2.sha256()
    for chunk in function() return file:read(64 * 1024) end do digest(chunk) end
    file:close()
    return digest()
end

--- Nom sous lequel ranger une police de la liste ; nil si l'entrée est inutilisable.
function Fonts.fileName(entry)
    if type(entry) ~= "table" or type(entry.id) ~= "number" or type(entry.name) ~= "string"
            or type(entry.size) ~= "number" or entry.size <= 0 or entry.size > MAX_SIZE
            or type(entry.sha256) ~= "string" or #entry.sha256 ~= 64 or entry.sha256:find("[^0-9a-f]") then
        return
    end
    local base, extension = entry.name:match("^(.*)%.([ot]tf)$")
    if not base then return end
    base = base:gsub("[^%w_-]+", "-"):sub(1, MAX_NAME):gsub("^%-+", "")
    return ("%s-%s.%s"):format(base == "" and "police" or base, entry.sha256:sub(1, 12), extension)
end

--- Essai d'une police

-- Dans un sous-processus à part. Renvoie la famille, ou lève une erreur.
local function try(path)
    -- La lecture que fait KOReader à chaque démarrage, sur ce seul fichier.
    require("util").findFiles = function(_dir, callback) callback(path, "essai.ttf", { change = 0 }) end
    local list = { fontlist = {}, fontinfo = {} }
    FontList._readList(list, "", {})
    local faces = list.fontinfo[path]
    assert(faces and #faces == 1, "illisible, ou plusieurs polices dans le fichier")
    local family = faces[1].name
    assert(type(family) == "string" and family ~= "", "sans nom de famille")

    -- Celle des livres. `engineInit` n'est pas appelé : il ouvrirait le cache de crengine, dont KOReader se sert.
    local cre = require("libs/libkoreader-cre")
    cre.setSkipTearDown(true)
    cre.registerFont(path)
    local known = false
    for _i, face in ipairs(cre.getFontFaces()) do known = known or face == family end
    assert(known, "refusée par crengine")
    local Blitbuffer = require("ffi/blitbuffer")
    local page = Blitbuffer.new(800, 1000, Blitbuffer.TYPE_BB8)
    local document = cre.newDocView(800, 1000, 1)
    document:setStringProperty("font.face.default", family)
    assert(document:loadDocument(path .. ".html", false), "texte d'essai illisible")
    for _i, size in ipairs{ 20, 44 } do
        document:setFontSize(size)
        document:renderDocument()
        document:drawCurrentPage(page, false, false, false, false)
    end

    -- Tous les caractères : un seul qui plante arrêterait KOReader en pleine lecture.
    local size = require("ffi/freetype").newFaceSize(path, PROBE_SIZE)
    for code = 32, 126 do size:renderGlyph(code) end
    local stop = os.clock() + GLYPHS_S
    for index = 0, tonumber(size.face.num_glyphs) - 1 do
        local ok, glyph = pcall(size.renderGlyphByIndex, size, index)
        if ok then glyph.bb:free() end
        if os.clock() > stop then break end
    end
    return family
end

--- Famille d'une police que KOReader sait ouvrir et dessiner ; nil sinon, avec la raison. À appeler dans un sous-processus.
function Fonts.probe(path)
    local sample = io.open(path .. ".html", "w")
    if not sample or not sample:write(SAMPLE) or not sample:close() then
        os.remove(path .. ".html")
        return nil, "write"
    end
    pcall(ffi.cdef, "unsigned int alarm(unsigned int);")
    local C = ffi.C
    local group = C.getpid()
    local pid, fd = ffiUtil.runInSubProcess(function(_pid, child_fd)
        C.setpgid(0, group) -- pour s'arrêter avec nous si la synchronisation est annulée
        C.alarm(PROBE_S)    -- le système arrête ce processus s'il dure trop
        local ok, result = pcall(try, path)
        ffiUtil.writeToFD(child_fd, buffer.encode({ family = ok and result or nil, problem = not ok and tostring(result) or nil }), true)
    end, true)
    if not pid then
        os.remove(path .. ".html")
        return nil, "write"
    end
    local answer = ffiUtil.readAllFromFD(fd) -- jusqu'à la fin du processus, quelle qu'elle soit
    ffiUtil.isSubProcessDone(pid, true)
    os.remove(path .. ".html")
    local ok, result = pcall(buffer.decode, answer)
    if ok and type(result) == "table" and result.family then return result.family end
    return nil, ok and type(result) == "table" and result.problem or "KOReader a planté ou n'a pas fini"
end

--- Synchronisation

-- Télécharge et vérifie `entry` dans `part`. Faux si elle est à redemander plus tard.
local function download(account, entry, part)
    local file = io.open(part, "wb")
    if not file then return false end
    local digest, size, written = sha2.sha256(), 0, true
    local code = Net.download(("%s%s/%d"):format(account.address, PATH, entry.id),
        { Authorization = Net.basicAuth(account.username, account.password) }, function(chunk)
            size = size + #chunk
            if size > entry.size then return false end
            digest(chunk)
            written = file:write(chunk) and written
            return written
        end)
    written = file:flush() and written
    if written then ffiUtil.fsyncOpenedFile(file) end
    written = file:close() and written
    if code == 200 and written and size == entry.size and digest() == entry.sha256 then return true end
    logger.warn("elzevir: police non téléchargée :", entry.id, code or "pas de réponse", size, entry.size)
    return false
end

local function signature(path)
    local file = io.open(path, "rb")
    local start = file and file:read(4)
    if file then file:close() end
    return SIGNATURES[start]
end

-- Retire ce que le module a rangé et que le compte n'a plus. Renvoie le nombre de polices retirées.
local function removeUnwanted(dir, state, wanted)
    local removed = 0
    for name, entry in pairs(state.files) do
        if not wanted[name] then
            local path = dir .. "/" .. name
            if mode(path) == "file" and hashOf(path) == entry.sha256 then
                if os.remove(path) then
                    removed = removed + 1
                    state.gone[entry.family] = true
                    state.files[name] = nil
                end
            else -- effacée ou remplacée à la main : elle n'est plus à nous
                state.files[name] = nil
            end
        end
    end
    return removed
end

--- Met `fonts/elzevir/` en accord avec les polices du compte. Bloque : à appeler dans un sous-processus. `deadline` : heure
--- après laquelle plus rien n'est téléchargé (nil : sans limite). Renvoie { added = chemins, removed = nombre,
--- refused = noms, failed = nombre } ; nil si la liste n'a pas été lue : rien n'a changé.
function Fonts.sync(account, deadline)
    local code, data = Net.request("GET", account.address .. PATH, nil,
        { Authorization = Net.basicAuth(account.username, account.password) })
    -- Un serveur antérieur répond 404, ou 200 avec la page du site.
    if code ~= 200 or not data or data.format ~= FORMAT or type(data.fonts) ~= "table" then
        logger.info("elzevir: polices non synchronisées :", code or "pas de réponse")
        return
    end

    local dir = directory()
    if not mode(dir) then
        if #data.fonts == 0 then return { added = {}, removed = 0, refused = {}, failed = 0 } end
        lfs.mkdir(dir)
    end
    if mode(dir) ~= "directory" then
        logger.warn("elzevir: dossier des polices inutilisable :", dir)
        return { added = {}, removed = 0, refused = {}, failed = #data.fonts }
    end
    cleanUp(dir)

    local journal, state = openJournal(dir)
    local result = { added = {}, removed = 0, refused = {}, failed = 0 }
    local wanted = {}
    for _i, entry in ipairs(data.fonts) do
        local name = Fonts.fileName(entry)
        if not name then -- liste d'un serveur plus récent ? Ne rien retirer sur une liste mal comprise.
            logger.warn("elzevir: liste de polices incompréhensible")
            return
        end
        wanted[name] = entry
    end
    result.removed = removeUnwanted(dir, state, wanted)
    -- Une police refusée, supprimée d'Elzevir puis déposée de nouveau, sera essayée de nouveau.
    local listed = {}
    for _name, entry in pairs(wanted) do listed[entry.sha256] = true end
    for sha256 in pairs(state.refused) do
        if not listed[sha256] then state.refused[sha256], state.refused_names[sha256] = nil, nil end
    end
    save(journal, state)

    local version = require("version"):getCurrentRevision()
    for name, entry in pairs(wanted) do
        local path, part = dir .. "/" .. name, dir .. "/" .. name .. ".part"
        local present = mode(path)
        if present then
            -- Journal perdu, ou arrêt entre le rangement et son écriture : la reconnaître. Le reste n'est pas à nous.
            if not state.files[name] and present == "file" and lfs.attributes(path, "size") == entry.size
                    and hashOf(path) == entry.sha256 then
                os.rename(path, part)
                present = nil
            end
        end
        if not present and state.refused[entry.sha256] ~= version then
            if mode(part) ~= "file" and deadline and os.time() >= deadline then
                result.failed = result.failed + 1
            elseif mode(part) == "file" or download(account, entry, part) then
                local family, problem
                if signature(part) then family, problem = Fonts.probe(part) else problem = "ni TrueType ni OpenType" end
                if family and os.rename(part, path) then
                    ffiUtil.fsyncDirectory(dir)
                    state.files[name] = { sha256 = entry.sha256, size = entry.size, family = family }
                    state.gone[family] = nil
                    table.insert(result.added, path)
                elseif family or problem == "write" then
                    result.failed = result.failed + 1
                else
                    logger.warn("elzevir: police refusée :", name, problem)
                    state.refused[entry.sha256], state.refused_names[entry.sha256] = version, entry.name
                    table.insert(result.refused, entry.name)
                end
                save(journal, state)
            else
                result.failed = result.failed + 1
            end
            os.remove(part)
        end
    end
    return result
end

--- Dans KOReader

--- Rend utilisables sans redémarrer des polices qui viennent d'être rangées. Faux s'il faut redémarrer.
function Fonts.register(paths)
    if #paths == 0 then return true end
    local ok, problem = pcall(function()
        local known = {}
        for _i, path in ipairs(FontList.fontlist) do known[path] = true end
        -- `_readList` complète `fontinfo` ; sa liste, à part, répéterait les polices déjà connues.
        FontList._readList(setmetatable({ fontlist = {} }, { __index = FontList }), directory(), {})
        -- Tant qu'aucun livre n'a été ouvert, crengine n'est pas chargé : il lira `fontlist`.
        local cre = package.loaded["libs/libkoreader-cre"]
        for _i, path in ipairs(paths) do
            assert(FontList.fontinfo[path], path)
            if not known[path] then
                if cre then cre.registerFont(path) end
                table.insert(FontList.fontlist, path)
            end
        end
    end)
    if not ok then logger.warn("elzevir: polices utilisables au prochain démarrage", problem) end
    return ok
end

--- Livre qui s'ouvre avec une police retirée par la synchronisation : lui rendre la police par défaut de KOReader.
function Fonts.replaceGone(ui)
    local font = ui.font
    if not ui.rolling or not font or not font.font_face or mode(directory() .. "/" .. JOURNAL) ~= "file" then return end
    local _journal, state = openJournal(directory())
    if not next(state.gone) then return end
    local available = {}
    for _i, face in ipairs(require("document/credocument"):engineInit().getFontFaces()) do available[face] = true end
    local function isGone(face) return face and state.gone[face] and not available[face] end

    if isGone(G_reader_settings:readSetting("cre_font")) then G_reader_settings:delSetting("cre_font") end
    if isGone(font.font_face) then
        font.font_face = G_reader_settings:readSetting("cre_font") or ui.document.default_font
        ui.document:setFontFace(font.font_face)
    end
end

-- Style annoncé par un nom de fichier : le romain d'abord.
local function rank(name)
    name = name:lower()
    if name:find("regular", 1, true) then return 0 end
    return (name:find("bold", 1, true) and 2 or 0) + (name:find("ital", 1, true) and 1 or 0) + 1
end

--- Polices rangées par le module : liste de { family, styles = nombre de fichiers, file = chemin que comprend `Font` }, par
--- ordre alphabétique ; puis les noms des polices refusées. Lit seulement le journal.
function Fonts.list()
    local families, refused = {}, {}
    if mode(directory() .. "/" .. JOURNAL) ~= "file" then return families, refused end
    local _journal, state = openJournal(directory())
    local known = {}
    for name, entry in pairs(state.files) do
        local family = known[entry.family]
        if not family then
            family = { family = entry.family, styles = 0 }
            known[entry.family] = family
            table.insert(families, family)
        end
        family.styles = family.styles + 1
        if not family.name or rank(name) < rank(family.name) then family.name, family.file = name, FOLDER .. "/" .. name end
    end
    table.sort(families, function(a, b) return a.family:lower() < b.family:lower() end)
    for sha256 in pairs(state.refused) do table.insert(refused, state.refused_names[sha256] or "?") end
    table.sort(refused)
    return families, refused
end

return Fonts
