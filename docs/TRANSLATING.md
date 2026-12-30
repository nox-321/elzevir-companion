# Translating the plugin

The plugin ships in French and English. Adding a language takes one file; nothing else in the code changes. The Elzevir server and web app are translated in their own repository: see [its guide](https://github.com/nox-321/elzevir-server/blob/main/docs/TRANSLATING.md).

## Adding a language

The example below adds German (`de`). The file name is a [BCP 47 tag](https://www.rfc-editor.org/info/bcp47): `de`, `pt`, or `pt-BR` for a regional variant. Use the same code as in Elzevir.

1. In `koreader/plugins/elzevir.koplugin/elzevirlocales/`, copy `en.lua` to `de.lua` and translate the values. There is no list to update: the file is found by its name.
2. Run the checks, from the repository root:

   ```sh
   (cd koreader && luajit tests/i18n_test.lua)
   ```

3. To try it, copy the `elzevir.koplugin` folder to the `plugins` folder of KOReader, choose the language in KOReader and restart it.

Optionally, translate the version notes shown on the Update page: create `CHANGELOG.de.md` with a `## X.Y.Z` section, like `CHANGELOG.fr.md`. The release publishes it as `notes-de.md`; without it, the notes are shown in English.

Right-to-left languages are not supported: the layout would need work first.

## Writing translations

French (`fr.lua`) is the reference: its keys and parameters apply to every language. English (`en.lua`) is often the easier source to translate from.

- **Keys** stay as they are; translate only the values. A missing, extra or misspelled key fails the checks.
- **Parameters** such as `{title}` must all be kept, under the same name. Move them wherever the sentence needs them.
- **File name:** the code uses a hyphen (`pt-BR.lua`), although KOReader writes `pt_BR`. `pt.lua` also serves `pt_BR` and `pt_PT` when they have no file of their own.
- **No plural forms.** Word the text so that it suits any number: `Other catalogs deleted: {count}.`
- **Line breaks** are written `\n`. Keep the blank lines (`\n\n`).
- **Dates** are built from `date.dayTime`, `date.full` and the twelve `date.month…` texts: reorder `{day}`, `{month}`, `{year}` and `{time}` as needed.
- **Settings window:** keep `button.*`, `window.*`, `bars.off`, `bars.left`, `bars.center` and `bars.right` short. A text that is too long is cut with “…”: check the pages on the e-reader.
- **Simple mode** (`simple.*`) renames KOReader's own menu entries. Keep these labels short.
- **Quoted names** must match the screen: KOReader's wording for its own entries and settings, and the plugin's own texts for the others (`menu.settings`, `page.reading`, `menu.fullMenus`…).
- Keep **terms consistent** with the Elzevir web app: shelf, trash, cover, volume, sync key, statuses.
- Do not translate book data or the names Elzevir, KOReader, OPDS, EPUB and ISBN.

## Adding text to the code

Add the key to `fr.lua` **and** to every other language. Then use `local t = require("elzevirlang").t` and `t("server.failed", { status = code })`.

Write whole sentences with parameters. Never assemble a sentence from translated fragments, since word order differs between languages. If a key is missing at runtime, the English text is shown.

Logs stay in French, and so do the names of files and folders written on the e-reader, which must not change with the language. Texts already provided by KOReader go through its own `gettext`.

## How the language is chosen

The plugin follows KOReader's language. The most specific match wins (`pt-BR`, then `pt`), and English is used if there is none.

The plugin also sends that language in `Accept-Language`, so server errors shown on the e-reader follow it, unless the Elzevir account has a language of its own.
