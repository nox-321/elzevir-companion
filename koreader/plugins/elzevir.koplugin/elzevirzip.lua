--[[
Liste des fichiers d'une archive ZIP (EPUB, CBZ). Seule la fin de l'archive est lue. Elle peut venir de n'importe où :
tout est borné avant d'être lu ; au moindre doute, il n'y a pas de liste, ou pas de contenu.

KOReader ne donne accès qu'à `uncompress` de zlib, qui attend un en-tête et une somme de contrôle absents d'un ZIP. L'en-tête
est ajouté ; la somme manque, mais les données sont alors déjà écrites, et le CRC du ZIP les vérifie.
]]

local bit = require("bit")
local ffi = require("ffi")

local MAX_LISTING = 2 * 1024 * 1024
local MAX_ENTRIES = 5000

local END_SIZE, MAX_COMMENT = 22, 65535
local ENTRY_SIZE = 46
local HEADER_SIZE = 30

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

local function inflate(data, size)
    require("ffi/zlib_h")
    local zlib = ffi.loadlib("z", 1)
    local output, length = ffi.new("uint8_t[?]", size), ffi.new("unsigned long[1]", size)
    local input = "\120\1" .. data .. "\0\0\0\0"
    zlib.uncompress(output, length, input, #input)
    return tonumber(length[0]) == size and ffi.string(output, size) or nil
end

local function crc32(data)
    require("ffi/zlib_h")
    return tonumber(ffi.loadlib("z", 1).crc32(0, data, #data))
end

--- Contenu de `entry`, d'au plus `max` octets ; nil s'il est chiffré, vide, abîmé ou plus gros.
function Zip.extract(file, entry, max)
    if bit.band(entry.flags, 1) ~= 0 or entry.size == 0 or entry.size > max or entry.packed > 2 * max then return end
    local header = Zip.readAt(file, entry.offset, HEADER_SIZE)
    if not header or header:sub(1, 4) ~= "PK\3\4" then return end
    local data = Zip.readAt(file, entry.offset + HEADER_SIZE + u16(header, 26) + u16(header, 28), entry.packed)
    if data and entry.method == 8 then
        data = inflate(data, entry.size)
    elseif entry.method ~= 0 then
        return
    end
    return data and #data == entry.size and crc32(data) == entry.crc and data or nil
end

return Zip
