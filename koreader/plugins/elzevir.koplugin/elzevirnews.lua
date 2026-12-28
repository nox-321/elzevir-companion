--[[
Nouvelle version du module, et version du serveur : une demande par jour au plus, seulement quand le réseau est déjà là. Le
Wi-Fi n'est jamais allumé pour ça. Rien n'est téléchargé ni installé.

  · Elle se fait à la fin d'une synchronisation, ou à l'ouverture des réglages si la liseuse est connectée.
  · `news` dans `settings/elzevir.lua` : { tried = dernière tentative, checked = dernière réponse, version, notes,
    server = version du serveur }. Une tentative échouée compte : pas d'acharnement. Une synchronisation arrêtée avant d'en
    arriver là ne compte pas.
  · Option « Vérifier automatiquement » (`update_notify`) : désactivée, GitHub n'est pas interrogé et rien n'est signalé.
]]

local Net = require("elzevirnet")
local Update = require("elzevirupdate")

local KEY = "news"
local OPTION = "update_notify"
local INTERVAL_S = 24 * 60 * 60

local News = {}

local listener = function() end

local function read(state)
    local news = state:readSetting(KEY)
    return type(news) == "table" and news or {}
end

local function save(state, news)
    state:saveSetting(KEY, news)
    state:flush()
    listener()
end

--- `func` est appelée après chaque changement.
function News.onChange(func)
    listener = func
end

--- Ce qu'il faut demander, pour `News.run` ; nil si c'est trop tôt.
function News.due(state, current)
    local news = read(state)
    local elapsed = os.time() - (news.tried or 0)
    if elapsed >= 0 and elapsed < INTERVAL_S then return end
    return { current = current, update = News.isEnabled(state) }
end

--- Option « Vérifier automatiquement ».
function News.isEnabled(state)
    return state:nilOrTrue(OPTION)
end

function News.setEnabled(state, enabled)
    state:saveSetting(OPTION, enabled)
    local news = read(state)
    -- Dernière demande sans réponse de GitHub, qu'on n'interrogeait peut-être pas : ne pas attendre demain.
    if enabled and (news.checked or 0) < (news.tried or 0) then news.tried = nil end
    save(state, news)
end

--- Le compte vient de changer : la version du serveur est à redemander.
function News.forgetServer(state)
    local news = read(state)
    news.server, news.tried = nil, nil
    save(state, news)
end

--- Version du serveur ; nil s'il ne la dit pas (antérieur à la 1.5.0). Le statut en second. Bloque.
function News.serverVersion(account)
    local code, data = Net.request("GET", account.address .. "/device/info", nil,
        { Authorization = Net.basicAuth(account.username, account.password) })
    local version = code == 200 and data and data.version
    return type(version) == "string" and version:match("^[%w.+-]+$") and version:sub(1, 40) or nil, code
end

--- Dans un sous-processus. `account` : nil sans compte.
function News.run(job, account)
    return {
        tried = os.time(),
        release = job.update and Update.check(job.current) or nil,
        server = account and News.serverVersion(account) or nil,
    }
end

--- Garde le résultat de `News.run`, ou une partie : { release, server }.
function News.store(state, result)
    if not result then return end
    local news = read(state)
    local release = result.release
    if release and release.version then
        news.checked, news.version, news.notes = os.time(), release.version, release.notes
    end
    news.tried = result.tried or news.tried
    if result.server then news.server = result.server end
    save(state, news)
end

--- { version, notes, checked, server, newer = vrai si cette version est plus récente que `current` }
function News.known(state, current)
    local news = read(state)
    return { version = news.version, notes = news.notes or "", checked = news.checked, server = news.server,
        newer = news.version ~= nil and Update.isNewer(news.version, current) }
end

--- Version à signaler ; nil s'il n'y en a pas de plus récente que `current`, ou si l'option est désactivée.
function News.announced(state, current)
    local known = News.known(state, current)
    return known.newer and News.isEnabled(state) and known.version or nil
end

return News
