import 'package:flutter/material.dart';

import 'features/reader/reader_settings.dart';
import 'features/sites/sites_page.dart';
import 'theme/app_theme.dart';

/// Root widget for Flow Reader.
///
/// A personal-use auto-scroll reader: the user keeps their own list of sites
/// and opens each one in a WebView with local convenience features (mainly
/// auto-scroll) layered on top. It does not host, scrape, download, or
/// redistribute any content, and it is not affiliated with any site the user
/// chooses to open.
class FlowReaderApp extends StatefulWidget {
  const FlowReaderApp({super.key});

  @override
  State<FlowReaderApp> createState() => _FlowReaderAppState();
}

class _FlowReaderAppState extends State<FlowReaderApp> {
  // Dark-first until persisted settings load.
  ThemeMode _themeMode = ThemeMode.dark;
  ReaderSettings? _settings;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await ReaderSettings.load();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _themeMode = settings.themeMode;
    });
  }

  /// Cycles dark → light → system → dark and persists the choice.
  void _cycleThemeMode() {
    const order = [ThemeMode.dark, ThemeMode.light, ThemeMode.system];
    final next = order[(order.indexOf(_themeMode) + 1) % order.length];
    setState(() => _themeMode = next);
    _settings?.setThemeMode(next);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flow Reader',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: _themeMode,
      home: SitesPage(
        themeMode: _themeMode,
        onCycleThemeMode: _cycleThemeMode,
      ),
    );
  }
}
