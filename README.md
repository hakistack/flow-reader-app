# Flow Reader

A **personal auto-scroll reader** built with Flutter. Keep your own list of sites,
open each one in an in-app WebView, and read hands-free.

Flow Reader does not host, scrape, download, or redistribute any content — it only
drives the pages you choose to open, adding local convenience features on top.

## Features

- **Auto-scroll** — smooth, adjustable speed (1–25) with eased ramps.
- **Continuous reading** — detects next/previous chapter links and keeps going.
- **Resume where you left off** — remembers the last URL for each site.
- **Eye comfort** — tinting for long reading sessions.
- **Reading stats** — chapters, time read, and daily streak (stored locally).
- **Site shelf** — add, reorder, import and export your sites.
- **Dark / light / system theme**, with bundled fonts (works fully offline).

All data stays on your device (`shared_preferences`). No account, no backend.

## Platforms

Android and iOS. Desktop and web builds compile but the reader shows an
"unsupported platform" screen (the WebView isn't available there).

## Getting started

```bash
flutter pub get
flutter run
```

## Install without a store

- **Android:** `flutter build apk --release` and install the APK from
  `build/app/outputs/flutter-apk/`.
- **iOS:** run from Xcode with a free Apple ID (re-sign every 7 days), or use
  AltStore / SideStore to refresh automatically.

## Development

```bash
flutter analyze   # lint
flutter test      # tests
dart format .     # format
```

The auto-scroll and chapter-navigation logic lives in the injected JavaScript in
`lib/services/reader_js_service.dart`.
