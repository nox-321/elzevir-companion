# Changelog

The section of a version becomes the notes of its GitHub release, and the plugin shows the beginning of it before updating: keep it short, in plain text. Translate the section in [`CHANGELOG.fr.md`](CHANGELOG.fr.md), which the plugin shows when it is in French.

## 1.6.3

Security update. Elzevir now checks the certificate of your server before sending anything to it.

Sync right after updating. If it says the certificate cannot be verified, check the date of the e-reader. With a self-signed certificate, turn on "Accept an unverified certificate" in Elzevir settings → E-reader and account.

The catalog opened by KOReader and reading progress sync are not affected by this check.

## 1.6.2

The notes of a new version are now shown in French when KOReader is in French.

Nothing else changes on the e-reader. With the Elzevir server 1.6.2, the site can be installed on a phone, and a new library gets a "Getting started" guide.

## 1.6.1

"Elzevir library", in the Elzevir menu and settings, shows all your books without leaving the e-reader: covers, search, series, shelves, sort. "Receive now" flags a book and syncs. Books already here open from there.

Highlights and notes added, changed or deleted on the site reach KOReader. They are applied when the book is opened, or while it is open and you are not using the screen. If both sides changed, the version of the e-reader is kept. The highlights of the book are copied first.

Your shelves become KOReader collections, with the books that are on the e-reader. Your own collections are never touched.

A book marked as read or rated on the site is marked here too, unless you changed it here since.

Reading on the site, then on the e-reader, brings you back to the same passage: the plugin looks for its text in the book. If it is not found, the page does not move and you choose.

Highlights, shelves and read books can each be turned off on the Sync page.

When you correct a book's details on the e-reader ("Book information": title, authors, series, volume, language, summary), the next sync sends the change to Elzevir. The site shows the current value and yours, and you accept or ignore each one. Nothing is replaced without your consent, on the site or on the e-reader.

Corrections you made before this version are suggested too, at the first sync.

To send nothing, turn off "Send my corrections" on the Sync page.

The rating and review you give a book in KOReader ("Book status") are sent at each sync, and stay private to your account. Clearing them on the e-reader never erases what you typed on the site.

Choose the gesture that hides the reading bars in the Elzevir settings, "Reading" page: a corner, an edge or two fingers. If the gesture already does something, you are asked first, and it gets its action back when you choose another one.

"Items shown" only lists what is on the bar. "Add an item" shows the rest.

"Send books to the server" shows titles and authors instead of file names, and has "Check all".

All this needs Elzevir server 1.6.1. With an older one, everything else works as before.

## 1.5.2

When a new version is out, you now see it without opening the settings: "Update to vX.Y.Z" comes first in the Elzevir menu, with a "!" badge. The badge is also on the Elzevir tab of simple mode, and on the Elzevir button of SimpleUI. A black banner says the same at the top of the settings. Each leads to the Update page: nothing is installed without your consent.

The option is now called "Check automatically" (Update page), and stays on by default. Turned off, the plugin neither looks for new versions nor announces them.

A sync that fails before the check no longer uses up the one check of the day.

"Add to the home screen" no longer puts the Elzevir button out of sight when SimpleUI's first page is full: it goes to a page with room, or to a new one, and the message says which.

Once the e-reader is set up, the plugin offers to sync and to add the button to the home screen. The sync summary lists the titles received and leaves out what is zero. The pairing page has an "Enter the address" button, and many texts are plainer.

With Elzevir server 1.5.2 and several e-readers paired with a code, you choose in the web app which ones receive a book, and each only downloads its own. Nothing to set on the e-reader. An e-reader set up with a password only receives books sent to all: pair it to choose it.

The settings backup now includes SimpleUI's update check, and the launcher of its next version.

## 1.5.1

New Elzevir icon, in the menu and in the settings window: three books and an "e". The two arrows now only mean "sync".

With SimpleUI, a button on the home screen can open the Elzevir settings: E-reader and account, "Add to the home screen". It takes a free place in your quick actions, or a new row at the bottom of the first page. The rest of your home screen does not change.

"Elzevir settings" is also a new action for KOReader's gestures, with or without SimpleUI.

Icons in the settings window are now displayed properly in night mode.

## 1.5.0

All of Elzevir's settings are now in one full-screen window. KOReader's menu keeps three entries: "Sync now", "Send books to the server" and "Elzevir settings…". Your settings, gestures and backups are kept.

Pair the e-reader with a code: it shows six characters, you type them in the Elzevir web app, and it gets an access of its own, which you can revoke. No password to type, and your other e-readers are not affected. This needs Elzevir server 1.5.0; address and password still work.

"Sync now" shows its progress, then a summary: books received and left, unknown to Elzevir, fonts. A history keeps the last 20 syncs, and the settings home page points out a failed one.

Status bars have a live preview and presets: "Minimal", "Full" and "My settings". A preset leaves margins, text size and gestures alone.

New versions are announced in the settings, with one check a day at most, never turning Wi-Fi on. Nothing is installed without your consent, and your settings are backed up first. Both can be turned off.

Also new: choice of the book folder, connection test, list of received and refused fonts, log viewer that hides passwords and keys, and the server's version. The list of backups shows the names and pins given in the web app.

On PocketBook, an action that needs Wi-Fi no longer opens the system's list of networks: saved networks are tried silently, for 30 seconds at most. If none answers, a message says so and lets you choose a network yourself.

Automatic sync tries refused credentials once a day at most, so that your network is not blocked. If the server does not answer, "Sync now" says so at once.

## 1.4.3

Settings backups now include the automatic sync options: at startup, at shutdown, and how often. A restore applies them right away. Backups made before this version leave your current options as they are.

## 1.4.2

Read with your own fonts: upload them in Elzevir, Settings, E-reader, "Fonts", and the plugin installs them in KOReader after the books, at each sync. TrueType (.ttf) and OpenType (.otf), 10 MB each.

They can be used without restarting: open a book and pick one in the font menu. A font deleted from Elzevir is removed from the e-reader too, and books that used it go back to your default font. "Sync now" then offers to restart KOReader; automatic sync never shows anything.

Each font is first tried in a separate process, so that a damaged one cannot freeze KOReader. Only the fonts/elzevir folder is touched, never your other fonts nor a file you replaced there yourself.

To turn it off: Elzevir menu, Sync, "Sync fonts". This needs Elzevir server 1.4.2.

New status bars while reading, one at the top and one at the bottom, both off by default. Choose what each shows (title, chapter, author, time, Wi-Fi, battery, page, progress, pages or time left), on the left, in the center or on the right, with the margin and text size you like. Tap the top bar for the menu, the bottom bar for the reading settings or the next page, as you choose; long-press the bottom bar to skim through the book.

They replace the former top bar: if you used it, you keep the title and time. KOReader's own bars are only hidden, and come back unchanged with "Back to KOReader's bars".

Settings backups now include the status bars and the "Sync fonts" choice.

The plugin now has the same version number as the server: there is no 1.3 or 1.4.0.

## 1.2.1

A book corrected in Elzevir and flagged again now replaces the file already on the e-reader instead of adding a second one. The file keeps its name, so reading progress, annotations and book information are kept. This applies to "Sync now" and to automatic sync.

Another book is never overwritten: the plugin compares the contents first, and saves the book as "Title (2)" if the name is taken. Before this version, two books with the same author and title overwrote each other.

Books downloaded before this version are recognized with an up-to-date Elzevir server. Duplicates already there are not deleted. "Sync now" no longer replaces the book you are reading: it tells you to close it first.

"Update Elzevir", "Sync now", backups, inventory and setup no longer stop without a word when Wi-Fi is already connecting or fails to connect: a message says so, even with WifiIndicator. Automatic sync still never shows anything.

A CBZ whose download was interrupted (Wi-Fi lost, canceled, e-reader asleep) resumes where it stopped at the next sync, automatic or not, instead of starting over. If the book was corrected in the meantime, it starts from the beginning. It only appears in the library once complete and checked. This needs an up-to-date Elzevir server.

New in Elzevir, off by default: when you finish a book in a series, the next volume is flagged for the e-reader, and arrives at the next sync. Turn it on in the web app, Settings, "Next volume, automatically".

Your highlights and notes now appear in Elzevir, on the new "Highlights" page, with search and export. They are sent at each sync, for books Elzevir has. Deleting one on the e-reader deletes it in Elzevir; removing the book does not.

Your reading time appears too, on the "Statistics" page: time read, reading calendar, time per book. It comes from KOReader's reading statistics; if they are disabled, nothing is sent.

Both are visible to you only, and nothing is changed on the e-reader. This needs an up-to-date Elzevir server.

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
