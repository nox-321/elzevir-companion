--[[
Travail en arrière-plan, dans un sous-processus : ni la lecture des livres ni l'attente du serveur ne
figent l'écran. `Trapper` ne convient pas ici : un appui n'importe où annulerait le travail.
]]

local UIManager = require("ui/uimanager")
local buffer = require("string.buffer")
local ffiUtil = require("ffi/util")
local logger = require("logger")

local CHECK_INTERVAL_S = 0.25

local Task = {}

local active = 0

-- Un sous-processus terminé reste à ramasser.
local function collect(pid)
    if not ffiUtil.isSubProcessDone(pid) then UIManager:scheduleIn(1, function() collect(pid) end) end
end

--- Exécute `func` sans attendre ; `callback` reçoit la table qu'elle renvoie, nil si elle a échoué.
--- Renvoie une fonction qui annule : `callback` n'est alors pas appelée.
function Task.run(func, callback)
    local pid, fd = ffiUtil.runInSubProcess(function(_pid, child_fd)
        local ok, result = pcall(func)
        if not ok then
            logger.warn("elzevir: travail interrompu", result)
            result = false
        end
        ffiUtil.writeToFD(child_fd, buffer.encode(result), true)
    end, true)
    if not pid then
        logger.warn("elzevir: sous-processus impossible", fd)
        callback(nil)
        return function() end
    end

    UIManager:preventStandby()
    active = active + 1
    local finished = false
    local check
    local function finish()
        finished = true
        active = active - 1
        UIManager:unschedule(check)
        UIManager:allowStandby()
        collect(pid)
    end
    check = function()
        -- Dans cet ordre : une réponse écrite entre les deux lectures serait perdue.
        local done = ffiUtil.isSubProcessDone(pid)
        local has_result = (ffiUtil.getNonBlockingReadSize(fd) or 0) > 0
        if not done and not has_result then
            UIManager:scheduleIn(CHECK_INTERVAL_S, check)
            return
        end
        local ok, result = pcall(buffer.decode, ffiUtil.readAllFromFD(fd))
        finish()
        callback(ok and type(result) == "table" and result or nil)
    end
    UIManager:scheduleIn(CHECK_INTERVAL_S, check)

    return function()
        if finished then return end
        ffiUtil.terminateSubProcess(pid)
        ffiUtil.readAllFromFD(fd) -- le ferme
        finish()
    end
end

--- Un travail est-il en cours ?
function Task.isActive()
    return active > 0
end

return Task
