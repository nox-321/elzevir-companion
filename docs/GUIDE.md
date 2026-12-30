# Elzevir companion: technical guide

Everything the [README](../README.md) leaves out. Using the plugin day to day is described in more depth in the [French guide](README.fr.md).

## Features in detail

- **Elzevir settings**: a full-screen window, opened from Tools → **Elzevir** → **Elzevir settings…**. It works with or without SimpleUI. KOReader's menu only keeps **Sync now**, **Send books to the server** and this window. It also opens with a gesture, or from SimpleUI: see [below](#opening-the-settings).
- **Setup**: with a [code](#pairing-with-a-code), or with the address, username and password. The plugin adds the OPDS catalog and turns on progress sync.
- **Sync now**: downloads the books flagged "Send to e-reader" in Elzevir, from the menu or from a tab in [SimpleUI](https://github.com/doctorhetfield-cmd/simpleui.koplugin). The SimpleUI library then shows the new books, also after a download from KOReader's own OPDS catalog. A window shows the progress and can be interrupted; once the books are there, it can be hidden. A summary follows, with the titles received; without it (Sync → **Summary after a sync**), one line is enough when all is well.
- **Elzevir library**: every book of the account, with covers, search, series, shelves and sort. **Receive now** flags the book and syncs; a book already here can be opened. From the Elzevir menu, the settings, or a gesture. Needs a connection and Elzevir server 1.6.1.
- **History**: the last 20 syncs, manual or automatic. The home page of the settings points out a failure.
- **Automatic sync**: in Elzevir settings → **Sync**. See [below](#automatic-sync).
- **Inventory**: after each sync, tells Elzevir which books (EPUB and CBZ) are in the sync folder. Only fingerprints are sent, never titles or file names.
- **Highlights and reading time**: after the inventory, sends the highlights and notes of the books Elzevir has, and the time KOReader's reading statistics recorded per book and per day. Only what changed is sent, without a window. Plain bookmarks are ignored, and nothing is sent about reading time if the statistics are disabled. Highlights made with a very old KOReader are sent once the book has been opened again.
- **Your corrections**: title, authors, series, volume, language and summary changed in KOReader's "Book information" are sent after the inventory, and suggested on the Elzevir site, where you accept or ignore them. Those made before 1.6.0 are too, at the first sync. Nothing changes on the e-reader or in Elzevir without your consent. To stop: Sync → **Send my corrections**. Needs Elzevir server 1.6.0.
- **Ratings and reviews**: the stars and the review of KOReader's "Book status" are sent last, for the books Elzevir has. They stay private to your account. The most recent change wins; clearing one on the e-reader only withdraws what that e-reader had sent. Needs Elzevir server 1.6.0.
- **Received from the site**: highlights and notes, shelves, read books and ratings. See [below](#received-from-the-site).
- **Fonts**: after the books, installs the fonts uploaded in Elzevir. See [below](#fonts).
- **Send books to the server**: lists the books (EPUB and CBZ) in the sync folder that Elzevir does not have, by title and author (or file name if the book gives none), and uploads the ones you tick, one by one or with **Check all**. Books deleted from Elzevir are listed separately, and only put back if you ask. Never automatic; nothing on the e-reader is changed or deleted.
- **Status bars while reading**: one at the top, one at the bottom, each with the items you choose. Off by default. See [below](#status-bars).
- **Simple mode**: short menus, the same in the library and while reading. Reversible, and nothing is disabled.
- **Settings backup**: saves the KOReader and SimpleUI settings, and the plugin's own (status bars and presets, font sync, automatic sync, sync summary, updates), to Elzevir and restores them. The list shows the name and the pin given to a backup in the web app. Passwords, keys, Wi-Fi networks, server addresses and folders are never sent. Before restoring, the plugin names the e-reader the backup comes from; if it is another model, or an unknown one, the screen density and front light are left alone.
- **E-reader name**: tells several e-readers apart in Elzevir, even of the same model. Change it in **E-reader and account**.
- **Book folder**: where the synced books go, in **Sync**. Books already there are not moved.
- **Updates**: announces a new version with a "!" badge, installs it when you ask, and can go back to the previous one ([details](#from-the-plugin)).
- **About and troubleshooting**: versions, [connection test and log](#troubleshooting), library refresh, removal of old Elzevir files if there are any, gestures.

The plugin follows KOReader's language: French, or English for every other language ([add one](TRANSLATING.md)).

## Requirements

- An Elzevir server reachable over **HTTPS** ([what the plugin expects from it](#what-the-plugin-expects-from-the-server)).
- **KOReader v2026.07.1**, with its OPDS and "Progress sync" plugins enabled. The plugin relies on KOReader internals, so other versions may not work.
- SimpleUI is optional.

Developed for a Vivlio InkPad 4 (PocketBook) and tested on the Linux x86_64 emulator. The current version **has not yet been validated on the e-reader itself**; see the log in [`VERSIONS.md`](../VERSIONS.md) (French).

## Opening the settings

Besides KOReader's menu:

- **With a gesture**: KOReader's gesture settings → General → "Elzevir settings". It works in the library and while reading.
- **From the SimpleUI home screen**: Elzevir settings → **E-reader and account** → **Add to the home screen**. The "Elzevir" button joins the first visible quick actions row that has room; without one, a new row is added at the bottom of the first page where it fits, or on an extra page if the home screen is full (or in landscape). The message says which page. Nothing else on the home screen changes, and doing it again adds nothing. Move or remove it in SimpleUI's own settings.
- **Anywhere SimpleUI offers its actions** (navigation bar, quick actions, action list): choose "Elzevir".

The button is part of the [settings backup](#features-in-detail), like the rest of the home screen. Restoring a backup made before it was added removes it; add it again. If the plugin is removed, SimpleUI hides it.

## Pairing with a code

![The code to type in the web app](../captures/pairing.png)

Needs Elzevir server 1.5.0, over HTTPS.

1. On the e-reader: Elzevir settings → **Pair with a code** (or **E-reader and account** → **Pair with a code**). Check the address: a code appears, valid for 10 minutes.
2. On a computer or phone, in the Elzevir web app: Settings → E-reader → **Pair an e-reader**. Type the code, check the name of the e-reader, and confirm.
3. The e-reader configures itself within a few seconds, then offers to sync and, with SimpleUI, to add the "Elzevir" button to the home screen.

- The e-reader gets **an access of its own**, limited to the catalog, the e-reader routes and progress sync. Your password never reaches it, and other e-readers keep working.
- Revoking the access in the web app, or changing the password, cuts the e-reader off. "Sync now" then says so and offers to pair it again. Automatic sync tries once a day at most, because repeated refusals would block your whole network for a while.
- Pairing an e-reader already set up with a password replaces that password by the new access.
- With an older server, use **Address and password**. This replaces the account's sync key: any other e-reader set up with a password has to be set up again.

## Automatic sync

Off by default. Three triggers, alone or combined, at least 10 minutes apart:

| Setting | When |
|---|---|
| When turning on | KOReader starts, or the e-reader wakes up |
| When turning off | the e-reader goes to sleep, or KOReader closes |
| Every 1, 3, 6, 12 or 24 h | while awake; a missed deadline is caught up at wake-up |

It downloads the flagged books and sends the inventory, in the background. It never shows a window: the date and result of the last one are in **Sync** → **History**, and failures also in `crash.log`.

- **Wi-Fi.** On PocketBook, if Wi-Fi is off, the plugin turns it on, tries the saved networks for 30 seconds at most, and turns it off afterwards. Wi-Fi that was already on stays on, and so does Wi-Fi you start using in the meantime. On other devices, the plugin never turns Wi-Fi on: it only syncs if already connected.
- **When turning off.** Wi-Fi is not turned on and no book is downloaded, because the system may freeze KOReader at any moment. If Wi-Fi is already connected, the inventory is sent, in 4 seconds at most. The rest is done at the next wake-up or start.
- **Interrupted downloads.** The book stays flagged, and nothing incomplete appears in the library. A comic (CBZ) [resumes](#cbz-comics) at the next sync; an EPUB starts over. A book is unflagged only once the e-reader has confirmed that it arrived; a confirmation that could not be sent goes out before the next sync.
- The book being read is not replaced: it stays flagged until a sync finds it closed.
- KOReader's own "Progress sync" still connects by itself when a book is open, and may show its own windows.

⚠ Turning Wi-Fi on silently uses an undocumented PocketBook command (`netagent connect_silent`), [reported to work](https://github.com/szymonnogiec/koreader-pocketbook-wifi) on InkPad 4 and Verse, but not on InkPad Color 3. It has not been tested on the Vivlio InkPad 4 with this plugin. If it fails, the sync gives up without a message.

An action you start yourself (sync, backup, update…) uses the same command: the system's list of networks no longer opens by itself. If no saved network answers within 30 seconds, a message says so, and its **Choose a network** button opens that list. KOReader's own menus and progress sync are not changed.

## Received from the site

Needs Elzevir server 1.6.1. Each of the first three has its switch in Elzevir settings → **Sync**.

- **Highlights and notes** added, changed or deleted on the site are applied when the book is opened, or within a few seconds if it is open and nothing else is in use (menu, selection, dialog). A closed book is never written to. If both sides changed, the e-reader's version is kept; a passage that cannot be found is not added, and the site says so. The highlights are first copied to `settings/elzevir-surlignages/`, three copies per book.
- **Shelves** become KOReader collections, with the books that are on the e-reader. A collection you made yourself is never changed, even with the same name. Turning the option off leaves the collections as they are.
- **Read books and ratings** set on the site are applied to the book's status, unless you changed it more recently on the e-reader.
- **Resuming a book** read on the site (EPUB): KOReader's "Progress sync" works as before, with its own settings. The plugin adds the text at the top of the page to the position it sends, and looks for the site's text in the book when it receives one. Repeated text: same chapter, then nearest percentage. Not found: the page does not move, and a window offers to go to the percentage.

## Fonts

Fonts uploaded in Elzevir (Settings → E-reader → Fonts) are installed at each sync, manual or automatic, in `fonts/elzevir/` inside KOReader's folder. To stop, turn off **Fonts** → **Sync fonts**: the fonts already installed stay. That page also shows the fonts received, each in its own typeface, and those refused.

- A new font can be used without restarting. The font menu lists it from the next book you open.
- A font deleted from Elzevir is removed from the e-reader, only if the plugin installed it and the file has not changed since. KOReader keeps it in its menus until it restarts, which **Sync now** offers to do. Automatic sync says nothing.
- A book that used a removed font opens with your default font. By itself, KOReader would pick the font that looks closest.
- Before installing a font, the plugin opens it, lays out a page and draws its characters in a separate process. If that fails or takes more than a minute, the font is refused, and **Sync now** says so. It is tried again after a KOReader update, or once uploaded again.
- The file name ends with the start of the file's fingerprint (`My-Font-97b981d39fab.ttf`): KOReader finds some of its own fonts by file name, and must not mistake yours for them.
- `fonts/elzevir/elzevir.lua` lists what the plugin installed. Other files in that folder are left alone.

## Status bars

![Bottom status bar settings](../captures/status-bar.png)

Elzevir settings → **Reading** → **Top bar** and **Bottom bar**. Each is turned on separately, and every setting applies at once to the open book. A preview at the top of the page shows the result.

- **Presets**: **Minimal** (page and percentage), **Full**, and **My settings**, where your own choices are kept when you apply another preset. A preset replaces the items, the separator and the progress line; margins, text size and gestures do not change.

- **Items**, available in both bars, on the left, in the center or on the right: book title, chapter title, author, time, Wi-Fi icon (only while Wi-Fi is on), battery, page, progress in %, pages left in the chapter, time left in the chapter or the book. By default: title and time at the top, page and progress at the bottom. Text that is too long is cut with "…"; if there is still no room, the last items are left out. The page lists the items on the bar; **Add an item** shows the others, and **Remove** takes one off.
- **Look**: margin from the edge of the screen (0 to 100 pixels), text size, separator line and, at the bottom, a progress line with chapter marks.
- **Gestures**, on the bar only, each of which can be turned off: a tap at the top opens KOReader's top menu; a tap at the bottom opens the reading settings or goes to the next page, whichever you choose (always forward in the book, also when read from right to left); a long-press at the bottom opens "Skim document". They come before KOReader's own corner gestures, but only on the strip taken by the bar.
- **[Hide or show the bars](../captures/hide-gesture.png)** with a gesture: **Reading** → **Hide the bars with a gesture**. Choose a corner (tap or long-press), a swipe along an edge, or two fingers; **None** removes it. If the gesture already does something, the plugin says what and asks first; it gets that action back when you choose another gesture. The space stays reserved, so the text does not move. A corner chosen here works even where a bar is. KOReader's other gestures, such as swipes in several directions, can still be set in its own gesture settings → Reader → "Elzevir: show or hide the bars".
- **KOReader's own bars** are hidden while the matching Elzevir bar is on. Their settings are never changed: **Back to KOReader's bars**, or removing the plugin, brings them back as they were.
- **PDFs and comics**: off unless you turn on "Also show on these books". The top bar then covers the top of the picture; the bottom one takes the place of KOReader's.
- **Continuous scrolling** of EPUBs: KOReader's bars come back, because there is no margin to use and lines would be hidden.
- Time left comes from KOReader's reading statistics: nothing shows if they are turned off.
- The screen is refreshed for the time only when the minute changes. If a bar fails, it is removed, KOReader's comes back, and `crash.log` says why.

These bars replace the top bar of earlier versions: if it was on, it stays, with the title in the center and the time on the right.

## Corrected books

After a correction in Elzevir, flag the book again: its next sync **replaces the file already on the e-reader, under its current name**. Reading progress, annotations and "Book information" are kept, and the libraries of KOReader and SimpleUI show the new title. File names come from the catalog (author and title) when a book first arrives, and do not follow later corrections; Elzevir does not rename its own files either.

- This applies to "Sync now" and automatic sync, for the Elzevir catalog only. The sync of KOReader's own OPDS plugin still names files after the new title.
- **Another book is never replaced.** The plugin finds the file by the book's identifier, then compares the contents: apart from the book's details, everything must be identical. Otherwise the book is saved under the usual name, or as "Title (2)" if that name is taken by another book, or by the reading progress (`.sdr`) of a book that is gone.
- A book downloaded before 1.2.1, copied by hand or moved to a subfolder of the sync folder is recognized too, with an Elzevir server that has this feature. With an older server, only the books downloaded since 1.2.1, or whose name has not changed, are.
- An open book is not replaced: it stays flagged. "Sync now" says so.
- Duplicates already there are not deleted: only the one read last is updated.
- SimpleUI's home screen shows the old title of an EPUB you have started until you open it again.
- If KOReader is set to store book metadata by file hash, it takes any changed file for a new book: progress and annotations do not follow. The default setting is not affected.

## CBZ comics

They follow the same path as EPUBs: sync, inventory, sending missing books, progress (as a page number). They need an Elzevir server with CBZ support; an older one refuses them, and the plugin says so.

- **Size.** 300 MB at most (EPUB: 100 MB). Larger files are greyed out in the list. Files are read and written piece by piece, never loaded whole.
- **Time.** Neither "Sync now" nor sending has a total time limit on the e-reader: they only give up when nothing moves, for 15 seconds when downloading or 2 minutes when sending. Automatic sync starts no new book after 15 minutes, finishes the current one, and stops after an hour.
- **Interrupted downloads resume** where they stopped at the next sync, manual or automatic, with an Elzevir server that has this feature. If the book was corrected in the meantime, or with an older server, the download starts from the beginning. Until then, the sync folder holds a hidden file (`.elzevir-….part`), checked in full before the comic joins the library, and deleted if the book is unflagged. An interrupted *sending* starts over.
- **Use Sync rather than KOReader's OPDS catalog** for large files: downloading one book from the catalog freezes the screen until it is done, and a cut may leave a truncated file.
- If you restricted the file types in the OPDS catalog's sync settings, add `cbz` to them: otherwise flagged comics are skipped without a message.
- **Title, authors, series.** KOReader ignores the `ComicInfo.xml` of a comic. After each sync, and once after the update for comics already there, the plugin copies title, authors, series, volume, language and summary from it into KOReader's "Book information", for the CBZ files of the sync folder. The comic itself is not changed. A field you edited or reset there is never touched again. No readable `ComicInfo.xml`: nothing changes.
- **Corrections made in Elzevir** arrive with the file: flag the book again. The file already there is replaced ([above](#corrected-books)).
- **CBR** (RAR) is not accepted, even renamed to `.cbz`: convert it. The status bars are off for comics unless you ask for them.

## Installation

### The plugin only

For an e-reader that already runs KOReader:

1. Connect the e-reader over USB.
2. Unzip `elzevir-koplugin-X.Y.Z.zip` from the [latest release](https://github.com/nox-321/elzevir-companion/releases/latest) (or take the folder `koreader/plugins/elzevir.koplugin` of this repository), and copy the `elzevir.koplugin` folder into KOReader's `plugins` folder:

   | Device | Path |
   |---|---|
   | Vivlio / PocketBook | `applications/koreader/plugins/` |
   | Kobo | `.adds/koreader/plugins/` |

3. Eject it and restart KOReader.
4. Open Tools → **Elzevir** (second page of the menu) → **Elzevir settings…** → [**Pair with a code**](#pairing-with-a-code).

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

### From the plugin

Elzevir settings → **Update**. Nothing is ever installed by itself.

1. The plugin reads the latest release of this repository on GitHub and shows its version and notes, in the plugin's language if they were translated, in English otherwise. It also does this by itself, once a day at most, after a sync or when you open the settings, only if the e-reader is already connected: Wi-Fi is never turned on for it. Turn off **Check automatically** to stop: new versions are then neither looked for nor announced.
2. If you accept, it first backs up your settings to Elzevir (**Back up before installing**; if that fails, you decide), then downloads the archive, checks its SHA-256 and its contents, then replaces the plugin and offers to restart KOReader.

Until you update, **Update to vX.Y.Z** comes first in the Elzevir menu, with a "!" badge, and in a black banner at the top of the settings; both open the Update page. The badge is also on the Elzevir tab of simple mode and on the SimpleUI button, unless you chose another icon for it in SimpleUI. If automatic sync only runs "When turning off", it leaves no time for the check: it is then done when you sync yourself or open the settings.

The previous version is kept: **Go back to version X.Y.Z** swaps the two, in either direction. Settings are not touched. If any step fails, the installed plugin stays as it is.

The plugin checks GitHub's HTTPS certificate. If it cannot, it refuses to update, with no way around it: check the e-reader's date first. Updating through an HTTP proxy is not supported. Details, in French: [`MISE-A-JOUR.md`](MISE-A-JOUR.md).

If Wi-Fi does not connect, a message says so and nothing is started. This is true of every action you start yourself, not of automatic sync, which stays silent.

Only the plugin is updated this way, not KOReader or SimpleUI.

### By hand

```sh
git pull
git submodule update --init --recursive
```

Then replace the `elzevir.koplugin` folder on the e-reader, or run the script again and copy its output, and restart KOReader. The plugin's settings are stored elsewhere and are kept.

This repository used to pin a SimpleUI fork; it now uses the official SimpleUI. Update `elzevir.koplugin` first or at the same time: the plugin now refreshes the library itself. The **Sync** tab and the SimpleUI settings are kept. If the submodule was already cloned, run `git submodule sync` before `git submodule update`.

If you used the former user patches `2-elzevir-sync.lua` and `2-elzevir-topbar.lua`, leave them in place: the plugin offers to retire them at startup.

To move to another version of KOReader or SimpleUI, follow the procedure in `VERSIONS.md` §4.

## Troubleshooting

Elzevir settings → **About and troubleshooting**:

- **Test the connection** checks, one after the other: Wi-Fi, server, credentials, catalog, book folder and free space, reading progress. It changes nothing. A failed step says what to do.
- **View the log** shows the plugin's latest messages from KOReader's `crash.log`. Passwords, keys and access tokens are hidden. Messages are in French.
- **Refresh the library**, if a book does not appear in SimpleUI.

## Certificates

Over HTTPS, the plugin checks your server's certificate before sending anything: issued by an authority that KOReader knows (`data/ca-bundle.crt`), for the address you saved, and valid today. A Let's Encrypt certificate works as is. If the check fails, nothing is sent and a message gives the reason:

| Message | What to do |
|---|---|
| not valid today | Check the e-reader's date, then renew the certificate on the server. |
| issued for another address | Use the name the certificate was issued for. An IP address has to be listed as an IP address in the certificate. |
| not from a recognized authority | Have the server send its whole chain (`fullchain.pem`), or see below for a self-signed certificate. On public Wi-Fi, log in to the network first. |
| the proxy refuses | Allow `CONNECT` on the proxy set in KOReader, or turn it off. |

**Self-signed certificate, or private authority:** Elzevir settings → **E-reader and account** → **Accept an unverified certificate**. The option is off by default, asks for confirmation, and applies to one address only, port included. The certificate of that address is then no longer checked at all: use it for your own server, on a network you trust. It is not part of the backups.

An `http://` address works as before. What KOReader opens by itself is not checked: its own OPDS catalog, and its "Progress sync" plugin.

## What the plugin expects from the server

| Route | Authentication | Used for |
|---|---|---|
| `POST /device/pair`, `POST /device/pair/poll` | none | pairing with a code |
| `GET /device/info` | HTTP Basic | server version, connection test |
| `GET /api/health` | none | connection test |
| `POST /api/auth/login` | username and password (JSON) | setup with a password; returns the `elzevir_session` cookie |
| `POST /api/auth/sync-key` | session cookie, and the password again | setup; returns `sync_key` and invalidates the previous key |
| `POST /api/auth/logout` | session cookie | end of setup |
| `GET /opds/recent`, and the downloads it links to | HTTP Basic | **Sync now**, listed by KOReader's OPDS plugin, and automatic sync |
| `GET /users/auth`, `PUT /syncs/progress`, `GET /syncs/progress/:document` | `x-auth-user`, `x-auth-key` (MD5 of the sync key) | progress, through KOReader's "Progress sync" plugin |
| `POST /device/backups`, `GET /device/backups`, `GET /device/backups/:id` | HTTP Basic | settings backup and restore |
| `POST /device/received` | HTTP Basic | confirming the books that arrived, after a sync and before the next one |
| `PUT /device/inventory` | HTTP Basic | inventory, after a sync and before sending books |
| `PUT /device/annotations`, `PUT /device/statistics` | HTTP Basic | highlights, notes and reading time, after the inventory |
| `PUT /device/metadata` | HTTP Basic | corrections made on the e-reader, after the highlights |
| `PUT /device/reviews` | HTTP Basic | ratings and reviews, after the reading time |
| `GET /device/library`, `/library/:id/cover`, `/library/series`, `/library/shelves`, `PUT`/`DELETE /device/library/:id/request` | HTTP Basic | the Elzevir library |
| `PUT /device/positions`, `GET /device/positions/:document` | HTTP Basic | text of the current page, around KOReader's progress sync |
| `POST /device/highlights/applied`, `GET /device/highlights` | HTTP Basic | highlights from the site, before the e-reader's own |
| `GET /device/shelves`, `GET /device/marks` | HTTP Basic | shelves, read books and ratings, last |
| `POST /device/books` | HTTP Basic | sending the books missing from the server |
| `GET /device/fonts`, `GET /device/fonts/:id` | HTTP Basic | fonts, after the books |

- **Version.** Pairing and the server version need Elzevir 1.5.0; everything else works as before with an older one. HTTP Basic uses the account password, or the access received by pairing. On a server without `/device/backups`, setup and sync work, but backups do not. The inventory needs a server that has `PUT /device/inventory`; without it, syncing works as before. Sending books needs `POST /device/books`; on an older server, the plugin says so. Putting back deleted books needs a server that lists them (`removed_books`); otherwise the button is not shown.
- **E-reader identity.** Backups and inventories carry `device_id`, `name` and `model`: see [`SPEC-LISEUSES.md`](SPEC-LISEUSES.md) §3 (French), kept in both repositories. An older server answers 400; the plugin then sends the request again without them, and that server tells e-readers apart by model only.
- **HTTPS.** Elzevir refuses the catalog, the backups, the inventory, the highlights, the reading time, the books sent and the fonts over plain HTTP unless `OPDS_ALLOW_HTTP=true`, which is meant for local tests.
- **Temporary password.** An account created or reset by an administrator must first choose its own password in the web app. Until then, the server refuses the sync key, the catalog, the backups, the inventory and the books sent.
- **Flagged books.** `/opds/recent` only lists flagged books, and from server 1.5.2 only those sent to this e-reader if it was paired with a code. The plugin adds `X-Elzevir-Ack: 1` to its downloads, and the server clears the flag when `POST /device/received` confirms the book. Without that header (KOReader's own OPDS catalog) or on a server without that route, the flag is cleared as soon as the server has sent the file to a client whose `User-Agent` starts with `KOReader/`: a connection lost at the very end then loses the book, which has to be flagged again.
- **Backup format.** A JSON document with `format: 1`, 1 MB at most: see [`SPEC-KO-SIMPLE.md`](SPEC-KO-SIMPLE.md) §2 (French). A change on either side has to be made in both repositories.
- **Inventory format.** See [`SPEC-INVENTAIRE.md`](SPEC-INVENTAIRE.md) §2 (French), also kept in both repositories.
- **Highlights and reading time.** See [`SPEC-1.2.1-NOUVEAUTES.md`](SPEC-1.2.1-NOUVEAUTES.md) §3 and §4 (French) and the server's `docs/COMPANION.md`. The response to the inventory says what the server already has; an older server does not, and the plugin sends nothing.
- **Corrections.** See [`SPEC-METADONNEES.md`](SPEC-METADONNEES.md) §1 (French) and the server's `docs/COMPANION.md`. Same principle: an older server gets nothing.
- **Ratings and reviews.** See [`SPEC-LOT-1.6.0.md`](SPEC-LOT-1.6.0.md) §5 (French) and the server's `docs/COMPANION.md`. All of them are sent at each sync, and the server only keeps what changed. A server that does not take corrections gets nothing; a `404` is ignored.
- **From the site** (1.6.1). See the server's `docs/COMPANION.md`. `GET /device/info` lists what the server can do in `features`; the plugin asks for nothing that is not listed.
- **Fonts.** See [`SPEC-POLICES.md`](SPEC-POLICES.md) (French) and the server's `docs/COMPANION.md`. With an older server, the installed fonts stay as they are.
- **Sent books.** See [`SPEC-IMPORT-LISEUSE.md`](SPEC-IMPORT-LISEUSE.md) §2 (French), also kept in both repositories. One book per request: EPUB, 100 MB at most, or CBZ, 300 MB ([`SPEC-CBZ.md`](SPEC-CBZ.md)). The server refuses a format it does not know with `415`. A reverse proxy in front of Elzevir must accept that size, and leave it time to arrive: Traefik 3 cuts requests after 60 seconds by default.

## Security

- The e-reader's identifier is random and only used to group its data. It is sent to your Elzevir server, never backed up nor restored.
- The plugin [verifies HTTPS certificates](#certificates). KOReader does not: this concerns its own OPDS catalog and the reading progress, sent by its "Progress sync" plugin with a separate key. Avoid public Wi-Fi for these.
- The password, or the access received by pairing, is stored unencrypted in KOReader's `settings/opds.lua`, as when a catalog is added by hand. The access is safer: it does not open the web app, and can be revoked alone.
- Before a restore, the current settings are copied to `settings/elzevir-avant-restauration/` on the e-reader. These copies may contain passwords and are never deleted.

## Development

```sh
cd koreader
luajit tests/annotations_test.lua
luajit tests/auto_test.lua
luajit tests/backup_test.lua
luajit tests/bars_test.lua
luajit tests/cards_test.lua
luajit tests/catalog_test.lua
luajit tests/connect_test.lua
luajit tests/corrections_test.lua
luajit tests/device_test.lua
luajit tests/download_test.lua
luajit tests/fonts_test.lua
luajit tests/gestures_test.lua
luajit tests/home_test.lua
luajit tests/https_test.lua
luajit tests/i18n_test.lua
luajit tests/import_test.lua
luajit tests/inventory_test.lua
luajit tests/library_test.lua
luajit tests/net_test.lua
luajit tests/news_test.lua
luajit tests/notice_test.lua
luajit tests/pair_test.lua
luajit tests/partial_test.lua
luajit tests/place_test.lua
luajit tests/positions_test.lua
luajit tests/presets_test.lua
luajit tests/reading_test.lua
luajit tests/receipt_test.lua
luajit tests/settings_test.lua
luajit tests/site_test.lua
luajit tests/sync_test.lua
luajit tests/text_test.lua
luajit tests/titles_test.lua
luajit tests/update_test.lua
luajit tests/upload_test.lua
luajit tests/wifi_test.lua
```

`luajit` also ships with KOReader.

| Path | Contents |
|---|---|
| `koreader/plugins/elzevir.koplugin/` | the plugin |
| `koreader/tests/` | tests |
| `upstream/simpleui.koplugin/` | submodule: SimpleUI, unmodified |
| `.github/workflows/release.yml` | publishes each new version pushed to `main`, once approved ([procedure](MISE-A-JOUR.md), French) |
| `CHANGELOG.md`, `CHANGELOG.fr.md` | notes of each version, and their French translation |
| `install.sh`, `install.ps1`, `install.bat` | assembly scripts, to be kept in step |
| `VERSIONS.md` | pinned versions, update procedure, validation log (French) |

## Documentation

- [`README.fr.md`](README.fr.md): full guide in French, with KOReader display settings, every feature in detail, known limitations and technical notes.
- [`TRANSLATING.md`](TRANSLATING.md): how to translate the plugin.
- [`MISE-A-JOUR.md`](MISE-A-JOUR.md): publishing a release, and how updates are secured (French).
- [`NOTES.md`](NOTES.md): open issues and KOReader pitfalls (French).
- Specs (French): [setup](SPEC-CONFIG-LISEUSE.md), [Sync action](SPEC-BOUTON-SYNC.md), [simple mode and backups](SPEC-KO-SIMPLE.md), [inventory](SPEC-INVENTAIRE.md), [sending books](SPEC-IMPORT-LISEUSE.md), [e-reader names](SPEC-LISEUSES.md), [updates](SPEC-MAJ-MODULE.md), [automatic sync](SPEC-SYNC-AUTO.md), [confirming received books](SPEC-ACCUSE-RECEPTION.md), [corrected books](SPEC-DOUBLON.md), [comics](SPEC-CBZ.md), [new in 1.2.1](SPEC-1.2.1-NOUVEAUTES.md), [fonts](SPEC-POLICES.md), [status bars](SPEC-BARRES.md), [settings window](SPEC-FENETRE.md), [pairing](SPEC-APPAIRAGE.md), [corrections and identifier](SPEC-METADONNEES.md), [1.6.0 batch](SPEC-LOT-1.6.0.md), [finishing touches after 1.6.1](SPEC-FINITIONS.md).
