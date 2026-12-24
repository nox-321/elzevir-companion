# Elzevir companion

The KOReader plugin for [Elzevir](https://github.com/nox-321/elzevir), a self-hosted EPUB library. Elzevir serves the books (OPDS) and keeps the reading progress (kosync); `elzevir.koplugin` sets both up on the e-reader in one step and adds what KOReader lacks for daily use.

![Top bar while reading](captures/apercu-lecture.png)

## Features

- **Set up Elzevir**: enter the address, username and password once. The plugin adds the OPDS catalog, generates the sync key and turns on progress sync.
- **Sync now**: downloads the books flagged "Send to e-reader" in Elzevir, from the menu or from a tab in [SimpleUI](https://github.com/doctorhetfield-cmd/simpleui.koplugin). The SimpleUI library then shows the new books, also after a download from KOReader's own OPDS catalog.
- **Inventory**: after each sync, or from the menu, tells Elzevir which EPUBs are in the sync folder. Only fingerprints are sent, never titles or file names.
- **Send missing books**: lists the EPUBs in the sync folder that Elzevir does not have and uploads the ones you tick. Never automatic; nothing on the e-reader is changed or deleted.
- **Top bar while reading**: book title and time, with no separator line. Off by default.
- **Simple mode**: short menus, the same in the library and while reading. Reversible, and nothing is disabled.
- **Settings backup**: saves the KOReader and SimpleUI settings to Elzevir and restores them. Passwords, keys, Wi-Fi networks, server addresses and folders are never sent. Before restoring, the plugin names the e-reader the backup comes from; if it is another model, or an unknown one, the screen density and front light are left alone.
- **E-reader name**: tells several e-readers apart in Elzevir, even of the same model. Set it during setup, change it from the menu.

The plugin follows KOReader's language: French, or English for every other language ([add one](docs/TRANSLATING.md)).

## Requirements

- An Elzevir server reachable over **HTTPS** ([what the plugin expects from it](#what-the-plugin-expects-from-the-server)).
- **KOReader v2026.07.1**, with its OPDS and "Progress sync" plugins enabled. The plugin relies on KOReader internals, so other versions may not work.
- SimpleUI is optional.

Developed for a Vivlio InkPad 4 (PocketBook) and tested on the Linux x86_64 emulator. The current version **has not yet been validated on the e-reader itself**; see the log in [`VERSIONS.md`](VERSIONS.md) (French).

## Installation

### The plugin only

For an e-reader that already runs KOReader:

1. Connect the e-reader over USB.
2. Copy the folder `koreader/plugins/elzevir.koplugin` into KOReader's `plugins` folder:

   | Device | Path |
   |---|---|
   | Vivlio / PocketBook | `applications/koreader/plugins/` |
   | Kobo | `.adds/koreader/plugins/` |

3. Eject it and restart KOReader.
4. Open Tools → **Elzevir** (second page of the menu) → **Set up Elzevir**.

Setting up replaces the account's sync key: any other e-reader on that account has to be set up again. The plugin asks before doing it.

### KOReader, SimpleUI and the plugin

For PocketBook devices. The script downloads the official KOReader archive, checks its SHA-256, and assembles it with SimpleUI and the plugin, at the versions pinned in `VERSIONS.md`:

```sh
git clone --recurse-submodules https://github.com/nox-321/elzevir-companion
cd elzevir-companion
./install.sh
```

On Windows, install [Git](https://git-scm.com/download/win), then run `install.bat` (or double-click it) instead of `install.sh`.

Copy the **contents** of `build/device/` to the root of the e-reader, merging folders. Before reading, check that tapping the top of a page opens the menu.

If the submodule is missing, run `git submodule update --init --recursive`. To download the KOReader archive again, use `./install.sh --force` or `install.bat -Force`.

## Updating

```sh
git pull
git submodule update --init --recursive
```

Then replace the `elzevir.koplugin` folder on the e-reader, or run the script again and copy its output, and restart KOReader. The plugin's settings are stored elsewhere and are kept.

This repository used to pin a SimpleUI fork; it now uses the official SimpleUI. Update `elzevir.koplugin` first or at the same time: the plugin now refreshes the library itself. The **Sync** tab and the SimpleUI settings are kept. If the submodule was already cloned, run `git submodule sync` before `git submodule update`.

If you used the former user patches `2-elzevir-sync.lua` and `2-elzevir-topbar.lua`, leave them in place: the plugin offers to retire them at startup.

To move to another version of KOReader or SimpleUI, follow the procedure in `VERSIONS.md` §4.

## What the plugin expects from the server

| Route | Authentication | Used for |
|---|---|---|
| `POST /api/auth/login` | username and password (JSON) | setup; returns the `elzevir_session` cookie |
| `POST /api/auth/sync-key` | session cookie, and the password again | setup; returns `sync_key` and invalidates the previous key |
| `POST /api/auth/logout` | session cookie | end of setup |
| `GET /opds/recent`, and the downloads it links to | HTTP Basic | **Sync now**, through KOReader's OPDS plugin |
| `GET /users/auth`, `PUT /syncs/progress`, `GET /syncs/progress/:document` | `x-auth-user`, `x-auth-key` (MD5 of the sync key) | progress, through KOReader's "Progress sync" plugin |
| `POST /device/backups`, `GET /device/backups`, `GET /device/backups/:id` | HTTP Basic | settings backup and restore |
| `PUT /device/inventory` | HTTP Basic | inventory, after **Sync now** or from the menu |
| `POST /device/books` | HTTP Basic | sending the books missing from the server |

- **Version.** Elzevir has no numbered releases yet. Use a server recent enough to include the migration `006_device_backups.sql`. On an older one, setup and sync work, but backups do not. The inventory needs a server that has `PUT /device/inventory`; without it, syncing works as before. Sending books needs `POST /device/books`; on an older server, the plugin says so.
- **E-reader identity.** Backups and inventories carry `device_id`, `name` and `model`: see [`docs/SPEC-LISEUSES.md`](docs/SPEC-LISEUSES.md) §3 (French), kept in both repositories. An older server answers 400; the plugin then sends the request again without them, and that server tells e-readers apart by model only.
- **HTTPS.** Elzevir refuses the catalog, the backups, the inventory and the books sent over plain HTTP unless `OPDS_ALLOW_HTTP=true`, which is meant for local tests.
- **Temporary password.** An account created or reset by an administrator must first choose its own password in the web app. Until then, the server refuses the sync key, the catalog, the backups, the inventory and the books sent.
- **Flagged books.** `/opds/recent` only lists flagged books. The server clears the flag after a complete download by a client whose `User-Agent` starts with `KOReader/`.
- **Backup format.** A JSON document with `format: 1`, 1 MB at most: see [`docs/SPEC-KO-SIMPLE.md`](docs/SPEC-KO-SIMPLE.md) §2 (French). A change on either side has to be made in both repositories.
- **Inventory format.** See [`docs/SPEC-INVENTAIRE.md`](docs/SPEC-INVENTAIRE.md) §2 (French), also kept in both repositories.
- **Sent books.** See [`docs/SPEC-IMPORT-LISEUSE.md`](docs/SPEC-IMPORT-LISEUSE.md) §2 (French), also kept in both repositories. One EPUB per request, 100 MB at most. A reverse proxy in front of Elzevir must accept that size.

## Security

- The e-reader's identifier is random and only used to group its data. It is sent to your Elzevir server, never backed up nor restored.
- KOReader **does not verify HTTPS certificates**, whichever plugin is used: the connection is encrypted, but a fake server would go unnoticed. Avoid public Wi-Fi.
- The password is stored unencrypted in KOReader's `settings/opds.lua`, as when a catalog is added by hand.
- Before a restore, the current settings are copied to `settings/elzevir-avant-restauration/` on the e-reader. These copies may contain passwords and are never deleted.

## Development

```sh
cd koreader
luajit tests/device_test.lua
luajit tests/i18n_test.lua
luajit tests/inventory_test.lua
luajit tests/library_test.lua
luajit tests/settings_test.lua
luajit tests/upload_test.lua
```

`luajit` also ships with KOReader.

| Path | Contents |
|---|---|
| `koreader/plugins/elzevir.koplugin/` | the plugin |
| `koreader/tests/` | tests |
| `upstream/simpleui.koplugin/` | submodule: SimpleUI, unmodified |
| `install.sh`, `install.ps1`, `install.bat` | assembly scripts, to be kept in step |
| `VERSIONS.md` | pinned versions, update procedure, validation log (French) |

## Documentation

- [`docs/README.fr.md`](docs/README.fr.md): full guide in French, with KOReader display settings, every feature in detail, known limitations and technical notes.
- [`docs/TRANSLATING.md`](docs/TRANSLATING.md): how to translate the plugin.
- [`docs/NOTES.md`](docs/NOTES.md): open issues and KOReader pitfalls (French).
- Specs (French): [setup](docs/SPEC-CONFIG-LISEUSE.md), [Sync action](docs/SPEC-BOUTON-SYNC.md), [simple mode and backups](docs/SPEC-KO-SIMPLE.md), [inventory](docs/SPEC-INVENTAIRE.md), [sending books](docs/SPEC-IMPORT-LISEUSE.md), [e-reader names](docs/SPEC-LISEUSES.md).

## License

No license file has been added yet. SimpleUI (GPL-3.0) and KOReader (AGPL-3.0) keep their own licenses.
