<p align="center"><img src="docs/icon.svg" alt="Elzevir" width="128" height="128"></p>

# Elzevir companion

The [KOReader](https://koreader.rocks) plugin for [Elzevir](https://github.com/nox-321/elzevir-server), a self-hosted library of EPUB books and CBZ comics. Set it up once, and your e-reader gets its books and keeps its reading progress in sync.

| Home screen, with the Elzevir button | Elzevir settings | Pairing with a code |
|---|---|---|
| ![SimpleUI home screen with an Elzevir button](captures/home.png) | ![Home page of the Elzevir settings](captures/menu.png) | ![The code to type in the web app](captures/pairing.png) |

| Your library on the e-reader | Status bars while reading | Status bar presets |
|---|---|---|
| ![All the books of the account, those already here marked](captures/library.png) | ![Page with a status bar at the top and another at the bottom](captures/reading.png) | ![Minimal, Full and My settings, each with a preview](captures/presets.png) |

## What it does

- **One settings window**: everything is set there, with or without SimpleUI. Open it from the menu, with a gesture, or with a button on the SimpleUI home screen.
- **Set up with a code**: type the code shown by the e-reader in the Elzevir web app; the catalog and progress sync are configured for you. Address and password also work.
- **Certificate check**: the plugin verifies your server's HTTPS certificate before sending anything to it. KOReader's own catalog and progress sync do not.
- **Sync**: downloads the books you flagged in Elzevir, then shows a summary.
- **Your library on the e-reader**: browse and search all your Elzevir books, with covers, and receive one at once.
- **Pick up where you left off**: from the web reader to the e-reader and back, at the same passage.
- **Shelves**: they become KOReader collections.
- **Automatic sync**: at startup, at wake-up or every few hours, without a window. Off by default. On PocketBook it turns Wi-Fi on, then off again.
- **Silent Wi-Fi** (PocketBook): saved networks are tried without opening the system's list of networks.
- **Send books**: uploads the EPUBs and CBZ comics you pick from the e-reader to Elzevir, listed by title and author.
- **Inventory**: shows in Elzevir which books are on the e-reader.
- **Highlights and reading time**: shows in Elzevir the passages you highlight, your notes, and how much you read. Those you add on the site come to KOReader.
- **Your corrections**: a title, an author or a series changed on the e-reader is suggested on the Elzevir site, where you accept or ignore it.
- **Ratings and reviews**: those you give a book in KOReader show up in Elzevir, for you only, and the other way round.
- **Fonts**: installs the fonts you uploaded to Elzevir, ready to pick in the font menu.
- **Settings backup**: saves and restores your KOReader settings, never your passwords.
- **Status bars**: one at the top and one at the bottom of the page. Choose the items (title, chapter, time, battery, page, progress…), their position, the margin and the size. Tap a bar to open KOReader's menus, or the bottom one to turn the page, and choose a gesture to hide them. Presets and live preview. Off by default.
- **Simple mode**: shorter menus, the same in the library and while reading. Optional.
- **Updates**: announces new versions with a "!" badge, installs them when you ask, and can go back.
- **Troubleshooting**: connection test, sync history, log viewer.

In English and French.

## Requirements

- An Elzevir server reachable over HTTPS, with a valid certificate. With a self-signed one, turn on **Accept an unverified certificate** in Elzevir settings → **E-reader and account**.
- KOReader v2026.07.1. The plugin is developed for a Vivlio InkPad 4 (PocketBook), and is tested on that e-reader and on the emulator.
- **[SimpleUI](https://github.com/doctorhetfield-cmd/simpleui.koplugin) strongly recommended**: it provides the home screen shown above, where Elzevir can add a button and a Sync tab. The plugin also works without it.
- [WifiIndicator](https://github.com/asxelot/wifiindicator.koplugin) recommended: it replaces KOReader's Wi-Fi connection popups with a small icon. Its non-blocking connection targets Kobo and Kindle.

## Installation

1. Download `elzevir-koplugin-X.Y.Z.zip` from the [latest release](https://github.com/nox-321/elzevir-companion/releases/latest) and unzip it.
2. Over USB, copy the `elzevir.koplugin` folder into KOReader's `plugins` folder: `applications/koreader/plugins/` on PocketBook and Vivlio, `.adds/koreader/plugins/` on Kobo.
3. Restart KOReader, then open Tools → **Elzevir** → **Elzevir settings…** → **Pair with a code**.
4. In the Elzevir web app, open Settings → E-reader → **Pair an e-reader** and type the code.

Pairing needs Elzevir server 1.5.0. With an older one, choose **Address and password** instead: it replaces the account's sync key, so any other e-reader on that account has to be set up again.

## More

[Technical guide](docs/GUIDE.md) · [Guide in French](docs/README.fr.md) · [Translating](docs/TRANSLATING.md) · [Changelog](CHANGELOG.md) ([in French](CHANGELOG.fr.md))

## License

[AGPL-3.0](LICENSE). KOReader (AGPL-3.0) and SimpleUI (GPL-3.0) keep their own licenses.
