# Changelog

The section of a version becomes the notes of its GitHub release, and the plugin shows the beginning of it before updating: keep it short, in plain text.

## 1.2.0

CBZ comics, 300 MB at most: "Send missing books" and the inventory now include them, next to EPUBs. Sync downloads them, however long it takes, and progress sync uses their page numbers. A CBR (RAR archive) has to be converted to CBZ first.

Comics show their title, authors, series and volume in the KOReader and SimpleUI libraries instead of the file name. The plugin reads them from the comic itself and fills in KOReader's "Book information"; the file is not changed, and neither is anything you edited there yourself. Comics already in the sync folder are done once, shortly after the update.

This needs an Elzevir server with CBZ support. An older one refuses them, and the plugin says so; EPUBs are sent as before.

Automatic sync no longer cuts a large book after 15 minutes: it finishes the current one, within an hour, and leaves the others for the next sync.

Books are no longer lost when the connection drops at the very end of a download: the e-reader now tells Elzevir which books arrived, and only those are unflagged. This applies to "Sync now" and to automatic sync. If that message is lost, it is sent again before the next sync, without downloading the book twice. With an older server, books are unflagged as before. The "Books to flag again" list is gone, as it is no longer needed.

(Version 1.1.1 was never released: its changes are included here.)

## 1.1.0

Automatic sync, off by default: when turning on, when turning off, or every few hours. On PocketBook it turns Wi-Fi on by itself, then off again, and never shows anything. Set it up in Sync, "Configure sync". When turning off, only the inventory is sent, and only if Wi-Fi is already on; books are downloaded at the next wake-up.

The Elzevir menu now has two submenus: Sync and Settings backup.

Turning Wi-Fi on without a window relies on an undocumented PocketBook command and has not been tested on the Vivlio yet.

## 1.0.1

Sending missing books: the "Send" and "Always ignore" buttons could stay invisible on e-ink screens, most often when the list was opened while reading. They now always appear, and their count follows the selection.

## 1.0.0

First public release: setup, book sync, reading progress, inventory, sending missing books, top bar, simple mode, settings backup, and updates from the plugin's own menu.
