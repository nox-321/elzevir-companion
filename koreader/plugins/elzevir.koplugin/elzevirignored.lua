--[[
Livres que l'utilisateur ne veut pas envoyer à Elzevir, retenus par empreinte dans `settings/elzevir.lua`
(`ignored_books`) : ils restent reconnus après un renommage. Cette liste ne quitte pas la liseuse.
]]

local KEY = "ignored_books"

local Ignored = {}

local function read(state)
    return state:readSetting(KEY) or {}
end

--- Ajoute ces livres ({ md5 }).
function Ignored.add(state, files)
    local ignored = read(state)
    for _i, file in ipairs(files) do ignored[file.md5] = true end
    state:saveSetting(KEY, ignored)
    state:flush()
end

function Ignored.clear(state)
    state:delSetting(KEY)
    state:flush()
end

--- Livres de `files` à proposer, et nombre de ceux qui sont ignorés.
function Ignored.split(files, state)
    local ignored, offered = read(state), {}
    for _i, file in ipairs(files) do
        if not ignored[file.md5] then table.insert(offered, file) end
    end
    return offered, #files - #offered
end

--- Nombre d'empreintes de `hashes` qui ne sont pas ignorées ; nil sans liste.
function Ignored.count(state, hashes)
    if not hashes then return end
    local ignored, count = read(state), 0
    for _i, md5 in ipairs(hashes) do
        if not ignored[md5] then count = count + 1 end
    end
    return count
end

return Ignored
