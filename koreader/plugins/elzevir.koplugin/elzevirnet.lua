--[[ Échanges HTTP avec Elzevir. Rien n'est journalisé : les en-têtes et les corps contiennent des identifiants. ]]

local http = require("socket.http")
local json = require("json")
local ltn12 = require("ltn12")
local mime = require("mime")
local socket = require("socket")
local socketutil = require("socketutil")

local Lang = require("elzevirlang")

-- Le serveur limite un document à 1 Mo ; au-delà, la réponse n'est pas la sienne.
local MAX_RESPONSE = 2 * 1024 * 1024

local Net = {}

function Net.basicAuth(username, password)
    return "Basic " .. (mime.b64(username .. ":" .. password))
end

-- Renvoie le statut (nil sans réponse), le corps JSON (nil si autre chose) et les en-têtes.
-- Aucune redirection n'est suivie : elle emporterait les identifiants vers une autre adresse.
function Net.request(method, url, body, headers)
    local all_headers = {
        ["Accept"] = "application/json",
        ["Accept-Language"] = Lang.current, -- langue des messages d'erreur
        ["Content-Type"] = body and "application/json" or nil,
        ["Content-Length"] = body and tostring(#body) or nil,
    }
    for name, value in pairs(headers or {}) do all_headers[name] = value end

    local chunks, size = {}, 0
    socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
    local ok, code, response_headers = pcall(function()
        return socket.skip(1, http.request{
            url = url,
            method = method,
            headers = all_headers,
            redirect = false,
            source = body and ltn12.source.string(body) or nil,
            sink = function(chunk)
                if chunk then
                    size = size + #chunk
                    if size > MAX_RESPONSE then return nil, "réponse trop longue" end
                    table.insert(chunks, chunk)
                end
                return 1
            end,
        })
    end)
    socketutil:reset_timeout()
    if not ok or type(code) ~= "number" then return nil end
    local decoded, data = pcall(json.decode, table.concat(chunks))
    return code, decoded and type(data) == "table" and data or nil, response_headers or {}
end

return Net
