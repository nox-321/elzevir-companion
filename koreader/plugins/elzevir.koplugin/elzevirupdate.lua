--[[
Mise à jour du module depuis ses releases GitHub. Contrat : docs/SPEC-MAJ-MODULE.md §3.

COMMENT ÇA MARCHE
  · `check` et `prepare` s'exécutent dans un sous-processus (`elzevirtask.lua`) : lire la dernière release,
    télécharger, vérifier l'empreinte, décompresser à part et contrôler. Le module en place n'est pas touché.
  · `install` et `restore` ne font que renommer des dossiers voisins ; un renommage impossible défait les
    précédents. KOReader ne charge que les dossiers en « .koplugin » :
        elzevir.koplugin.precedent   version précédente, gardée pour revenir en arrière
        elzevir.koplugin.nouveau     version en préparation
        elzevir.koplugin.ancien      le temps d'un échange
  · Rien du module téléchargé n'est exécuté avant le redémarrage : les fichiers Lua sont compilés seulement.
]]

local Archiver = require("ffi/archiver")
local ffiUtil = require("ffi/util")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local sha2 = require("ffi/sha2")

local Https = require("elzevirhttps")
local Lang = require("elzevirlang")

local REPOSITORY = "nox-321/elzevir-companion"
local FOLDER = "elzevir.koplugin"

local PREVIOUS, STAGING, SPARE = ".precedent", ".nouveau", ".ancien"

-- Le module pèse moins de 1 Mo ; au-delà de ces limites, ce n'est pas lui.
local MAX_RESPONSE = 1024 * 1024
local MAX_TRANSLATION = 64 * 1024
local MAX_ARCHIVE = 5 * 1024 * 1024
local MAX_UNPACKED = 20 * 1024 * 1024
local MAX_ENTRIES = 500
local CHECK_TIMEOUT_S = 30
local DOWNLOAD_TIMEOUT_S = 300
local MAX_NOTES = 600
local MAX_NOTE_LINES = 12

local Update = {}

--- Versions

local function parse(version)
    local major, minor, patch = tostring(version):match("^(%d%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)$")
    return major and { tonumber(major), tonumber(minor), tonumber(patch) } or nil
end

function Update.isNewer(version, current)
    local a, b = parse(version), parse(current)
    if not a or not b then return false end
    for i = 1, 3 do
        if a[i] ~= b[i] then return a[i] > b[i] end
    end
    return false
end

local function readFile(path)
    local file = io.open(path, "rb")
    if not file then return end
    local content = file:read("*a")
    file:close()
    return content
end

local function versionOf(folder)
    local version = (readFile(folder .. "/_meta.lua") or ""):match('\n%s*version = "([%d.]+)"')
    return parse(version) and version or nil
end

--- Fichiers

local function mode(path)
    return lfs.symlinkattributes(path, "mode")
end

-- Un lien est retiré, jamais suivi.
local function purge(path)
    local kind = mode(path)
    if not kind then return true end
    if kind == "directory" then
        for name in lfs.dir(path) do
            if name ~= "." and name ~= ".." and not purge(path .. "/" .. name) then return false end
        end
    end
    return os.remove(path) and true or false
end

local function writeFile(path, content)
    local file = io.open(path, "wb")
    if not file then return false end
    local ok = file:write(content) and file:flush() and true or false
    if ok then ffiUtil.fsyncOpenedFile(file) end
    return file:close() and ok or false
end

-- Applique des renommages dans l'ordre ; si l'un échoue, défait les précédents.
local function renameAll(moves)
    for i, move in ipairs(moves) do
        local ok, problem = os.rename(move[1], move[2])
        if not ok then
            logger.warn("elzevir: dossier du module non renommé", problem)
            for j = i - 1, 1, -1 do os.rename(moves[j][2], moves[j][1]) end
            return false
        end
    end
    ffiUtil.fsyncDirectory(moves[1][1]:match("^(.+)/") or ".")
    return true
end

--- Contrôle d'un module

--- Chemin d'une entrée de l'archive, relatif au dossier du module ("" pour lui-même) ; nil s'il en sort ou s'il
--- contient autre chose que des lettres sans accent, des chiffres, « . », « _ » et « - ».
function Update.relativePath(entry_path)
    local path = entry_path:gsub("/$", "")
    if path == FOLDER then return "" end
    if path:sub(1, #FOLDER + 1) ~= FOLDER .. "/" then return end
    path = path:sub(#FOLDER + 2)
    if path == "" or path:find("[^%w%._%-/]") or path:find("//", 1, true) or path:find("^/") or path:find("/$") then return end
    for part in path:gmatch("[^/]+") do
        if part:find("^%.") or part:find("%.$") then return end
    end
    return path
end

-- Fichiers d'un dossier, sous-dossiers compris : chemin relatif → vrai. nil s'il contient autre chose.
local function listFiles(folder, prefix, files)
    files, prefix = files or {}, prefix or ""
    for name in lfs.dir(folder) do
        if name ~= "." and name ~= ".." then
            local kind = mode(folder .. "/" .. name)
            if kind == "directory" then
                if not listFiles(folder .. "/" .. name, prefix .. name .. "/", files) then return end
            elseif kind == "file" then
                files[prefix .. name] = true
            else
                return
            end
        end
    end
    return files
end

--- Le dossier contient-il un module complet, de cette version, dont tous les fichiers Lua se compilent ? Sinon,
--- la raison en second.
function Update.verify(folder, version)
    if mode(folder) ~= "directory" then return false, "dossier absent" end
    local files = listFiles(folder)
    if not files then return false, "ni fichier ni dossier" end
    for _i, name in ipairs{ "main.lua", "_meta.lua", "elzevirlang.lua", "elzevirlocales/en.lua" } do
        if not files[name] then return false, "absent : " .. name end
    end
    if versionOf(folder) ~= version then return false, "version différente : " .. tostring(versionOf(folder)) end
    for name in pairs(files) do
        if name:find("%.lua$") then
            local source = readFile(folder .. "/" .. name)
            -- Du code déjà compilé (premier octet 27) échapperait à la vérification de LuaJIT.
            if not source or not source:find("%S") or source:byte() == 27 then return false, "illisible : " .. name end
            local chunk, problem = loadstring(source, "@" .. name)
            if not chunk then return false, problem end
            for needed in source:gmatch('%("(elzevir%l+)"') do
                if not files[needed .. ".lua"] then return false, "absent : " .. needed .. ".lua" end
            end
        end
    end
    return true
end

-- Décompresse l'archive dans `target`, déjà créé. Renvoie vrai, ou faux et { kind, detail }.
local function unpackArchive(archive, target)
    local function refuse(detail) return false, { kind = "package", detail = detail } end
    local reader = Archiver.Reader:new()
    if not reader:open(archive) then return refuse("archive illisible") end
    local seen, count, total = {}, 0, 0
    local folders = { [target] = true }
    for entry in reader:iterate() do
        local path = Update.relativePath(entry.path)
        count, total = count + 1, total + (tonumber(entry.size) or 0)
        if not path or count > MAX_ENTRIES or total > MAX_UNPACKED then return refuse("entrée refusée : " .. entry.path) end
        -- La mémoire de la liseuse (FAT) ne distingue pas les majuscules.
        if seen[path:lower()] then return refuse("entrée en double : " .. entry.path) end
        seen[path:lower()] = true
        if entry.mode == "file" and path ~= "" then
            local content = reader:extractToMemory(entry.index)
            if not content then return refuse("entrée illisible : " .. entry.path) end
            local folder = target
            for part in path:gmatch("([^/]+)/") do
                folder = folder .. "/" .. part
                if not folders[folder] then lfs.mkdir(folder) end
                folders[folder] = true
            end
            if not writeFile(target .. "/" .. path, content) then return false, { kind = "write", detail = path } end
        elseif entry.mode ~= "directory" then
            return refuse("ni fichier ni dossier : " .. entry.path)
        end
    end
    local problem = reader.err
    reader:close()
    if problem then return refuse(problem) end
    for folder in pairs(folders) do ffiUtil.fsyncDirectory(folder) end
    return true
end

--- Dans le sous-processus

local function get(url, max_size, max_seconds, current)
    return Https.get(url, max_size, max_seconds, {
        ["Accept"] = url:find("^https://api%.") and "application/vnd.github+json" or "*/*",
        -- Celui de KOReader contient le modèle de la liseuse.
        ["User-Agent"] = FOLDER .. "/" .. current,
    })
end

-- Début des notes : la fenêtre ne défile pas. Sans l'empreinte ajoutée par release.yml.
local function shorten(notes)
    notes = notes:gsub("SHA%-256: [^\n]*", ""):gsub("[%z\1-\9\11-\31\127]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    local lines, size = {}, 0
    for line in (notes .. "\n"):gmatch("(.-)\n") do
        local room = MAX_NOTES - size
        if #lines == MAX_NOTE_LINES or room <= 0 then
            table.insert(lines, "…")
            break
        elseif #line > room then
            line = line:sub(1, room):gsub("[\192-\255]?[\128-\191]*$", "") .. "…" -- pas de caractère coupé
        end
        size = size + #line
        table.insert(lines, line)
    end
    return table.concat(lines, "\n")
end

local function downloadUrl(version, name)
    return "https://github.com/" .. REPOSITORY .. "/releases/download/v" .. version .. "/" .. name
end

-- Notes dans la langue du module, publiées à côté de l'archive (`notes-fr.md`) ; nil si elles manquent.
local function translatedNotes(version, current)
    if Lang.shown == "en" then return end
    local notes = get(downloadUrl(version, "notes-" .. Lang.shown .. ".md"), MAX_TRANSLATION, CHECK_TIMEOUT_S, current)
    notes = notes and shorten(notes)
    return notes ~= "" and notes or nil
end

--- Dernière release : { version, notes }, ou { problem }. Notes en anglais si elles ne sont pas traduites.
function Update.check(current)
    local body, problem = get("https://api.github.com/repos/" .. REPOSITORY .. "/releases/latest",
        MAX_RESPONSE, CHECK_TIMEOUT_S, current)
    if not body then return { problem = problem } end
    local ok, release = pcall(json.decode, body)
    local tag = ok and type(release) == "table" and release.tag_name
    local version = type(tag) == "string" and tag:match("^v(.+)$")
    if not parse(version) then return { problem = { kind = "answer", detail = tostring(tag) } } end
    -- Elles ne sont montrées que pour une version plus récente.
    local notes = Update.isNewer(version, current) and translatedNotes(version, current)
    return { version = version, notes = notes or type(release.body) == "string" and shorten(release.body) or "" }
end

--- Télécharge et contrôle cette version ; elle est ensuite prête pour `install`. Renvoie { ready = vrai } ou { problem }.
function Update.prepare(path, version, current)
    local staging = path .. STAGING
    local function fail(problem)
        purge(staging)
        return { problem = problem }
    end

    local name = "elzevir-koplugin-" .. version .. ".zip"
    local url = downloadUrl(version, name)
    local checksum, problem = get(url .. ".sha256", 1024, CHECK_TIMEOUT_S, current)
    if not checksum then return fail(problem) end
    local expected = checksum:match("^(%x+)%s")
    if not expected or #expected ~= 64 then return fail({ kind = "answer", detail = "empreinte illisible" }) end
    local archive
    archive, problem = get(url, MAX_ARCHIVE, DOWNLOAD_TIMEOUT_S, current)
    if not archive then return fail(problem) end
    if sha2.sha256(archive) ~= expected:lower() then return fail({ kind = "checksum" }) end

    local file, target = staging .. "/archive.zip", staging .. "/" .. FOLDER
    if not purge(staging) or not lfs.mkdir(staging) or not lfs.mkdir(target) or not writeFile(file, archive) then
        return fail({ kind = "write" })
    end
    local done
    done, problem = unpackArchive(file, target)
    if not done then return fail(problem) end
    local valid, reason = Update.verify(target, version)
    if not valid then return fail({ kind = "package", detail = reason }) end
    return { ready = true }
end

--- Sur place

--- Met la version préparée à la place du module, qui devient la version précédente. Faux si rien n'a changé.
function Update.install(path)
    if not purge(path .. SPARE) then return false end
    local moves = { { path, path .. PREVIOUS }, { path .. STAGING .. "/" .. FOLDER, path } }
    if mode(path .. PREVIOUS) then table.insert(moves, 1, { path .. PREVIOUS, path .. SPARE }) end
    if not renameAll(moves) then return false end
    purge(path .. SPARE)
    purge(path .. STAGING)
    return true
end

--- Version précédente conservée ; nil s'il n'y en a pas.
function Update.previousVersion(path)
    return versionOf(path .. PREVIOUS)
end

--- Échange le module et la version précédente. Faux si rien n'a changé, avec la raison en second si celle-ci est abîmée.
function Update.restore(path)
    local previous = path .. PREVIOUS
    local valid, reason = Update.verify(previous, versionOf(previous))
    if not valid then return false, reason end
    if not purge(path .. SPARE) then return false end
    return renameAll{ { path, path .. SPARE }, { previous, path }, { path .. SPARE, previous } }
end

--- Au démarrage : efface les restes d'une mise à jour interrompue, ou finit un échange coupé en route.
function Update.cleanUp(path)
    if mode(path .. SPARE) then
        if mode(path .. PREVIOUS) then
            purge(path .. SPARE)
        else
            os.rename(path .. SPARE, path .. PREVIOUS)
        end
    end
    purge(path .. STAGING)
end

return Update
