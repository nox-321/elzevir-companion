-- Tests de la comparaison de textes entre KOReader et le site. Depuis koreader : luajit tests/text_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

local Text = require("elzevirtext")

check("espaces", Text.normalize("a b\n\tc\194\160d\226\128\175e\226\128\137f\227\128\128g") == "abcdefg")
check("invisibles", Text.normalize("mo\194\173t\226\128\139s\239\187\191") == "mots")
check("guillemets et apostrophes", Text.normalize("« l’été » “x” ‘y’") == "\"l'été\"\"x\"'y'")
check("tirets et points", Text.normalize("a—b–c‑d…") == "a-b-c-d...")
check("casse et accents comptent", Text.normalize("Été") == "Été")
check("autres écritures", Text.normalize("読む 😀") == "読む😀")
check("début en caractères", Text.head("éàü", 2) == "éà" and Text.head("éà", 9) == "éà" and Text.head("😀b", 1) == "😀" and Text.length("éà😀") == 3)
local long = ("é"):rep(24)
check("début de l'autre, assez long", Text.agree(long, long .. "x") and Text.agree(long .. "x", long) and not Text.agree(("é"):rep(23), long)
    and not Text.agree(long .. "x", long .. "y"))
check("blancs autour d'une note", Text.trim("\194\160 \n«  a é\226\128\175\n") == "«  a é" and Text.trim(" \227\128\128") == nil and Text.trim("à") == "à")

print(failures == 0 and "comparaison de textes : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
