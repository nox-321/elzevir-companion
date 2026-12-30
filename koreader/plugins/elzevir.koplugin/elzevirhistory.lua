--[[
Historique des synchronisations et dernier inventaire, dans `settings/elzevir.lua` (`sync_history`, `inventory_last`). Ils
sont propres à la liseuse : ni sauvegardés, ni restaurés.
]]

local KEY, INVENTORY_KEY = "sync_history", "inventory_last"
local MAX_ENTRIES = 20

-- Résultats à signaler sur l'accueil. Ni « aucun réseau » ni « interrompue » : ils se rattrapent seuls.
local ALERTS = { unreachable = true, untrusted = true, refused = true, incomplete = true, timeout = true, noFolder = true, crashed = true,
    notConfigured = true }

local History = {}

--- Entrées, la plus récente d'abord : { time, how = « manual », « start », « stop » ou « hours », hours, result, books, left,
--- wifi_on }. `result` : voir `Auto.last`.
function History.list(state)
    local entries = state:readSetting(KEY)
    return type(entries) == "table" and entries or {}
end

function History.add(state, entry)
    local entries = History.list(state)
    table.insert(entries, 1, entry)
    entries[MAX_ENTRIES + 1] = nil
    state:saveSetting(KEY, entries)
    state:flush()
end

--- Le Wi-Fi de la dernière synchronisation automatique est resté allumé.
function History.noteWifi(state)
    local entries = History.list(state)
    for _i, entry in ipairs(entries) do
        if entry.how ~= "manual" then
            entry.wifi_on = true
            state:saveSetting(KEY, entries)
            state:flush()
            return
        end
    end
end

--- Vrai si l'accueil doit signaler cette entrée.
function History.isAlert(entry)
    return entry ~= nil and (ALERTS[entry.result] or entry.wifi_on) == true
end

--- Inventaire

--- Dernier inventaire reçu par le serveur : { time, received, matched, unknown, absent } ; nil s'il n'y en a pas eu.
--- `absent` : inconnus du serveur que l'utilisateur n'ignore pas ; nil avec un serveur qui ne les indique pas.
function History.inventory(state)
    local last = state:readSetting(INVENTORY_KEY)
    return type(last) == "table" and last or nil
end

--- `data` : réponse du serveur.
function History.setInventory(state, data, absent)
    if type(data) ~= "table" or not data.received then return end
    state:saveSetting(INVENTORY_KEY, { time = os.time(), received = data.received, matched = data.matched,
        unknown = data.unknown, absent = absent })
    state:flush()
end

function History.setAbsent(state, absent)
    local last = History.inventory(state)
    if not last or last.absent == absent then return end
    last.absent = absent
    state:saveSetting(INVENTORY_KEY, last)
    state:flush()
end

--- Sens d'un résultat de `Download.run` (`elzevirdownload.lua`) : « done », ou la cause de l'échec (clé « auto.… »).
--- `outcome` est nil si le sous-processus a échoué.
function History.resultOf(outcome)
    if not outcome then return "crashed" end
    local inventory_done = outcome.received or outcome.no_account
    if outcome.catalog and inventory_done and not outcome.cut and not outcome.late and #(outcome.unread or {}) == 0 then return "done" end
    if outcome.certificate then return "untrusted" end
    if outcome.failure == "folder" then return "noFolder" end
    if outcome.code == 401 then return "refused" end
    if not outcome.code and not outcome.failure and not outcome.catalog then return "unreachable" end
    if outcome.late and outcome.received and not outcome.cut then return "timeout" end
    return "incomplete"
end

return History
