-- Tests du tri des réglages sauvegardés. Depuis device/koreader : luajit tests/settings_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path
local Settings = require("elzevirsettings")

local files = {}
for _, file in ipairs(Settings.FILES) do files[file.name] = file end
local reader = files["settings.reader"]

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

local kept = Settings.filter(reader, {
    night_mode = true,
    language = "fr",
    kosync = { userkey = "SECRET", username = "SECRET" },
    opds_password = "SECRET",
    http_proxy = "http://SECRET",
    home_dir = "/SECRET",
    cre_font = "../SECRET",
    footer = { page = true, api_key = "SECRET", path = "/SECRET" },
})
check("réglages ordinaires gardés", kept.night_mode == true and kept.language == "fr" and kept.footer.page == true)
for _, key in ipairs{ "kosync", "opds_password", "http_proxy", "home_dir", "cre_font" } do
    check(key .. " écarté", kept[key] == nil)
end
check("champs secrets d'une table écartés", kept.footer.api_key == nil and kept.footer.path == nil)

check("langue douteuse écartée", Settings.filter(reader, { language = "fr;rm" }).language == nil)
check("type inattendu écarté", Settings.filter(reader, { night_mode = "oui" }).night_mode == nil)

local gestures = Settings.filter(files["settings/gestures"], {
    gesture_reader = { a = { toggle_night = true }, b = { ssh_start = true } },
})
check("geste ordinaire gardé", gestures.gesture_reader.a ~= nil)
check("geste ouvrant un accès écarté", gestures.gesture_reader.b == nil)

local data = { night_mode = false, language = "en", opds_password = "local" }
Settings.merge(reader, data, { night_mode = true })
check("réglage restauré", data.night_mode == true)
check("réglage absent remis par défaut", data.language == nil)
check("secret local conservé", data.opds_password == "local")

local disabled = { plugins_disabled = { ssh = true } }
Settings.merge(reader, disabled, { plugins_disabled = { elzevir = true, calibre = true } })
check("module désactivé ici le reste", disabled.plugins_disabled.ssh == true and disabled.plugins_disabled.calibre == true)
check("Elzevir jamais désactivé par une restauration", disabled.plugins_disabled.elzevir == nil)

local elzevir = Settings.filter(files["settings/elzevir"], { topbar = false, simple_mode = true, keep_patches = true, last_backup = 1 })
check("barre du haut et mode simple sauvegardés", elzevir.topbar == false and elzevir.simple_mode == true)
check("état propre à la liseuse écarté", elzevir.keep_patches == nil and elzevir.last_backup == nil)

print(failures == 0 and "tri des réglages : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
