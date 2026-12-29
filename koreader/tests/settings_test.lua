-- Tests du tri des réglages sauvegardés. Depuis koreader : luajit tests/settings_test.lua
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

-- SimpleUI : recherche de mises à jour, et lanceur de sa prochaine version.
local simpleui = files["settings/simpleui/sui_settings"]
local AUTO, ITEMS = "simpleui_updater_auto_check", "simpleui_launcher_items"
local entry = { type = "action", key = "toggle_night", title = "Mode nuit", glyph = "x" }
local launcher = Settings.filter(simpleui, { [AUTO] = false, [ITEMS] = { entry }, simpleui_updater_last = 5 })
check("recherche de mises à jour et lanceur gardés", launcher[AUTO] == false and launcher[ITEMS][1].key == "toggle_night")
check("état interne de SimpleUI écarté", launcher.simpleui_updater_last == nil)
check("type inattendu écarté", Settings.filter(simpleui, { [AUTO] = "oui" })[AUTO] == nil)
for label, item in pairs{ accès = { type = "plugin", key = "SSH", title = "SSH" }, chemin = { type = "action", key = "a", title = "a", icon = "/mnt/x.svg" },
        secret = { type = "action", key = "a", title = "a", token = "x" } } do
    check("lanceur, " .. label .. " écarté", Settings.filter(simpleui, { [ITEMS] = { item } })[ITEMS] == nil)
end
local here = { [AUTO] = true, [ITEMS] = { entry }, simpleui_streak_mode = "x" }
Settings.merge(simpleui, here, { simpleui_enabled = true })
check("absents d'une sauvegarde ancienne : gardés", here[AUTO] == true and here[ITEMS][1] == entry and here.simpleui_streak_mode == nil)
Settings.merge(simpleui, here, { [AUTO] = false, [ITEMS] = {} })
check("présents : restaurés", here[AUTO] == false and #here[ITEMS] == 0)

local data = { night_mode = false, language = "en", opds_password = "local" }
Settings.merge(reader, data, { night_mode = true })
check("réglage restauré", data.night_mode == true)
check("réglage absent remis par défaut", data.language == nil)
check("secret local conservé", data.opds_password == "local")

local disabled = { plugins_disabled = { ssh = true } }
Settings.merge(reader, disabled, { plugins_disabled = { elzevir = true, calibre = true } })
check("module désactivé ici le reste", disabled.plugins_disabled.ssh == true and disabled.plugins_disabled.calibre == true)
check("Elzevir jamais désactivé par une restauration", disabled.plugins_disabled.elzevir == nil)

local elzevir = Settings.filter(files["settings/elzevir"], { topbar = false, bottombar = true, bars = { top = { margin = 4, items = { title = "center" } } }, simple_mode = true, sync_fonts = false, sync_metadata = false, sync_shelves = false, sync_marks = true, sync_highlights = false, keep_patches = true, last_backup = 1,
    device_id = "0123", device_name = "Salon" })
check("barres de lecture et mode simple sauvegardés", elzevir.topbar == false and elzevir.bottombar == true
    and elzevir.bars.top.items.title == "center" and elzevir.simple_mode == true)
check("synchronisation des polices et des corrections sauvegardées", elzevir.sync_fonts == false and elzevir.sync_metadata == false)
check("étagères, marques et surlignages du site sauvegardés", elzevir.sync_shelves == false and elzevir.sync_marks == true and elzevir.sync_highlights == false)
local function gesture(value) return Settings.filter(files["settings/elzevir"], { bars_gesture = value }).bars_gesture end
check("geste des barres sauvegardé", gesture({ name = "tap_top_left_corner", previous = { toggle_bookmark = true } }).previous.toggle_bookmark)
check("pas s'il cache un accès", gesture({ name = "tap_top_left_corner", previous = { ssh_start = true } }) == nil and gesture("x") == nil)
check("état propre à la liseuse écarté", elzevir.keep_patches == nil and elzevir.last_backup == nil)
check("identifiant et nom de la liseuse écartés", elzevir.device_id == nil and elzevir.device_name == nil)

-- Synchronisation automatique : seuls les choix de l'utilisateur, avec leurs types et leurs bornes.
local function sync(value) return Settings.filter(files["settings/elzevir"], { auto_sync = value }).auto_sync end
local choices = sync({ start = true, stop = false, hours = 6, since = 123, other = "x" })
check("choix de synchronisation gardés", choices.start == true and choices.stop == false and choices.hours == 6)
check("champs internes ou inconnus écartés", choices.since == nil and choices.other == nil)
for _, hours in ipairs{ -1, 2, 0.5, 25, 1e9, math.huge, 0 / 0, "6", true, { 6 } } do
    check("intervalle refusé : " .. tostring(hours), sync({ hours = hours }).hours == nil)
end
for _, hours in ipairs(Settings.SYNC_HOURS) do check("intervalle accepté", sync({ hours = hours }).hours == hours) end
check("options d'un autre type écartées", next(sync({ start = "true", stop = 1 })) == nil)
check("synchronisation illisible écartée", sync("6") == nil and sync(true) == nil)
local internal = Settings.filter(files["settings/elzevir"], { auto_due = true, auto_last = { time = 1 } })
check("état interne écarté", next(internal) == nil)

-- Sauvegarde d'un autre modèle : écran et éclairage gardés, le reste appliqué.
local function display()
    return { screen_dpi = 300, custom_screen_dpi = 310, frontlight_intensity = 5, is_frontlight_on = true, night_mode = true }
end
local received = function() return { screen_dpi = 200, frontlight_warmth = 9, is_frontlight_on = false, language = "en" } end
local kept_display = display()
Settings.merge(reader, kept_display, received(), true)
check("écran et éclairage gardés", kept_display.screen_dpi == 300 and kept_display.custom_screen_dpi == 310
    and kept_display.frontlight_intensity == 5 and kept_display.is_frontlight_on == true and kept_display.frontlight_warmth == nil)
check("autres réglages appliqués", kept_display.language == "en" and kept_display.night_mode == nil)
local replaced = display()
Settings.merge(reader, replaced, received())
check("même modèle : tout est appliqué", replaced.screen_dpi == 200 and replaced.custom_screen_dpi == nil
    and replaced.frontlight_intensity == nil and replaced.is_frontlight_on == false and replaced.frontlight_warmth == 9)

print(failures == 0 and "tri des réglages : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
