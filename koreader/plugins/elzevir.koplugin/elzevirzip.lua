--[[
Liste des fichiers d'une archive ZIP (EPUB, CBZ). Seule la fin de l'archive est lue. Elle peut venir de n'importe où :
tout est borné avant d'être lu ; au moindre doute, il n'y a pas de liste.
]]

local MAX_LISTING = 2 * 1024 * 1024
local MAX_ENTRIES = 5000

local END_SIZE, MAX_COMMENT = 22, 65535
local ENTRY_SIZE = 46

local Zip = {}

function Zip.u16(data, at)
    local a, b = data:byte(at + 1, at + 2)
    return a + b * 256
end

local u16 = Zip.u16

local function u32(data, at)
    return u16(data, at) + u16(data, at + 2) * 65536
end

--- `size` octets à partir de `offset` ; nil s'ils n'y sont pas tous.
function Zip.readAt(file, offset, size)
    if not file:seek("set", offset) then return end
    local data = size > 0 and file:read(size) or ""
    return data and #data == size and data or nil
end

-- Liste encore codée, et le nombre de fichiers annoncé.
local function readListing(file)
    local size = file:seek("end")
    if not size or size < END_SIZE then return end
    local start = math.max(0, size - END_SIZE - MAX_COMMENT)
    local tail = Zip.readAt(file, start, size - start)
    if not tail then return end
    for at = #tail - END_SIZE, 0, -1 do
        if tail:sub(at + 1, at + 4) == "PK\5\6" and at + END_SIZE + u16(tail, at + 20) == #tail then
            local count, length, offset = u16(tail, at + 10), u32(tail, at + 12), u32(tail, at + 16)
            if count > MAX_ENTRIES or length > MAX_LISTING or offset + length > start + at then return end
            return Zip.readAt(file, offset, length), count
        end
    end
end

--- Fichiers de l'archive ouverte `file` : liste de { name, flags, method, crc, packed, size, offset } ; nil si elle est
--- abîmée ou démesurée.
function Zip.entries(file)
    local listing, count = readListing(file)
    if not listing then return end
    local entries, at = {}, 0
    for i = 1, count do
        if at + ENTRY_SIZE > #listing or listing:sub(at + 1, at + 4) ~= "PK\1\2" then return end
        local name_size = u16(listing, at + 28)
        entries[i] = {
            name = listing:sub(at + ENTRY_SIZE + 1, at + ENTRY_SIZE + name_size),
            flags = u16(listing, at + 8), method = u16(listing, at + 10), crc = u32(listing, at + 16),
            packed = u32(listing, at + 20), size = u32(listing, at + 24), offset = u32(listing, at + 42),
        }
        at = at + ENTRY_SIZE + name_size + u16(listing, at + 30) + u16(listing, at + 32)
    end
    return entries
end

return Zip
