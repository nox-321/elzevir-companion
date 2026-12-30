--[[ Échanges HTTP avec Elzevir. Rien n'est journalisé : les en-têtes et les corps contiennent des identifiants. ]]

local http = require("socket.http")
local json = require("json")
local ltn12 = require("ltn12")
local mime = require("mime")
local random = require("random")
local socket = require("socket")
local socketutil = require("socketutil")

local Formats = require("elzevirformats")
local Https = require("elzevirhttps")
local Lang = require("elzevirlang")
local t = Lang.t

-- Le serveur limite un document à 1 Mo ; au-delà, la réponse n'est pas la sienne.
local MAX_RESPONSE = 2 * 1024 * 1024
local CHUNK_SIZE = 16 * 1024
-- Sans pouvoir envoyer ni rien recevoir ; pas de limite au total. Le serveur ne répond à un livre qu'après l'avoir
-- vérifié et rangé : jusqu'à 300 Mo.
local UPLOAD_TIMEOUT_S = 120

local DOWNLOAD_TIMEOUT_S = 15 -- sans rien recevoir

local Net = {}

function Net.basicAuth(username, password)
    return "Basic " .. (mime.b64(username .. ":" .. password))
end

-- `request` : { method, url, headers, source, step }. Renvoie le statut (nil sans réponse), le corps JSON
-- (nil si autre chose) et les en-têtes. Serveur non reconnu : rien n'a été envoyé, et { certificate = cause } remplace les
-- en-têtes (causes : voir `Https.call`). Aucune redirection n'est suivie : elle emporterait les
-- identifiants vers une autre adresse.
local function exchange(request, headers, block_timeout, total_timeout)
    request.redirect = false
    request.headers["Accept"] = "application/json"
    request.headers["Accept-Language"] = Lang.current -- langue des messages d'erreur
    for name, value in pairs(headers or {}) do request.headers[name] = value end

    local chunks, size = {}, 0
    request.sink = function(chunk)
        if chunk then
            size = size + #chunk
            if size > MAX_RESPONSE then return nil, "réponse trop longue" end
            table.insert(chunks, chunk)
        end
        return 1
    end
    socketutil:set_timeout(block_timeout, total_timeout)
    local cause, ok, code, response_headers = Https.call(request.url, function() return socket.skip(1, http.request(request)) end)
    socketutil:reset_timeout()
    if cause then return nil, nil, { certificate = cause } end
    if not ok or type(code) ~= "number" then return nil end
    local decoded, data = pcall(json.decode, table.concat(chunks))
    return code, decoded and type(data) == "table" and data or nil, response_headers or {}
end

--- `body` : texte JSON, ou nil. Résultat : voir `exchange`.
function Net.request(method, url, body, headers)
    return exchange({
        method = method,
        url = url,
        headers = {
            ["Content-Type"] = body and "application/json" or nil,
            ["Content-Length"] = body and tostring(#body) or nil,
        },
        source = body and ltn12.source.string(body) or nil,
    }, headers, socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
end

--- Télécharge un petit fichier. `write(morceau)` renvoie faux pour arrêter. Renvoie le statut, nil si la réponse n'est pas
--- arrivée en entier. Aucune redirection n'est suivie.
function Net.download(url, headers, write)
    headers["Accept-Encoding"] = "identity"
    socketutil:set_timeout(DOWNLOAD_TIMEOUT_S, -1)
    local _cause, ok, done, code = Https.call(url, function()
        return http.request{
            url = url,
            headers = headers,
            redirect = false,
            sink = function(chunk, problem)
                if chunk then return write(chunk) and 1 or nil, "écriture impossible ou réponse trop longue" end
                return not problem and 1 or nil, problem
            end,
        }
    end)
    socketutil:reset_timeout()
    return ok and done and type(code) == "number" and code or nil
end

--- Envoie un livre ({ path, size, name }) dans le champ `file` d'un formulaire, lu au fur et à mesure.
--- `fields` : autres champs, nom → texte.
--- Résultat : voir `exchange` ; en quatrième, vrai si le fichier est illisible ou a changé de taille.
function Net.upload(url, file, headers, fields)
    local handle = io.open(file.path, "rb")
    if not handle or handle:seek("end") ~= file.size then
        if handle then handle:close() end
        return nil, nil, nil, true
    end
    handle:seek("set")

    local boundary = "elzevir-" .. random.uuid()
    -- `filename*` : un nom accentué écrit tel quel serait lu en latin-1 (RFC 5987).
    local name = file.name:match("[^/]+$"):gsub("[^%w%-._~]", function(c) return ("%%%02X"):format(c:byte()) end)
    local format, head = Formats.of(file.name), ""
    for key, value in pairs(fields or {}) do
        head = head .. "--" .. boundary .. "\r\nContent-Disposition: form-data; name=\"" .. key .. "\"\r\n\r\n" .. value .. "\r\n"
    end
    head = head .. "--" .. boundary .. "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"livre." .. format.id .. "\"; "
        .. "filename*=UTF-8''" .. name .. "\r\nContent-Type: " .. format.mime .. "\r\n\r\n"
    local tail = "\r\n--" .. boundary .. "--\r\n"

    local left, unreadable = file.size, false
    local source = ltn12.source.cat(ltn12.source.string(head), function()
        if left == 0 then return nil end
        local chunk = handle:read(math.min(CHUNK_SIZE, left))
        if not chunk then
            unreadable = true
            return nil, "fichier illisible"
        end
        left = left - #chunk
        return chunk
    end, ltn12.source.string(tail))

    -- Un serveur qui refuse (trop gros, trop d'envois) peut répondre et couper avant la fin de l'envoi :
    -- s'arrêter là et lire sa réponse.
    local function step(from, to)
        if from ~= source then return ltn12.pump.step(from, to) end
        local chunk, problem = from()
        if not chunk then return nil, problem end
        return to(chunk) and 1 or nil
    end

    local code, data, response_headers = exchange({
        method = "POST",
        url = url,
        headers = {
            ["Content-Type"] = "multipart/form-data; boundary=" .. boundary,
            ["Content-Length"] = tostring(#head + file.size + #tail),
        },
        source = source,
        step = step,
    }, headers, UPLOAD_TIMEOUT_S, -1)
    handle:close()
    if unreadable then return nil, nil, nil, true end
    return code, data, response_headers
end

--- Minutes d'attente demandées par une réponse 429.
function Net.retryMinutes(headers)
    return math.ceil((tonumber(headers["retry-after"]) or 900) / 60)
end

local CERTIFICATE_TEXTS = { date = "certificate.date", name = "certificate.name", store = "certificate.store", proxy = "certificate.proxy" }

--- Pourquoi le serveur n'a pas été reconnu, et quoi faire. `cause` : voir `Https.call` ; `here` : l'option est sur la page affichée.
function Net.explainCertificate(cause, here)
    return t(CERTIFICATE_TEXTS[cause] or "certificate.unknown", { date = Lang.date(os.time(), true) }) .. "\n\n"
        .. t(here and "certificate.remedyHere" or "certificate.remedy")
end

--- Message d'échec commun ; `not_found` : clé du texte pour un 404.
function Net.explain(code, data, headers, not_found)
    if not code and headers and headers.certificate then return Net.explainCertificate(headers.certificate) end
    if not code then return t("server.unreachable") end
    if code == 401 then return t("server.badCredentials") end
    if code == 429 then return t("server.tooMany", { minutes = Net.retryMinutes(headers) }) end
    if code == 404 then return t(not_found or "server.backupNotFound") end
    local detail = data and type(data.error) == "string" and "\n\n" .. data.error:sub(1, 200) or ""
    return t("server.failed", { status = code }) .. detail
end

return Net
