--[[
Comparaison d'un texte du livre entre KOReader et le lecteur du site, qui n'écrivent pas tout à fait le même : espaces,
guillemets et tirets diffèrent. Règles : `docs/COMPANION.md` du serveur, « Resuming an EPUB ».
]]

local MIN_CHARS = 24 -- en deçà, deux débuts semblables ne prouvent rien

local Text = {}

local function char(code)
    if code < 0x80 then return string.char(code) end
    if code < 0x800 then return string.char(0xC0 + math.floor(code / 64), 0x80 + code % 64) end
    return string.char(0xE0 + math.floor(code / 4096), 0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
end

local REPLACED = {}
for _i, code in ipairs{ 0xAD, 0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF, -- invisibles
        0x85, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000 } do REPLACED[char(code)] = "" end
for code = 0x2000, 0x200A do REPLACED[char(code)] = "" end
for _i, code in ipairs{ 0x2018, 0x2019, 0x201B, 0x2032, 0x02BC } do REPLACED[char(code)] = "'" end
for _i, code in ipairs{ 0x201C, 0x201D, 0x201E, 0x201F, 0xAB, 0xBB, 0x2033 } do REPLACED[char(code)] = '"' end
for _i, code in ipairs{ 0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2015 } do REPLACED[char(code)] = "-" end
REPLACED[char(0x2026)] = "..."

-- Blancs que le serveur retire autour d'une note (`trim` de JavaScript).
local BLANKS = { [char(0xFEFF)] = true }
for _i, code in ipairs{ 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000 } do BLANKS[char(code)] = true end
for code = 0x2000, 0x200A do BLANKS[char(code)] = true end

local CHARS = "[%z\1-\127\194-\244][\128-\191]*"

--- Texte sans espaces ni variantes typographiques.
function Text.normalize(text)
    return (text:gsub("[\194-\244][\128-\191]*", REPLACED):gsub("[%s%z]+", ""))
end

--- Texte sans blancs au début ni à la fin ; nil s'il ne reste rien.
function Text.trim(text)
    local from, to = 1, #text
    while from <= to do
        local width = text:find("^%s", from) and 1 or BLANKS[text:sub(from, from + 1)] and 2 or BLANKS[text:sub(from, from + 2)] and 3
        if not width then break end
        from = from + width
    end
    while to >= from do
        local width = text:find("^%s", to) and 1 or BLANKS[text:sub(to - 1, to)] and 2 or BLANKS[text:sub(to - 2, to)] and 3
        if not width then break end
        to = to - width
    end
    return to >= from and text:sub(from, to) or nil
end

--- Nombre de caractères.
function Text.length(text)
    local _text, count = text:gsub("[^\128-\191]", "")
    return count
end

--- Les `count` premiers caractères.
function Text.head(text, count)
    local position = 1
    for _i = 1, count do
        local _start, stop = text:find(CHARS, position)
        if not stop then return text end
        position = stop + 1
    end
    return text:sub(1, position - 1)
end

--- Vrai si l'un est le début de l'autre, et assez long pour en être sûr. Textes déjà normalisés.
function Text.agree(a, b)
    if #a > #b then a, b = b, a end
    return Text.length(a) >= MIN_CHARS and b:sub(1, #a) == a
end

return Text
