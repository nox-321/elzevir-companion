--[[
Anciens patchs utilisateur `2-elzevir-sync.lua` et `2-elzevir-topbar.lua`, intégrés depuis au
plugin. Les retirer, c'est les renommer en « .disabled », comme le fait KOReader (Gestion des patchs).
]]

local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local userpatch = require("userpatch")

local Patches = {}

-- « sync » ou « topbar » ; nil si ce n'est pas un de nos patchs, ou s'il est désactivé.
local function kindOf(name)
    local kind = name:match("^2%d*%-elzevir%-(%l+).*%.lua$")
    return (kind == "sync" or kind == "topbar") and kind or nil
end

--- Noms des patchs encore présents ; seulement ceux de cette sorte si `kind` est donné.
function Patches.list(kind)
    local dir, names = DataStorage:getPatchesDir(), {}
    if lfs.attributes(dir, "mode") ~= "directory" then return names end
    for name in lfs.dir(dir) do
        local found = kindOf(name)
        if found and (not kind or found == kind) and lfs.attributes(dir .. "/" .. name, "mode") == "file" then
            table.insert(names, name)
        end
    end
    table.sort(names)
    return names
end

--- Un patch de cette sorte agit-il ? Renommé, il agit encore jusqu'au redémarrage.
function Patches.isRunning(kind)
    for name, done in pairs(userpatch.execution_status) do
        if done and kindOf(name) == kind then return true end
    end
    return false
end

--- Renomme les patchs présents, sans écraser une copie déjà désactivée. Renvoie false en cas d'échec.
function Patches.retire()
    local dir, ok = DataStorage:getPatchesDir(), true
    for _i, name in ipairs(Patches.list()) do
        local target, n = dir .. "/" .. name .. ".disabled", 1
        while lfs.attributes(target, "mode") do
            n = n + 1
            target = dir .. "/" .. name .. ".disabled" .. n
        end
        local renamed, err = os.rename(dir .. "/" .. name, target)
        if not renamed then
            logger.warn("elzevir: patch non renommé", err)
            ok = false
        end
    end
    return ok
end

return Patches
