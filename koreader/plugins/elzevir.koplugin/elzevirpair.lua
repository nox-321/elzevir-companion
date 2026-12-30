--[[
Association de la liseuse par un code, sans mot de passe à saisir. Contrat : docs/SPEC-APPAIRAGE.md.

COMMENT ÇA MARCHE
  · La liseuse demande un code et l'affiche ; l'utilisateur le saisit sur le site d'Elzevir et confirme. La liseuse, qui
    demande régulièrement si c'est fait, reçoit alors un accès qui lui est propre.
  · Cet accès n'est envoyé qu'une fois. Une réponse déjà en route quand la page se ferme est donc encore attendue, et
    enregistrée.
  · Une coupure du réseau pendant l'attente n'arrête rien : le code reste valable jusqu'à son échéance.
  · Le jeton d'attente (`poll_token`) et l'accès ne sont ni affichés, ni enregistrés ailleurs que dans les réglages OPDS, ni
    écrits dans crash.log.
]]

local UIManager = require("ui/uimanager")
local json = require("json")

local Net = require("elzevirnet")
local Task = require("elzevirtask")

local MIN_INTERVAL_S, MAX_INTERVAL_S = 2, 60
local MAX_LIFETIME_S = 3600

local Pair = {}
Pair.__index = Pair

local function clamp(value, default, min, max)
    return math.max(min, math.min(max, tonumber(value) or default))
end

local function post(url, payload)
    return Net.request("POST", url, json.encode(payload))
end

-- Dans un sous-processus.
local function ask(address, path, payload)
    local code, data, headers = post(address .. path, payload)
    return { code = code, data = data, retry = headers and headers["retry-after"], certificate = headers and headers.certificate }
end

--- Cause d'un refus de code : « unreachable », « untrusted », « forbidden » (pas de HTTPS), « tooOld », « tooMany », « busy » ou « status ».
function Pair.causeOf(answer)
    local code = answer and answer.code
    if not code then return answer and answer.certificate and "untrusted" or "unreachable" end
    if code == 403 then return "forbidden" end
    if code == 429 then return "tooMany" end
    if code == 503 then return "busy" end
    -- Un serveur antérieur répond 404, ou la page du site.
    if code == 404 or code == 200 then return "tooOld" end
    return "status"
end

--- « K7M4PX » → « K7M 4PX ».
function Pair.display(code)
    return code:sub(1, 3) .. " " .. code:sub(4)
end

--- Demande un code au serveur `address` pour la liseuse `identity` ({ device_id, name, model }). `on_change(self)` est
--- appelée quand `status` change : « asking », « waiting » (`code`, `expires_at`), « expired », « failed » (`cause`,
--- `http_status`, `minutes`, `certificate`) ; `on_access({ username, token })` une seule fois, si l'association est confirmée.
function Pair.start(address, identity, on_change, on_access)
    local self = setmetatable({ address = address, on_change = on_change, on_access = on_access, status = "asking" }, Pair)
    self.tick = function() self:poll() end
    self.cancel = Task.run(function()
        return ask(address, "/device/pair", { device_id = identity.device_id, name = identity.name, model = identity.model })
    end, function(answer)
        self.cancel = nil
        if self.stopped then return end
        local data = answer and answer.data
        local code = answer and answer.code == 201 and data and data.code
        if type(code) ~= "string" or not code:find("^%w%w%w%w%w%w$") or type(data.poll_token) ~= "string" then
            self.cause, self.http_status = Pair.causeOf(answer), answer and answer.code
            self.certificate = answer and answer.certificate
            self.minutes = math.ceil((tonumber(answer and answer.retry) or 900) / 60)
            return self:set("failed")
        end
        self.code, self.poll_token = code, data.poll_token
        self.interval = clamp(data.interval, 5, MIN_INTERVAL_S, MAX_INTERVAL_S)
        self.expires_at = os.time() + clamp(data.expires_in, 600, 1, MAX_LIFETIME_S)
        self:set("waiting")
        UIManager:scheduleIn(self.interval, self.tick)
    end)
    return self
end

function Pair:set(status)
    self.status = status
    if not self.stopped then self.on_change(self) end
end

--- Minutes de validité restantes du code, arrondies au-dessus.
function Pair:minutesLeft()
    return math.max(0, math.ceil((self.expires_at - os.time()) / 60))
end

function Pair:poll()
    if self.stopped or self.status ~= "waiting" then return end
    local minutes = self:minutesLeft()
    if minutes == 0 then return self:set("expired") end
    if minutes ~= self.shown_minutes then
        self.shown_minutes = minutes
        self.on_change(self)
    end
    local address, token = self.address, self.poll_token
    self.polling = true
    Task.run(function() return ask(address, "/device/pair/poll", { poll_token = token }) end, function(answer)
        self.polling = false
        local code, data = answer and answer.code, answer and answer.data
        if code == 200 and data and type(data.username) == "string" and type(data.token) == "string"
                and #data.token <= 200 and data.token:find("^[%w_-]+$") then
            self.status, self.poll_token = "done", nil
            return self.on_access({ username = data.username, token = data.token }) -- même si la page est fermée
        end
        if self.stopped then return end
        if code == 410 or code == 404 then return self:set("expired") end
        local delay = self.interval
        if code == 429 then delay = clamp(answer.retry, 60, self.interval, 900) end
        UIManager:scheduleIn(delay, self.tick)
    end)
end

--- La page est quittée : plus rien n'est demandé. Une réponse déjà en route est encore reçue.
function Pair:stop()
    self.stopped = true
    UIManager:unschedule(self.tick)
    if self.cancel then self.cancel() end
    self.cancel = nil
end

return Pair
