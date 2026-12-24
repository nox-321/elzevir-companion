--[[
Formats échangés avec Elzevir : types et tailles maximales du serveur (docs/SPEC-CBZ.md). Seule liste du module :
l'inventaire et l'envoi des livres la suivent. Les téléchargements prennent ce que propose le catalogue.
]]

local MB = 1024 * 1024

local FORMATS = {
    epub = { id = "epub", mime = "application/epub+zip", max_mb = 100, max_size = 100 * MB },
    cbz = { id = "cbz", mime = "application/vnd.comicbook+zip", max_mb = 300, max_size = 300 * MB },
}

local Formats = {}

--- Format d'un fichier d'après son nom : { id, mime, max_mb, max_size } ; nil si Elzevir ne le prend pas.
function Formats.of(name)
    return FORMATS[(name:lower():match("%.(%w+)$"))]
end

return Formats
