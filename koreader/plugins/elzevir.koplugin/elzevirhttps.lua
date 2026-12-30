--[[
Connexions HTTPS vérifiées : échanges avec le serveur (`Https.call`), et mise à jour du module (`Https.get`), dont le contenu
sera exécuté. Contrat de cette dernière : docs/SPEC-MAJ-MODULE.md §4.

COMMENT ÇA MARCHE
  · KOReader (`ssl.https`) ne vérifie aucun certificat. Ce connecteur exige une chaîne valable jusqu'à une autorité du
    magasin fourni par KOReader (`data/ca-bundle.crt`), puis contrôle lui-même l'adresse, nom ou IP : LuaSec ne le fait pas.
  · Rien n'est envoyé avant ces deux contrôles.
  · Avec le serveur : le temps d'un appel, le connecteur remplace celui de KOReader, y compris pour le plugin OPDS que la
    synchronisation utilise. Un proxy est traversé par un tunnel (`CONNECT`).
  · L'utilisateur peut accepter le certificat non vérifié d'une adresse (`unverified_servers` dans `settings/elzevir.lua`) :
    la demande passe alors telle quelle par KOReader. Ce choix n'est ni sauvegardé, ni restauré.
  · Mise à jour : ni proxy, ni exception. Les redirections sont suivies ici, et non par LuaSocket : chaque adresse repasse
    par la liste des hôtes et par une nouvelle connexion vérifiée.
]]

local http = require("socket.http")
local socket = require("socket")
local socketutil = require("socketutil")
local ssl = require("ssl")
local url_parser = require("socket.url")

local CA_FILE = "data/ca-bundle.crt" -- relatif au dossier de KOReader, son dossier courant
local PORT = 443
local MAX_REDIRECTS = 5
local SUBJECT_ALT_NAME = "2.5.29.17"

local HOSTS = {
    ["api.github.com"] = true,
    ["github.com"] = true,
    ["objects.githubusercontent.com"] = true,
    ["release-assets.githubusercontent.com"] = true,
}

local Https = {}

--- Hôte d'une adresse admise ; nil sinon. Ni identifiants, ni port, ni caractère douteux.
function Https.allowedHost(url)
    if type(url) ~= "string" or url:find("[%s%c\\]") then return end
    local host = url:match("^https://([%w%.%-]+)$") or url:match("^https://([%w%.%-]+)[/?]")
    return host and HOSTS[host] and host or nil
end

--- Un nom de certificat couvre-t-il cet hôte ? « * » vaut une étiquette entière, la première, et jamais tout
--- un domaine de premier niveau.
function Https.matchesHost(name, host)
    if type(name) ~= "string" then return false end
    name, host = name:lower(), host:lower()
    if name == host then return not name:find("*", 1, true) end
    local parent = name:match("^%*%.([%w%-]+%.[%w%.%-]+)$")
    return parent ~= nil and host:match("^[%w%-]+%.(.+)$") == parent
end

-- Forme complète d'une adresse IPv6 : huit groupes sans zéro inutile.
local function expand(address)
    local head, tail = address:lower():match("^(.-)::(.*)$")
    local groups, last = {}, {}
    for group in (head or address:lower()):gmatch("%x+") do table.insert(groups, tonumber(group, 16)) end
    for group in (tail or ""):gmatch("%x+") do table.insert(last, tonumber(group, 16)) end
    if head then for _i = #groups + #last + 1, 8 do table.insert(groups, 0) end end
    for _i, group in ipairs(last) do table.insert(groups, group) end
    return table.concat(groups, ":")
end

local function isAddress(host)
    return host:find(":", 1, true) ~= nil or host:find("^%d+%.%d+%.%d+%.%d+$") ~= nil
end

--- Les noms d'un certificat (extension `subjectAltName` de LuaSec) couvrent-ils cet hôte ? Une adresse IP doit y être comme
--- telle. Le nom du sujet (CN) est ignoré, comme dans les navigateurs.
function Https.certifies(names, host)
    host = host:gsub("%.$", "")
    if isAddress(host) then
        for _i, address in ipairs(names and names.iPAddress or {}) do
            if address == host or host:find(":", 1, true) and address:find(":", 1, true) and expand(address) == expand(host) then
                return true
            end
        end
        return false
    end
    for _i, name in ipairs(names and names.dNSName or {}) do
        if Https.matchesHost(name, host) then return true end
    end
    return false
end

-- Gardé : relire le magasin à chaque connexion serait long sur une liseuse.
local context
local function verifyingContext()
    if context then return context end
    local problem
    context, problem = ssl.newcontext{
        mode = "client",
        protocol = "any",
        options = { "all", "no_sslv2", "no_sslv3", "no_tlsv1", "no_tlsv1_1" },
        verify = { "peer", "fail_if_no_peer_cert" },
        cafile = CA_FILE,
    }
    return context, problem
end

-- Demande au proxy une connexion directe vers `host`. À appeler dans une fonction protégée par LuaSocket.
local function openTunnel(sock, proxy, host, port, state)
    local through = url_parser.parse(proxy)
    state.reason = "proxy"
    socket.try(through and through.scheme == "http" and through.host, "proxy inutilisable")
    state.reason = nil
    socket.try(sock:connect(through.host, tonumber(through.port) or 3128))
    local target = (host:find(":", 1, true) and "[" .. host .. "]" or host) .. ":" .. port
    local lines = { "CONNECT " .. target .. " HTTP/1.1", "Host: " .. target }
    if through.user and through.password then
        table.insert(lines, "Proxy-Authorization: Basic " .. (require("mime").b64(through.user .. ":" .. through.password)))
    end
    socket.try(sock:send(table.concat(lines, "\r\n") .. "\r\n\r\n"))
    local status = socket.try(sock:receive("*l"))
    local code = status:match("^HTTP/%S+ (%d%d%d)") or ""
    if code:sub(1, 1) ~= "2" then
        -- 502, 503, 504 : le proxy accepte, mais n'a pas joint le serveur.
        if code:sub(1, 1) == "4" or code == "501" then state.reason = "proxy" end
        socket.try(nil, "pas de tunnel par le proxy")
    end
    repeat local line = socket.try(sock:receive("*l")) until line == ""
end

-- Connexion pour LuaSocket. `state.reason` dit pourquoi le serveur n'a pas été reconnu : « store » (pas de magasin),
-- « unknown » (chaîne refusée), « name » (autre hôte) ou « proxy » (pas de tunnel) ; nil pour une simple coupure.
-- `state.host`, facultatif : seul hôte admis. `state.proxy`, facultatif : proxy à traverser.
local function connector(state)
    return function()
        local sock = socket.try(socket.tcp())
        local conn = {}
        function conn:connect(host, port) -- luacheck: ignore self
            socket.try(not state.host or host == state.host and port == PORT, "adresse inattendue")
            state.reached = { host = host, port = port }
            if state.proxy then
                openTunnel(sock, state.proxy, host, port, state)
            else
                socket.try(sock:connect(host, port))
            end
            state.reason = "store"
            sock = socket.try(ssl.wrap(sock, socket.try(verifyingContext())))
            state.reason = nil
            if not isAddress(host) then sock:sni((host:gsub("%.$", ""))) end
            sock:settimeout(http.TIMEOUT)
            local shaken, problem = sock:dohandshake()
            if not shaken then
                -- Seul un certificat refusé est nommé ainsi par LuaSec ; le reste est une coupure ou un délai.
                if tostring(problem):find("certificate", 1, true) then state.reason = "unknown" end
                socket.try(nil, problem)
            end
            state.reason = "unknown"
            socket.try(sock:getpeerverification() == true, "certificat non vérifié")
            local certificate = socket.try(sock:getpeercertificate(), "certificat absent")
            state.reason = "name"
            socket.try(Https.certifies((certificate:extensions() or {})[SUBJECT_ALT_NAME], host), "certificat établi pour un autre hôte")
            state.reason = nil
            return 1
        end
        -- Le reste (send, receive, close, getfd…) va à la connexion en cours.
        return setmetatable(conn, { __index = function(_, name)
            return function(_, ...) return sock[name](sock, ...) end
        end })
    end
end

--- Échanges avec le serveur

local accepted = {} -- adresses dont l'utilisateur accepte le certificat non vérifié

--- Protocole, hôte et port d'une adresse en https ; nil pour une autre.
function Https.origin(url)
    local parts = type(url) == "string" and url_parser.parse(url)
    if not parts or not parts.host or (parts.scheme or ""):lower() ~= "https" then return end
    local port = tonumber(parts.port) or PORT
    return "https://" .. parts.host:lower() .. (port ~= PORT and ":" .. port or "")
end

--- `origins` : adresse (`Https.origin`) → vrai.
function Https.setAccepted(origins)
    accepted = type(origins) == "table" and origins or {}
end

function Https.isAccepted(url)
    local origin = Https.origin(url)
    return origin ~= nil and accepted[origin] == true
end

-- Une chaîne refusée l'est-elle à cause des dates ? Nouvelle connexion, sans rien envoyer : LuaSec ne dit pas la cause.
local function isOutdated(state)
    local found
    socket.protect(function()
        local sock = socket.try(socket.tcp())
        local try = socket.newtry(function() sock:close() end)
        if state.proxy then
            openTunnel(sock, state.proxy, state.reached.host, state.reached.port, {})
        else
            try(sock:connect(state.reached.host, state.reached.port))
        end
        sock = try(ssl.wrap(sock, { mode = "client", protocol = "any", verify = "none" }))
        if not isAddress(state.reached.host) then sock:sni(state.reached.host) end
        sock:settimeout(http.TIMEOUT)
        try(sock:dohandshake())
        found = not try(sock:getpeercertificate()):validat(os.time())
        sock:close()
    end)()
    return found == true
end

--- Appelle `func`, dont les demandes en https par LuaSocket sont alors vérifiées. `url` : adresse du serveur ; en http, ou si
--- son certificat est accepté sans vérification, rien ne change. Renvoie la cause si le serveur n'a pas été reconnu
--- (« date », « name », « unknown », « store » ou « proxy »), sinon nil, puis ce que renvoie `pcall(func)`.
function Https.call(url, func)
    if not Https.origin(url) or Https.isAccepted(url) then return nil, pcall(func) end
    local https, state = http.schemes.https, { proxy = http.PROXY }
    local create = https.create
    http.PROXY = nil -- LuaSocket confierait la demande en clair au proxy
    https.create = function()
        state.reason = nil
        return connector(state)
    end
    local results = { n = 0 }
    local function keep(...) results = { n = select("#", ...), ... } end
    keep(pcall(func))
    http.PROXY, https.create = state.proxy, create
    if state.reason == "unknown" then
        local ok, outdated = pcall(isOutdated, state)
        if ok and outdated then state.reason = "date" end
    end
    return state.reason, unpack(results, 1, results.n)
end

--- Mise à jour du module

--- Télécharge `url`, `max_size` octets au plus et en `max_seconds` au plus. Renvoie le contenu et les en-têtes, ou
--- nil et la cause : { kind = « untrusted » (vérification impossible ou refusée), « host » (adresse non admise),
--- « proxy », « network », « size » ou « status », status, headers, detail }.
function Https.get(url, max_size, max_seconds, headers)
    if http.PROXY then return nil, { kind = "proxy" } end
    local deadline = os.time() + max_seconds
    for _i = 0, MAX_REDIRECTS do
        local host = Https.allowedHost(url)
        if not host then return nil, { kind = "host", detail = url } end

        local state, chunks, size, too_big = { host = host }, {}, 0, false
        socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
        local called, done, code, response = pcall(http.request, {
            url = url,
            headers = headers,
            redirect = false,
            create = connector(state),
            port = PORT,
            sink = function(chunk)
                if chunk then
                    size = size + #chunk
                    too_big = size > max_size
                    if too_big then return nil, "réponse trop longue" end
                    if os.time() > deadline then return nil, "délai dépassé" end
                    table.insert(chunks, chunk)
                end
                return 1
            end,
        })
        socketutil:reset_timeout()

        if not called or not done or type(code) ~= "number" then
            local kind = state.reason and "untrusted" or too_big and "size" or "network"
            return nil, { kind = kind, detail = tostring(called and code or done) }
        end
        if code == 200 then return table.concat(chunks), response end
        if code ~= 301 and code ~= 302 and code ~= 303 and code ~= 307 and code ~= 308 then
            return nil, { kind = "status", status = code, headers = response }
        end
        url = response.location
    end
    return nil, { kind = "network", detail = "trop de redirections" }
end

return Https
