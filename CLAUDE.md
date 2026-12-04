# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Flow Reader (`asura_reader`) is a Flutter app: a **personal auto-scroll reader**. The
user keeps their own list of sites, and each opens in an in-app WebView with
local convenience features layered on top — mainly hands-free auto-scroll,
heuristic next/prev-chapter navigation, eye-comfort tinting, and reading stats.
It does not host, scrape, download, or redistribute any content; it only drives
pages the user chose to open. Keep new code consistent with that framing (see
the header doc comments in `lib/app.dart` and `lib/services/reader_js_service.dart`).

Runs on **Android and iOS** (where `flutter_inappwebview` is available). Desktop/web
builds compile but show an "unsupported platform" screen in the reader
(`_webViewSupported` in `reader_page.dart`).

## Commands

```bash
flutter pub get                 # install deps (run after editing pubspec.yaml)
flutter run                     # run on attached device/simulator
flutter analyze                 # lint (flutter_lints via analysis_options.yaml)
flutter test                    # run all tests
flutter test test/widget_test.dart --plain-name 'empty state'   # single test
flutter build apk / ios / ipa   # release builds
```

There is no separate format step beyond `dart format`. CI is not configured.

## Architecture

The app is a thin native shell around a WebView. State is held in `StatefulWidget`s
(no state-management package); persistence is `shared_preferences` only — there is
no database, network layer, or backend.

**Layers / directories under `lib/`:**

- `app.dart` — root `MaterialApp`, owns `ThemeMode` (dark-first, cycles dark→light→system).
- `features/sites/` — the home shelf. `SitesPage` is the entry screen; `SitesRepository`
  persists the site list as JSON strings in `SharedPreferences` (key `manga_sites`),
  including import/export and reorder. `MangaSite` is the model (note `resumeUrl` /
  `lastUrl` for resume-where-you-left-off, and `normalizeUrl`).
- `features/reader/` — `ReaderPage` is the core: a full-screen `InAppWebView` with
  fading floating controls. `ReaderSettings` persists all global prefs (speed, eye
  comfort, toggles, translate languages) in `SharedPreferences`. Per-site URLs live
  in the sites list, **not** here.
- `features/stats/` + `services/stats_service.dart` — local-only reading stats
  (chapters, time, daily streak) in `SharedPreferences`.
- `features/translator/` + iOS native code — see translation note below.
- `services/reader_js_service.dart` — the auto-scroll engine (see below).
- `theme/app_theme.dart` — light/dark themes, bundled Syne + Manrope fonts.

### The auto-scroll engine (most important file)

`ReaderJsService` (`lib/services/reader_js_service.dart`) holds a large JS bootstrap
string injected into every loaded page on `onLoadStop`. This is where the real logic
lives — Dart just calls into it:

- The script exposes a `window.__readerAssist*` API (Start/Stop/SetSpeed, IsAtBottom,
  Go/HasNext/Prev, SetContinuous). Dart drives it via `evaluateJavascript`.
- It calls back to Dart through a JS handler named `ReaderAssistChannel`, sending
  `atBottom` (reached the end, no next chapter) or `advancing` (auto-navigating to the
  next chapter). `ReaderPage._onWebViewCreated` wires these up.
- **Next/Prev detection is heuristic and structural**: it scans the page's own
  anchors/buttons for `rel=next/prev`, multilingual keywords, and arrow symbols. It
  does not extract or modify page content.
- The scroll loop is `requestAnimationFrame`-based with time-based velocity, a
  sub-pixel accumulator, and eased speed ramps. Speed is in "user units" (1–25).

When changing scroll/navigation behavior, you are almost always editing the JS string,
not Dart. Keep the JS injectable-anywhere and defensive (it runs against arbitrary
third-party pages).

### Reader lifecycle details

- Resume: `ReaderPage` reports every navigation via `onUrlChanged` → `SitesRepository.updateLastUrl`,
  so reopening a site resumes at `lastUrl`.
- `_resumeOnLoad` keeps auto-read playing across chapter navigations (continuous reading).
- `WakelockPlus` keeps the screen awake only while auto-scrolling.
- App-lifecycle changes flush reading time and stop scrolling (`didChangeAppLifecycleState`).

### Translation (currently disabled)

The translate feature is gated off behind `_translationEnabled = false` in
`reader_page.dart`. When enabled it is **iOS-only** and fully on-device: a screenshot is
sent over the `mangaflow/translator` `MethodChannel` to native Swift
(`ios/Runner/AppDelegate.swift`), which runs **Vision** OCR + **Apple Intelligence
(FoundationModels, iOS 26+)** translation and returns pixel-positioned blocks rendered
by `TranslationOverlay`. There is a separate ML Kit language list constant in Dart; the
active path is the Apple-native one. Leave this code intact unless asked to remove it.

## Conventions

- All persistence goes through `SharedPreferences`. Keys are defined as `static const`
  on the relevant service/settings class — reuse those, don't hardcode strings.
- Doc comments lead with the privacy/"no scraping" framing where relevant; preserve it.
- Bundled fonts (Syne, Manrope) make rendering fully offline — declared in `pubspec.yaml`.
