-- Boucle de KOReader simulée : les tâches programmées, et une horloge que les tests avancent.
local Clock = { now = 1000000, standby = 0, tasks = {} }

os.time = function() return Clock.now end

local UIManager = {}
Clock.UIManager = UIManager

function UIManager:scheduleIn(delay, func, ...)
    table.insert(Clock.tasks, { at = Clock.now + delay, func = func, args = { ... } })
end

function UIManager:nextTick(func) self:scheduleIn(0, func) end

function UIManager:unschedule(func)
    for i = #Clock.tasks, 1, -1 do
        if Clock.tasks[i].func == func then table.remove(Clock.tasks, i) end
    end
end

function UIManager:preventStandby() Clock.standby = Clock.standby + 1 end
function UIManager:allowStandby() Clock.standby = Clock.standby - 1 end

--- Fait passer `seconds`, tâches comprises.
function Clock.run(seconds)
    local stop = Clock.now + seconds
    while true do
        local first
        for i, task in ipairs(Clock.tasks) do
            if task.at <= stop and (not first or task.at < Clock.tasks[first].at) then first = i end
        end
        if not first then break end
        local task = table.remove(Clock.tasks, first)
        Clock.now = math.max(Clock.now, task.at)
        task.func(unpack(task.args))
    end
    Clock.now = stop
end

--- La liseuse dort : le temps passe, rien ne s'exécute.
function Clock.sleep(seconds) Clock.now = Clock.now + seconds end

return Clock
