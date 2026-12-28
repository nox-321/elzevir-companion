--[[
Messages du module dans `crash.log`, le journal de KOReader, pour les lire sur la liseuse.

Le module n'y écrit ni mot de passe ni clé ; ce qui y ressemblerait est tout de même masqué ici.
]]

local DataStorage = require("datastorage")

local MAX_BYTES = 256 * 1024 -- fin du fichier : il peut être très gros
local MAX_LINES = 200
local MAX_LENGTH = 400
local HIDDEN = "•••"

local Journal = {}

--- Masque ce qui ressemble à un secret, et les textes de `secrets`.
function Journal.redact(line, secrets)
    for _i, secret in ipairs(secrets or {}) do
        if #secret >= 4 then
            local start = 1
            while true do
                local from, to = line:find(secret, start, true)
                if not from then break end
                line = line:sub(1, from - 1) .. HIDDEN .. line:sub(to + 1)
                start = from + #HIDDEN
            end
        end
    end
    line = line:gsub("elz_%l+_[%w_-]+", HIDDEN)
    line = line:gsub("([Bb]asic%s+)[%w+/=]+", "%1" .. HIDDEN):gsub("([Bb]earer%s+)[%w%._~+/=-]+", "%1" .. HIDDEN)
    line = line:gsub("(://)[^/%s@]+@", "%1" .. HIDDEN .. "@")
    return (line:gsub("(%f[%a][%a_-]*[Pp]assword[\"']?%s*[=:]%s*)[^%s,;}]+", "%1" .. HIDDEN)
        :gsub("(%f[%a][%a_-]*[Kk]ey[\"']?%s*[=:]%s*)[^%s,;}]+", "%1" .. HIDDEN)
        :gsub("(%f[%a][%a_-]*[Tt]oken[\"']?%s*[=:]%s*)[^%s,;}]+", "%1" .. HIDDEN))
end

--- « 12/28/26-08:12:42 INFO  elzevir: message » donne { time, text }. Nil pour une ligne qui n'est pas du module.
function Journal.parse(line, secrets)
    if not line:lower():find("elzevir", 1, true) then return end
    local month, day, time, text = line:match("^(%d%d)/(%d%d)/%d%d%-(%d%d:%d%d:%d%d)%s+%u+%s+(.*)$")
    if not month then return end
    text = text:gsub("^elzevir[%w-]*:%s*", "")
    return { time = day .. "/" .. month .. " " .. time, text = Journal.redact(text, secrets):sub(1, MAX_LENGTH):gsub("[\192-\255][\128-\191]*$", "") }
end

--- Derniers messages, le plus récent d'abord : liste de { time, text }. Nil si le journal n'existe pas.
function Journal.read(secrets, path)
    local file = io.open(path or DataStorage:getDataDir() .. "/crash.log", "rb")
    if not file then return end
    local size = file:seek("end")
    file:seek("set", math.max(0, size - MAX_BYTES))
    local content = file:read("*a")
    file:close()
    if size > MAX_BYTES then content = content:gsub("^[^\n]*\n", "") end -- première ligne coupée
    local lines, messages = {}, {}
    for line in content:gmatch("[^\r\n]+") do table.insert(lines, line) end
    for i = #lines, 1, -1 do
        local message = Journal.parse(lines[i], secrets)
        if message then table.insert(messages, message) end
        if #messages == MAX_LINES then break end
    end
    return messages
end

return Journal
