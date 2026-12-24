# Changelog

The section of a version becomes the notes of its GitHub release, and the plugin shows the beginning of it before updating: keep it short, in plain text.

## 1.1.1

Books are no longer lost when the connection drops at the very end of a download: the e-reader now tells Elzevir which books arrived, and only those are unflagged. This applies to "Sync now" and to automatic sync. If that message is lost, it is sent again before the next sync, without downloading the book twice.

It needs an up-to-date Elzevir server; with an older one, books are unflagged as before. The "Books to flag again" list is gone, as it is no longer needed.

## 1.1.0

Automatic sync, off by default: when turning on, when turning off, or every few hours. On PocketBook it turns Wi-Fi on by itself, then off again, and never shows anything. Set it up in Sync, "Configure sync". When turning off, only the inventory is sent, and only if Wi-Fi is already on; books are downloaded at the next wake-up.

The Elzevir menu now has two submenus: Sync and Settings backup.

Turning Wi-Fi on without a window relies on an undocumented PocketBook command and has not been tested on the Vivlio yet.

## 1.0.1

Sending missing books: the "Send" and "Always ignore" buttons could stay invisible on e-ink screens, most often when the list was opened while reading. They now always appear, and their count follows the selection.

## 1.0.0

First public release: setup, book sync, reading progress, inventory, sending missing books, top bar, simple mode, settings backup, and updates from the plugin's own menu.
