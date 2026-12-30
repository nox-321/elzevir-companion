--[[
« Tester la connexion » : une étape après l'autre, sans rien changer ni sur la liseuse ni sur le serveur.
]]

local lfs = require("libs/libkoreader-lfs")
local util = require("util")

local Net = require("elzevirnet")
local News = require("elzevirnews")

local Check = {}

-- Statut HTTP d'une étape → cause.
local function causeOf(code)
    if not code then return "unreachable" end
    if code == 401 then return "refused" end
    if code == 403 then return "forbidden" end
    if code == 429 then return "tooMany" end
    return "status"
end

--- Dans un sous-processus. `job` : { account = { address, username, password, server }, dir = dossier des livres, kosync =
--- réglages de progression }. Renvoie { server, credentials, catalog, folder, progress }, chacune { ok, cause, status,
--- version, free, certificate }, `cause` étant nil si l'étape a réussi. Une étape sans objet est absente.
function Check.run(job)
    local account, result = job.account, {}
    local is_dir = job.dir and lfs.attributes(job.dir, "mode") == "directory"
    result.folder = { ok = is_dir or false, cause = not is_dir and "missing" or nil,
        free = is_dir and util.diskUsage(job.dir).available or nil }

    local basic = { Authorization = Net.basicAuth(account.username, account.password) }
    local code, data, headers = Net.request("GET", account.address .. "/api/health")
    local certificate = headers and headers.certificate
    local answers = code == 200 and data ~= nil and data.state == "OK"
    result.server = { ok = answers, status = code, certificate = certificate,
        cause = not answers and (code and "notElzevir" or certificate and "untrusted" or "unreachable") or nil }
    if not answers then return result end

    local version, status = News.serverVersion(account)
    result.server.version = version
    if status == 404 or status == 200 and not version then -- serveur antérieur à la 1.5.0
        status = Net.request("GET", account.address .. "/device/backups", nil, basic)
    end
    result.credentials = { ok = status == 200, status = status, cause = status ~= 200 and causeOf(status) or nil }
    if status ~= 200 then return result end -- le reste échouerait pour la même raison

    code = Net.request("HEAD", account.address .. "/opds/recent", nil, basic)
    result.catalog = { ok = code == 200, status = code, cause = code ~= 200 and causeOf(code) or nil }
    if result.catalog.ok and not account.server.sync then result.catalog = { ok = false, cause = "unticked" } end

    local kosync = job.kosync or {}
    if not kosync.userkey or not kosync.username or not kosync.custom_server then
        result.progress = { ok = false, cause = "notConfigured" }
        return result
    end
    code, data, headers = Net.request("GET", kosync.custom_server:gsub("/+$", "") .. "/users/auth", nil,
        { ["x-auth-user"] = kosync.username, ["x-auth-key"] = kosync.userkey })
    local accepted = code == 200 and data ~= nil and data.authorized == "OK"
    certificate = headers and headers.certificate
    result.progress = { ok = accepted, status = code, certificate = certificate,
        cause = not accepted and (certificate and "untrusted" or causeOf(code)) or nil }
    if accepted and not kosync.auto_sync then result.progress = { ok = false, cause = "manual" } end
    return result
end

return Check
