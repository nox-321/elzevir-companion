--[[
Geste qui affiche ou masque les barres de lecture : choix depuis la fenêtre du module, écrit dans les réglages du plugin
« Gestes » de KOReader (`gestures.koplugin`), comme le ferait son propre menu.

COMMENT ÇA MARCHE
  · Seuls les gestes de lecture (`gesture_reader`) sont touchés, et seulement celui choisi et celui quitté. Un geste qui fait
    déjà autre chose n'est remplacé qu'après confirmation (page `hide_gesture` d'`elzevirreadingpages.lua`).
  · Ce que faisait le geste remplacé est gardé (`bars_gesture`) : il le retrouve quand les barres le quittent, sauf s'il a été
    modifié entre-temps dans KOReader.
  · D'un geste à plusieurs actions, seule celle des barres est retirée.
  · Les gestes des barres elles-mêmes passent avant ceux de KOReader : `claims` leur dit de laisser passer celui choisi ici.

LIMITES CONNUES
  · Les gestes à plusieurs directions se choisissent dans KOReader ; ils sont reconnus et peuvent être retirés ici.
  · Dépend d'API internes du plugin « Gestes » : `data`, `updated`, `onFlushSettings`, `ignore_hold_corners`.
]]

local Device = require("device")
local Dispatcher = require("dispatcher")
local util = require("util")

local ACTION = "elzevir_toggle_bars" -- enregistrée par `Bars.registerAction`
local MODE = "gesture_reader"
local KEY = "bars_gesture"

local Gestures = {}

-- Noms de KOReader (attention à ceux des coins du bas), et zone de chaque coin.
local CORNERS = {
    tap = { tap_top_left_corner = "DTAP_ZONE_TOP_LEFT", tap_top_right_corner = "DTAP_ZONE_TOP_RIGHT",
        tap_left_bottom_corner = "DTAP_ZONE_BOTTOM_LEFT", tap_right_bottom_corner = "DTAP_ZONE_BOTTOM_RIGHT" },
    hold = { hold_top_left_corner = "DTAP_ZONE_TOP_LEFT", hold_top_right_corner = "DTAP_ZONE_TOP_RIGHT",
        hold_bottom_left_corner = "DTAP_ZONE_BOTTOM_LEFT", hold_bottom_right_corner = "DTAP_ZONE_BOTTOM_RIGHT" },
}

local LISTS = {
    { id = "tap", "tap_top_left_corner", "tap_top_right_corner", "tap_left_bottom_corner", "tap_right_bottom_corner" },
    { id = "hold", "hold_top_left_corner", "hold_top_right_corner", "hold_bottom_left_corner", "hold_bottom_right_corner" },
    { id = "swipe", "one_finger_swipe_left_edge_up", "one_finger_swipe_left_edge_down", "one_finger_swipe_right_edge_up",
        "one_finger_swipe_right_edge_down", "one_finger_swipe_top_edge_left", "one_finger_swipe_top_edge_right",
        "one_finger_swipe_bottom_edge_left", "one_finger_swipe_bottom_edge_right" },
    { id = "two_tap", multitouch = true, "two_finger_tap_top_left_corner", "two_finger_tap_top_right_corner",
        "two_finger_tap_bottom_left_corner", "two_finger_tap_bottom_right_corner" },
    { id = "two_swipe", multitouch = true, "two_finger_swipe_north", "two_finger_swipe_south", "two_finger_swipe_west",
        "two_finger_swipe_east" },
}

-- Gestes de lecture du plugin de KOReader ; nil s'il est désactivé ou incompatible.
local function gesturesOf(plugin)
    local data = plugin and plugin.data
    -- `onFlushSettings` : table appelable, KOReader enveloppant ainsi les événements de ses modules.
    if type(data) ~= "table" or not plugin.onFlushSettings then return end
    return type(data[MODE]) == "table" and data[MODE] or nil
end

--- `ui` : bibliothèque ou lecteur. Le choix est-il possible ?
function Gestures.isAvailable(ui)
    return gesturesOf(ui.gestures) ~= nil
end

--- Gestes proposés sur cette liseuse : listes { id, geste, geste… }.
function Gestures.lists()
    local lists = {}
    for _i, list in ipairs(LISTS) do
        if not list.multitouch or Device:hasMultitouch() then table.insert(lists, list) end
    end
    return lists
end

--- KOReader ignore-t-il les appuis longs dans les coins ?
function Gestures.ignoresHolds()
    return G_reader_settings:isTrue("ignore_hold_corners")
end

--- Gestes qui masquent les barres, dans l'ordre des noms.
function Gestures.current(ui)
    local found = {}
    for name, actions in pairs(gesturesOf(ui.gestures) or {}) do
        if type(actions) == "table" and actions[ACTION] then table.insert(found, name) end
    end
    table.sort(found)
    return found
end

-- Nombre d'actions d'un geste, sans compter ses options.
local function count(actions)
    return type(actions) == "table" and util.tableSize(actions) - (actions.settings ~= nil and 1 or 0) or 0
end

--- Ce que fait ce geste, en dehors des barres, avec les mots de KOReader ; nil s'il est libre.
function Gestures.usedFor(ui, name)
    local actions = (gesturesOf(ui.gestures) or {})[name]
    if count(actions) == 0 or actions[ACTION] then return end
    return Dispatcher:menuTextFunc(actions)
end

-- Ce que faisait un geste avant d'être choisi ici. Peut venir d'une sauvegarde.
local function replacedBy(state, name)
    local saved = state:readSetting(KEY)
    if type(saved) == "table" and saved.name == name and type(saved.previous) == "table" then return saved.previous end
end

local function release(ui, state, name)
    local gestures = gesturesOf(ui.gestures)
    local actions = gestures[name]
    if count(actions) == 1 then
        gestures[name] = util.tableDeepCopy(replacedBy(state, name))
        return
    end
    actions[ACTION] = nil
    Dispatcher._removeFromOrder(gestures, name, ACTION)
end

--- Choisit le geste qui masque les barres ; nil : aucun.
function Gestures.choose(ui, state, name)
    local plugin = ui.gestures
    local gestures = gesturesOf(plugin)
    if not gestures then return end
    local chosen = name and gestures[name]
    for _i, other in ipairs(Gestures.current(ui)) do
        if other ~= name then release(ui, state, other) end
    end
    if not (chosen and chosen[ACTION]) then
        if name then
            state:saveSetting(KEY, { name = name, previous = util.tableDeepCopy(chosen) })
            gestures[name] = { [ACTION] = true }
        else
            state:delSetting(KEY)
        end
        state:flush()
    end
    plugin.updated = true
    plugin:onFlushSettings()
end

local function contains(zone, ges)
    local screen = Device.screen
    local x, y = ges.pos.x / screen:getWidth(), ges.pos.y / screen:getHeight()
    return x >= zone.x and x <= zone.x + zone.w and y >= zone.y and y <= zone.y + zone.h
end

--- Cet appui, dans un coin, est-il celui qui masque les barres ?
function Gestures.claims(ui, ges)
    local gestures = gesturesOf(ui.gestures)
    if not gestures or ges.ges == "hold" and Gestures.ignoresHolds() then return false end
    for name, zone in pairs(CORNERS[ges.ges] or {}) do
        local actions = gestures[name]
        if type(actions) == "table" and actions[ACTION] and contains(G_defaults:readSetting(zone), ges) then return true end
    end
    return false
end

return Gestures
