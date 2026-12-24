--[[
Téléchargements HTTPS vérifiés, pour la mise à jour du module : ce qui arrive ici sera exécuté.
Contrat : docs/SPEC-MAJ-MODULE.md §4.

COMMENT ÇA MARCHE
  · KOReader (`ssl.https`) ne vérifie aucun certificat. Ce connecteur exige une chaîne valable jusqu'à
    une autorité du magasin fourni par KOReader (`data/ca-bundle.crt`), puis contrôle lui-même le nom
    d'hôte : LuaSec ne le fait pas.
  · Rien n'est envoyé avant ces deux contrôles, et il n'existe pas de repli : sans magasin, ou à travers
    un proxy HTTP, la demande échoue.
  · Les redirections sont suivies ici, et non par LuaSocket : chaque adresse repasse par la liste des hôtes
    et par une nouvelle connexion vérifiée.
]]

local http = require("socket.http")
local socket = require("socket")
local socketutil = require("socketutil")
local ssl = require("ssl")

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

-- Les noms du sujet (CN) sont ignorés, comme dans les navigateurs.
local function certifies(certificate, host)
    local names = (certificate:extensions() or {})[SUBJECT_ALT_NAME]
    for _i, name in ipairs(names and names.dNSName or {}) do
        if Https.matchesHost(name, host) then return true end
    end
    return false
end

-- Connexion pour LuaSocket. `state.untrusted` est posé quand l'échec vient de la vérification.
local function connector(url_host, state)
    return function()
        local sock = socket.try(socket.tcp())
        local conn = {}
        function conn:connect(host, port)
            socket.try(host == url_host and port == PORT, "adresse inattendue")
            socket.try(sock:connect(host, port))
            state.untrusted = true
            local secured = socket.try(ssl.wrap(sock, {
                mode = "client",
                protocol = "any",
                options = { "all", "no_sslv2", "no_sslv3", "no_tlsv1", "no_tlsv1_1" },
                verify = { "peer", "fail_if_no_peer_cert" },
                cafile = CA_FILE,
            }))
            sock = secured
            sock:sni(host)
            sock:settimeout(http.TIMEOUT)
            local shaken, problem = sock:dohandshake()
            if not shaken then
                -- Seul un certificat refusé est nommé ainsi par LuaSec ; le reste est une coupure ou un délai.
                state.untrusted = tostring(problem):find("certificate", 1, true) ~= nil
                socket.try(nil, problem)
            end
            socket.try(sock:getpeerverification() == true, "certificat non vérifié")
            local certificate = socket.try(sock:getpeercertificate(), "certificat absent")
            socket.try(certifies(certificate, host), "certificat établi pour un autre hôte")
            state.untrusted = false
            return 1
        end
        -- Le reste (send, receive, close, getfd…) va à la connexion en cours.
        return setmetatable(conn, { __index = function(_, name)
            return function(_, ...) return sock[name](sock, ...) end
        end })
    end
end

--- Télécharge `url`, `max_size` octets au plus et en `max_seconds` au plus. Renvoie le contenu et les en-têtes, ou
--- nil et la cause : { kind = « untrusted » (vérification impossible ou refusée), « host » (adresse non admise),
--- « proxy », « network », « size » ou « status », status, headers, detail }.
function Https.get(url, max_size, max_seconds, headers)
    if http.PROXY then return nil, { kind = "proxy" } end
    local deadline = os.time() + max_seconds
    for _i = 0, MAX_REDIRECTS do
        local host = Https.allowedHost(url)
        if not host then return nil, { kind = "host", detail = url } end

        local state, chunks, size, too_big = {}, {}, 0, false
        socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
        local called, done, code, response = pcall(http.request, {
            url = url,
            headers = headers,
            redirect = false,
            create = connector(host, state),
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
            local kind = state.untrusted and "untrusted" or too_big and "size" or "network"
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
