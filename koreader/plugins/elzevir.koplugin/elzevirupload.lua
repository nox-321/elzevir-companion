--[[
Envoi des livres choisis à Elzevir, un à la fois. Contrat : docs/SPEC-IMPORT-LISEUSE.md §2 et §6.

COMMENT ÇA MARCHE
  · Chaque livre part dans son propre sous-processus (`elzevirtask.lua`), lu au fur et à mesure :
    jamais en entier en mémoire. Rien n'est écrit sur la liseuse.
  · Un livre refusé n'arrête pas les suivants. Une réponse qui vaudrait pour tous (identifiants,
    réseau, limite d'envois, serveur trop ancien) les arrête.
]]

local Net = require("elzevirnet")
local Task = require("elzevirtask")

local PATH = "/device/books"

local STATUSES = { added = 201, present = 200, restored = 200, removed = 409 }

local Upload = {
    MAX_SIZE = 100 * 1024 * 1024, -- limite du serveur
}

-- Dans le sous-processus.
local function send(file, account, force)
    local code, data, headers, unreadable = Net.upload(account.address .. PATH, file,
        { Authorization = Net.basicAuth(account.username, account.password) }, force and { force = "1" })
    return { code = code, data = data, headers = headers, unreadable = unreadable }
end

--- Sens d'un résultat : « added », « present », « restored », « removed », « failed » (ce livre seulement) ou
--- « stop » (inutile de continuer).
function Upload.outcome(result)
    if not result then return "stop" end
    if result.unreadable then return "failed" end
    local code = result.code
    local status = result.data and result.data.status
    if STATUSES[status] == code and code then return status end
    -- 5xx : le serveur a pu échouer sur ce livre-là ; 502 à 504 : il ne répond plus.
    if code == 400 or code == 409 or code == 413 or code == 415 or code == 422
            or code and code >= 500 and (code < 502 or code > 504) then
        return "failed"
    end
    return "stop"
end

--- Envoie `files` ({ path, size, name }). `on_file(i, file)` est appelée avant chaque envoi, `on_done`
--- une fois avec le bilan : { added, present, restored, removed = nombres, failed = { { file, result } },
--- left = livres non envoyés, interrupted = vrai si annulé, stopped = vrai si arrêté, result }.
--- `force` : remettre aussi les livres supprimés d'Elzevir. Renvoie une fonction qui interrompt.
function Upload.start(files, account, on_file, on_done, force)
    local report = { added = 0, present = 0, restored = 0, removed = 0, failed = {}, left = 0 }
    local current, cancel_task

    local function finish(left)
        report.left = left
        current = nil
        on_done(report)
    end

    local function sendNext(i)
        local file = files[i]
        if not file then return finish(0) end
        current = i
        on_file(i, file)
        cancel_task = Task.run(function() return send(file, account, force) end, function(result)
            local outcome = Upload.outcome(result)
            if outcome == "stop" then
                report.stopped, report.result = true, result
                return finish(#files - i + 1)
            elseif outcome == "failed" then
                table.insert(report.failed, { file = file, result = result })
            else
                report[outcome] = report[outcome] + 1
            end
            sendNext(i + 1)
        end)
    end
    sendNext(1)

    return function()
        if not current then return end
        cancel_task()
        report.interrupted = true
        finish(#files - current + 1)
    end
end

return Upload
