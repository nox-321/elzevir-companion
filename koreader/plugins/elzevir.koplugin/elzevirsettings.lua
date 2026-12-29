--[[
Ce qui peut être sauvegardé, et restauré : la même liste sert dans les deux sens.

  · Liste d'inclusion : un réglage absent d'ici n'est ni envoyé, ni écrit. C'est le cas de tout ce
    qui contient un mot de passe, une clé, un jeton, un réseau, une adresse, un dossier ou une commande.
  · Chaque valeur est ensuite examinée : type attendu, pas de chemin ni d'adresse, pas de nom de
    champ qui annonce un secret, pas d'action qui ouvrirait un accès à la liseuse.
  · Une valeur écartée ne remplace ni n'efface celle de la liseuse.
]]

local MAX_DEPTH = 20

local function set(names)
    local result = {}
    for name in names:gmatch("%S+") do result[name] = true end
    return result
end

--- settings.reader.lua

local BOOLEANS = set[[
    additional_fallback_fonts anti_alias_ui auto_disable_wifi auto_dismiss_wifi_scan auto_restore_wifi
    autoremove_deleted_items_from_history autoturn_enabled autowarmth_control_nightmode
    autowarmth_control_warmth autowarmth_easy_mode autowarmth_fl_off_during_day avoid_flashing_ui
    backspace_as_back book_map_alt_theme book_map_overview_tap_to_page_browser book_map_tap_to_page_browser
    bookmarks_items_multilines_show_more_text bookmarks_items_reverse_sorting bookmarks_items_show_color
    bookmarks_items_show_color_default bookmarks_items_show_separator collate_mixed collection_show_mark
    color_rendering cre_adjusted_fallback_font_sizes cre_font_family_ignore_font_names
    cre_partial_rerendering device_status_battery_alarm device_status_memory_alarm
    device_status_memory_auto_restart dict_justify dict_largewindow dimension_units_append_px
    disable_double_tap disable_fuzzy_search disable_lookup_history enable_charging_led
    end_document_auto_mark external_dict_lookup file_ask_to_open flash_keyboard flash_ui
    floating_punctuation font_menu_sort_by_recently_selected font_menu_use_font_face footnote_link_in_popup
    footnote_popup_justify footnote_popup_use_book_font fulltext_search_find_all
    fulltext_search_zoom_to_page hide_nonlinear_flows highlight_action_on_single_word
    highlight_corner_scroll highlight_non_touch_spedup highlight_selection_use_highlight_color
    highlight_write_into_pdf_notify history_datetime_short history_freeze_finished_books
    hyph_force_algorithmic hyph_soft_hyphens_only hyph_trust_soft_hyphens hyphenation ignore_hold_corners
    ignore_open_sleepcover ignore_power_sleepcover imageviewer_rotate_auto_for_best_fit
    imageviewer_rotation_landscape_invert imageviewer_rotation_portrait_invert inertial_scroll
    input_ignore_gsensor input_invert_left_page_turn_keys input_invert_page_turn_keys
    input_invert_right_page_turn_keys input_lock_gsensor input_no_key_repeat inverse_reading_order
    invert_ui_layout is_frontlight_on items_multilines_show_more_text keyboard_key_bold keyboard_key_border
    keyboard_key_compact keyboard_remember_layout keyboard_swipes_enabled larger_tap_area_to_follow_links
    left_right_keys_turn_pages legacy_image_scaling link_prefer_footnote lock_home_folder lock_rotation
    low_pan_rate mass_storage_confirmation_disabled mass_storage_disabled multiswipes_enabled night_mode
    no_cfa_post_processing no_refresh_on_second_chapter_page open_last_menu_show_filename
    opening_page_location_stack page_browser_preload_thumbnails page_overlap_enable page_turns_disable_swipe
    page_turns_disable_tap page_turns_swipe_always_active pagemap_notify_document_provided
    pagemap_show_page_labels pagemap_synthetic_overrides pagemap_use_page_labels pageturn_power
    refresh_on_chapter_boundaries refresh_on_pages_with_images reverse_collate
    screensaver_cycle_images_alphabetically screensaver_exclude_finished_books
    screensaver_exclude_on_hold_books screensaver_hide_cover_in_filemanager screensaver_hide_fallback_msg
    screensaver_rotate_auto_for_best_fit screensaver_show_exit_message screensaver_show_message
    screensaver_stretch_images shorten_home_dir show_bottom_menu show_finished show_flat_view show_hidden
    show_parent_folder show_unsupported swipe_animations swipe_ignore_external_links
    swipe_link_footnote_popup swipe_to_follow_nearest_link swipe_to_go_back swipe_to_jump_to_latest_bookmark
    system_fonts tap_ignore_external_links tap_link_footnote_popup tap_to_follow_links
    text_lang_embedded_langs toc_items_show_chapter_length toc_items_with_dots translator_from_auto_detect
    translator_from_doc_lang translator_with_romanizations twelve_hour_clock use_bold_font_for_bold
    use_xtext virtual_keyboard_enabled wikipedia_disable_history wikipedia_prettify
    wikipedia_save_in_book_dir wikipedia_show_image wikipedia_show_more_images
]]

local NUMBERS = set[[
    auto_save_settings_interval_minutes auto_standby_timeout_seconds auto_suspend_timeout_seconds
    autodim_duration_seconds autodim_fraction autodim_starttime_minutes autoshutdown_timeout_seconds
    autoturn_distance autoturn_timeout_seconds autowarmth_activate autowarmth_fl_off_during_day_offset_s
    book_map_ten_pages_markers bookmarks_items_font_size bookmarks_items_max_lines bookmarks_items_per_page
    cre_header_status_font_size cre_monospace_scaling custom_screen_dpi
    device_status_battery_interval_minutes device_status_battery_threshold
    device_status_battery_threshold_high device_status_memory_interval_minutes
    device_status_memory_threshold dict_font_size fm_rotation_mode footnote_popup_absolute_font_size
    footnote_popup_relative_font_size frontlight_intensity frontlight_max_warmth_hour frontlight_warmth
    full_refresh_count fulltext_search_nb_context_words fulltext_search_results_max_lines
    fulltext_search_results_per_page ges_double_tap_interval_ms ges_hold_interval_ms ges_swipe_interval_ms
    ges_tap_interval_ms ges_tap_interval_on_keyboard_ms ges_two_finger_tap_duration_ms highlight_height_pct
    highlight_lighten_factor highlight_long_hold_threshold_s highlight_non_touch_factor
    highlight_non_touch_factor_dict highlight_non_touch_interval highlight_selection_lighten_factor
    history_size hold_pan_rate hyph_left_hyphen_min hyph_right_hyphen_min items_font_size items_per_page
    keyboard_japanese_keitai_tap_interval keyboard_key_font_size keyvalues_per_page
    keyvalues_per_page_landscape language_japanese_text_scan_length night_full_refresh_count
    notification_sources_to_show_mask page_browser_nb_cols page_browser_nb_rows page_gap_color
    page_turns_tap_zone_backward_size_ratio page_turns_tap_zone_forward_size_ratio
    pagemap_chars_per_synthetic_page pagemap_label_font_size screen_dpi screensaver_extra_flash_count
    screensaver_extra_flash_delay screensaver_max_files screensaver_message_alpha
    screensaver_message_vertical_position screensaver_stretch_limit_percentage scroll_activation_delay
    toc_items_font_size toc_items_per_page txt_preformatted wf_level
]]

local STRINGS = set[[
    activate_menu back_in_filemanager back_in_reader back_to_exit bookmarks_items_sorting
    bookmarks_items_text_type collate cre_font default_highlight_action dimension_units
    document_metadata_folder duration_format end_document_action fallback_font header_font highlight_color
    highlight_dialog_position highlight_drawing_style highlight_note_marker highlight_prompt history_filter
    hyph_alg_default hyph_alg_fallback keyboard_layout keyboard_layout_default language monospace_font
    page_overlap_style page_turns_tap_zones reader_footer_custom_text reader_footer_custom_text_repetitions
    screensaver_delay screensaver_exit_message screensaver_img_background screensaver_message
    screensaver_message_container screensaver_msg_background screensaver_type scroll_method
    skim_dialog_position start_with text_lang_default text_lang_fallback translator_from_language
    translator_to_language wifi_disable_action wifi_enable_action wikipedia_last_language
]]

-- Réglages dont le type varie selon le choix fait.
local ANY = set[[
    followed_link_marker highlight_write_into_pdf page_browser_thumbnails_pagenums reader_footer_mode
    show_file_in_bold wikipedia_epub_highres_images wikipedia_epub_include_images
]]

local TABLES = set[[
    autowarmth_scheduler_times autowarmth_warmth cre_font_family_fonts cre_fonts_recently_selected
    dict_button_config font_ui_fallbacks footer_presets keyboard_layouts language_japanese_text_conversions
    panel_zoom_enabled panel_zoom_fallback_to_text_selection plugins_disabled provider show_filter
    style_tweaks_in_dispatcher textviewer_text_types vocabulary_builder wikipedia_languages
]]

-- Tables dont chaque champ est examiné, gardé ou écarté séparément.
local MAPS = set[[ footer statistics style_tweaks ]]

-- Textes libres : une barre oblique y est normale, ils ne sont qu'affichés.
local FREE_TEXT = set[[
    reader_footer_custom_text screensaver_message screensaver_exit_message simpleui_topbar_custom_text
]]

-- Ces valeurs composent une adresse ou un nom de fichier.
local LANGUAGE = "^[%w_@-]+$"
local LANGUAGES = set[[
    hyph_alg_default hyph_alg_fallback keyboard_layout keyboard_layout_default language text_lang_default
    text_lang_fallback translator_from_language translator_to_language wikipedia_last_language
    wikipedia_languages
]]
LANGUAGES.hyph_alg_default, LANGUAGES.hyph_alg_fallback = nil, nil -- noms de dictionnaires : « French.pattern »

local function classifyReader(key)
    if BOOLEANS[key] then return "boolean" end
    if NUMBERS[key] then return "number" end
    if STRINGS[key] then return "string" end
    if TABLES[key] then return "table" end
    if MAPS[key] then return "map" end
    if ANY[key] then return "any" end
    if key:find("^cre_header_%l+") then return "number" end
    -- Réglages par défaut du menu du bas, sauf les feuilles de style (chemins).
    if key:find("^k?c?opt_[%w_]+$") and key ~= "copt_css" and key ~= "copt_fb2_css" then return "any" end
end

--- Autres fichiers

local function classifyGestures(key)
    if key == "gesture_fm" or key == "gesture_reader" then return "map" end
    if key == "custom_multiswipes" then return "table" end
end

local function classifyHotkeys(key)
    if key == "hotkeys_fm" or key == "hotkeys_reader" then return "map" end
    if key == "type_to_search" or key == "press_key_does_hotkeys" then return "boolean" end
end

-- Familles reprises de `features/sui_backup.lua` (SimpleUI). Restent sur la liseuse : livres
-- terminés, dossiers et historiques, caches, marques de migration, prénom donné à la mascotte.
local SIMPLEUI_PREFIXES = {
    "simpleui_action_", "simpleui_bar_", "simpleui_bento_width_", "simpleui_browsemeta_", "simpleui_coll_",
    "simpleui_collections_", "simpleui_cover_strip_", "simpleui_cqa_", "simpleui_critter_cfg_",
    "simpleui_cs_", "simpleui_custom_qa_", "simpleui_fc_", "simpleui_hide_label_", "simpleui_hs_",
    "simpleui_icon_preset", "simpleui_label_outside_", "simpleui_launcher_", "simpleui_layout", "simpleui_lib_",
    "simpleui_menu_hidden_", "simpleui_navbar_", "simpleui_pagination_", "simpleui_qa_custom_qa_",
    "simpleui_qs_bar_", "simpleui_quote_", "simpleui_reader_cover_", "simpleui_reading_goals_",
    "simpleui_statusbar_", "simpleui_style_", "simpleui_sysicon_", "simpleui_tb_", "simpleui_titlebar",
    "simpleui_topbar_", "simpleui_ui_font_", "simpleui_wallpaper_",
}
local SIMPLEUI_KEYS = set[[
    simpleui_bars_transparent simpleui_custom_screens simpleui_daily_pages_goal
    simpleui_daily_reading_goal_secs simpleui_enabled simpleui_go_homescreen simpleui_go_library
    simpleui_home_backdrop simpleui_home_key_opens_hs simpleui_homescreen_preset
    simpleui_icon_active_preset simpleui_library_backdrop simpleui_manual_books_in_all_time
    simpleui_menu_swipe simpleui_menu_tap simpleui_module_backdrop simpleui_monthly_reading_goal_secs
    simpleui_onboarding_done simpleui_pb_home_opens_hs simpleui_preserve_deleted_books_in_stats
    simpleui_qa_list simpleui_cqa_list simpleui_reading_goal simpleui_recent_folders_enabled
    simpleui_streak_mode simpleui_tbr_auto_remove_finished simpleui_toggle_home_library
    simpleui_weekly_days_goal
]]

local SIMPLEUI_UPDATES = "simpleui_updater_auto_check" -- recherche des nouvelles versions de SimpleUI

local function classifySimpleUI(key)
    if key == SIMPLEUI_UPDATES then return "boolean" end
    -- SimpleUI exécute (`dofile`) le fichier de citations dont le nom est enregistré.
    if key:find("quote_custom", 1, true) or key:find("_deck_", 1, true) or not key:find("^[%w_]+$") then return end
    if SIMPLEUI_KEYS[key] or key:find("^simpleui_[%w_]+_instances$") then return "any" end
    for _i, prefix in ipairs(SIMPLEUI_PREFIXES) do
        if key:sub(1, #prefix) == prefix then return "any" end
    end
end

-- Absents des sauvegardes faites avant la 1.5.2 : leur absence ne dit rien, ceux de la liseuse restent.
local function isRecentSimpleUI(key)
    return key == SIMPLEUI_UPDATES or key:find("^simpleui_launcher_") ~= nil
end

local function classifyMenuOrder()
    return "table"
end

-- Ni l'identifiant ni le nom de la liseuse (`elzevirdevice.lua`) : ils sont à elle seule.
local function classifyElzevir(key)
    if key == "simple_mode" or key == "topbar" or key == "bottombar" or key == "sync_fonts" or key == "sync_metadata"
            or key == "sync_shelves" or key == "sync_marks" or key == "sync_highlights"
            or key == "sync_summary" or key == "update_notify" or key == "update_backup" then
        return "boolean"
    end
    if key == "bars" or key == "bars_mine" then return "table" end -- valeurs vérifiées à la lecture (`Bars.options`)
    if key == "bars_gesture" then return "table" end -- contient des actions de geste : `has_actions` ci-dessous
    if key == "auto_sync" then return "map" end
end

-- Intervalles proposés, en heures ; 0 : jamais.
local SYNC_HOURS = { 0, 1, 3, 6, 12, 24 }

-- Les choix de la page « Synchronisation », et rien d'autre : `since` est propre à la liseuse.
local function isElzevirField(_key, name, value)
    if name == "start" or name == "stop" then return type(value) == "boolean" end
    if name ~= "hours" then return false end
    for _i, hours in ipairs(SYNC_HOURS) do
        if value == hours then return true end
    end
    return false
end

--- Examen des valeurs

-- Noms de champs refusés à toute profondeur : secrets, et code désigné par son nom.
local REFUSED_FIELDS = {
    "passw", "passphrase", "secret", "token", "userkey", "username", "api_?key", "credential", "cookie",
    "plugin_method", "quote_custom",
}
-- Actions de geste ou de bouton qui ouvriraient un accès à la liseuse.
local REFUSED_ACTIONS = { "ssh", "httpinspector", "http_inspector", "http_server", "terminal", "shell", "telnet" }

local function matches(text, patterns)
    text = text:lower()
    for _i, pattern in ipairs(patterns) do
        if text:find(pattern) then return true end
    end
    return false
end

local function isPlainText(text)
    if not text:find("[/\\]") then return true end
    -- Polices livrées avec KOReader.
    return text:find("^%./fonts/[%w%-_ ./]+%.[ot]t[fc]$") ~= nil and not text:find("..", 1, true)
end

local function isSafe(value, has_actions, depth)
    local kind = type(value)
    if kind == "boolean" then return true end
    if kind == "number" then return value == value and value ~= math.huge and value ~= -math.huge end
    if kind == "string" then return isPlainText(value) and not (has_actions and matches(value, REFUSED_ACTIONS)) end
    if kind ~= "table" or depth > MAX_DEPTH then return false end
    for k, v in pairs(value) do
        if type(k) == "boolean" or type(k) == "table" or not isSafe(k, has_actions, depth + 1)
                or not isSafe(v, has_actions, depth + 1) then
            return false
        end
        if type(k) == "string" and v ~= "" and matches(k, REFUSED_FIELDS) then return false end
    end
    return true
end

local function isLanguage(value)
    if type(value) == "string" then return value:find(LANGUAGE) ~= nil end
    for _k, v in pairs(value) do
        if type(v) ~= "string" or not v:find(LANGUAGE) then return false end
    end
    return true
end

local function isAcceptable(key, value, kind, has_actions)
    if kind ~= "any" and type(value) ~= kind then return false end
    if FREE_TEXT[key] then return type(value) == "string" and #value <= 1000 end
    if LANGUAGES[key] then return isLanguage(value) end
    if key == "screen_dpi" or key == "custom_screen_dpi" then return value >= 90 and value <= 900 end
    return isSafe(value, has_actions, 1)
end

-- Propres à un modèle : densité de l'écran et éclairage.
local function isDisplay(key)
    return key == "screen_dpi" or key == "custom_screen_dpi" or key == "is_frontlight_on"
        or key:find("^frontlight_") ~= nil
end

local Settings = {
    READER = "settings.reader",
    SIMPLEUI = "settings/simpleui/sui_settings",
    ELZEVIR = "settings/elzevir",
    SYNC_HOURS = SYNC_HOURS,
    MENU_ORDER = { reader = "settings/reader_menu_order", filemanager = "settings/filemanager_menu_order" },
}

--- Fichiers connus, dans l'ordre de restauration. Aucun autre nom n'est lu ni écrit.
--- `accepts` : examen supplémentaire des champs d'une table « map ». `keeps` : réglages gardés s'ils manquent à la sauvegarde.
Settings.FILES = {
    { name = Settings.READER, classify = classifyReader },
    { name = "settings/gestures", classify = classifyGestures, has_actions = true },
    { name = "settings/hotkeys", classify = classifyHotkeys, has_actions = true },
    { name = Settings.SIMPLEUI, classify = classifySimpleUI, has_actions = true, keeps = isRecentSimpleUI },
    { name = Settings.MENU_ORDER.reader, classify = classifyMenuOrder },
    { name = Settings.MENU_ORDER.filemanager, classify = classifyMenuOrder },
    { name = Settings.ELZEVIR, classify = classifyElzevir, accepts = isElzevirField, has_actions = true },
}

--- Partie sauvegardable de `data`, et nombre de réglages connus mais écartés.
function Settings.filter(file, data)
    local kept, refused = {}, 0
    for key, value in pairs(data) do
        local kind = type(key) == "string" and file.classify(key)
        if kind == "map" and type(value) == "table" then
            local map = {}
            for k, v in pairs(value) do
                if isSafe({ [k] = v }, file.has_actions, 1) and (not file.accepts or file.accepts(key, k, v)) then
                    map[k] = v
                else
                    refused = refused + 1
                end
            end
            kept[key] = map
        elseif kind and kind ~= "map" and isAcceptable(key, value, kind, file.has_actions) then
            kept[key] = value
        elseif kind then
            refused = refused + 1
        end
    end
    return kept, refused
end

--- Remplace dans `data`, sur place, la partie sauvegardable par `received`, déjà filtré. Un réglage
--- absent de la sauvegarde y avait sa valeur par défaut : il est effacé. `keep_display` : ne toucher ni à
--- l'écran ni à l'éclairage (sauvegarde d'un autre modèle).
function Settings.merge(file, data, received, keep_display)
    local replaceable = Settings.filter(file, data)
    if keep_display and file.name == Settings.READER then
        for _i, settings in ipairs{ replaceable, received } do
            for key in pairs(settings) do
                if isDisplay(key) then settings[key] = nil end
            end
        end
    end
    if received.plugins_disabled then received.plugins_disabled.elzevir = nil end
    -- Un module désactivé ici le reste.
    if type(replaceable.plugins_disabled) == "table" then
        local disabled = received.plugins_disabled or {}
        for name in pairs(replaceable.plugins_disabled) do disabled[name] = true end
        received.plugins_disabled = disabled
    end
    for key, value in pairs(replaceable) do
        if file.classify(key) == "map" then
            for k in pairs(value) do data[key][k] = nil end
        elseif received[key] ~= nil or not (file.keeps and file.keeps(key)) then
            data[key] = nil
        end
    end
    for key, value in pairs(received) do
        if file.classify(key) == "map" and type(data[key]) == "table" then
            for k, v in pairs(value) do data[key][k] = v end
        else
            data[key] = value
        end
    end
end

return Settings
