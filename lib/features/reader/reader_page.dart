import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../services/reader_js_service.dart';
import '../../services/stats_service.dart';
import '../sites/manga_site.dart';
import '../translator/translation_overlay.dart';
import '../translator/translator_service.dart';
import 'reader_controls.dart';
import 'reader_settings.dart';

enum _ReaderMenuAction {
  eyeComfort,
  readerTweaks,
  optimizeSpeed,
  translateLanguages,
  edgeTaps,
  changeUrl,
  reload,
  backToSites,
}

/// Supported translation languages (BCP-47 code, display name). ML Kit
/// on-device translation supports these among others.
const List<(String, String)> kTranslateLanguages = [
  ('ko', 'Korean'),
  ('ja', 'Japanese'),
  ('zh', 'Chinese'),
  ('en', 'English'),
  ('es', 'Spanish'),
  ('fr', 'French'),
  ('de', 'German'),
  ('pt', 'Portuguese'),
  ('ru', 'Russian'),
  ('id', 'Indonesian'),
  ('vi', 'Vietnamese'),
];

String _languageLabel(String code) {
  for (final entry in kTranslateLanguages) {
    if (entry.$1 == code) return entry.$2;
  }
  return code.toUpperCase();
}

/// Full-screen reader: a WebView showing the chosen URL with floating
/// auto-scroll controls and an on-device translation overlay.
class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.initialUrl,
    required this.settings,
    this.onUrlChanged,
    this.incognito = false,
    this.tweaks = const ReaderTweaks(),
    this.onTweaksChanged,
  });

  /// URL to load on open (a site's resume position, or its home URL).
  final String initialUrl;
  final ReaderSettings settings;

  /// Called whenever the page navigates, so the caller can remember the
  /// user's position within the site.
  final ValueChanged<String>? onUrlChanged;

  /// Incognito: uses a private WebView session and records no reading stats.
  final bool incognito;

  /// Per-site declutter/scaling tweaks to apply to the page.
  final ReaderTweaks tweaks;

  /// Called when the user changes the tweaks, so the caller can persist them.
  final ValueChanged<ReaderTweaks>? onTweaksChanged;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> with WidgetsBindingObserver {
  /// flutter_inappwebview + ML Kit ship for Android and iOS. Desktop falls
  /// back to an informational screen so the app still builds everywhere.
  static bool get _webViewSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Master switch for the translation feature. Disabled for now — the
  /// Apple-native implementation (Vision OCR + Apple Intelligence) stays in
  /// the codebase, ready to re-enable by flipping this to true.
  static const bool _translationEnabled = false;

  /// Translation uses Apple's native frameworks (Vision + Apple Intelligence),
  /// so it is iOS-only — and gated by [_translationEnabled].
  static bool get _translationSupported =>
      _translationEnabled &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS;

  InAppWebViewController? _controller;
  ReaderJsService? _js;
  final TranslatorService _translator = TranslatorService();
  StatsService? _stats;
  late DateTime _sessionStart;
  String? _lastCountedUrl;

  /// How long the controls stay on screen after the last interaction before
  /// fading out so they don't cover the page while reading.
  static const Duration _hideDelay = Duration(seconds: 4);

  bool _isPlaying = false;
  bool _pageReady = false;

  /// Set once per reader session so the first-run speed calibration is only
  /// attempted on a single page load, not on every navigation.
  bool _calibrationChecked = false;
  bool _controlsVisible = true;
  bool _hasNext = false;
  bool _hasPrev = false;
  bool _resumeOnLoad = false;
  bool _translating = false;
  TranslatorResult? _translation;
  Timer? _hideTimer;
  late double _speed;
  late bool _compact;
  late bool _continuous;
  late bool _edgeTaps;
  late double _dim;
  late double _warmth;
  late ReaderTweaks _tweaks;
  late String _currentUrl;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
    _sessionStart = DateTime.now();
    _scheduleHide();
    _speed = widget.settings.speed;
    _compact = widget.settings.compactControls;
    _continuous = widget.settings.continuousReading;
    _edgeTaps = widget.settings.edgeTapNavigation;
    _dim = widget.settings.dimLevel;
    _warmth = widget.settings.warmth;
    _tweaks = widget.tweaks;
    WidgetsBinding.instance.addObserver(this);
    // Incognito reading leaves no traces: skip all stats tracking.
    if (!widget.incognito) {
      StatsService.load().then((stats) {
        _stats = stats;
        stats.touchStreak(DateTime.now());
      });
    }
  }

  void _onWebViewCreated(InAppWebViewController controller) {
    _controller = controller;
    _js = ReaderJsService(controller);
    controller.addJavaScriptHandler(
      handlerName: ReaderJsService.channelName,
      callback: (args) {
        final msg = args.isNotEmpty ? args.first.toString() : '';
        if (msg == ReaderJsService.atBottomMessage) {
          _onReachedBottom();
        } else if (msg == ReaderJsService.advancingMessage) {
          _onAdvancing();
        }
      },
    );
  }

  /// Remembers the current URL and reports it so the site can resume here.
  void _recordUrl(String? url) {
    if (url == null || url.isEmpty || url == 'about:blank') {
      return;
    }
    _currentUrl = url;
    widget.onUrlChanged?.call(url);
    // Count each distinct chapter URL we land on as one chapter read.
    if (url != _lastCountedUrl) {
      _lastCountedUrl = url;
      _stats?.recordChapter();
    }
  }

  /// Adds the elapsed reading time since the last flush to the stats.
  void _flushReadingTime() {
    final now = DateTime.now();
    _stats?.addSeconds(now.difference(_sessionStart).inSeconds);
    _sessionStart = now;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _flushReadingTime();
      if (_isPlaying) _stopAutoRead();
    } else {
      _sessionStart = DateTime.now();
    }
  }

  @override
  void dispose() {
    _flushReadingTime();
    _hideTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (_isPlaying) {
      _js?.stop();
    }
    WakelockPlus.disable();
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideDelay, () {
      if (mounted) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _showControls() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleHide();
  }

  Future<void> _startAutoRead() async {
    if (_js == null) return;
    await _js!.start(_speed);
    await WakelockPlus.enable();
    if (mounted) {
      setState(() => _isPlaying = true);
    }
  }

  Future<void> _stopAutoRead() async {
    if (_js != null) {
      await _js!.stop();
    }
    await WakelockPlus.disable();
    if (mounted && _isPlaying) {
      setState(() => _isPlaying = false);
    }
  }

  void _onReachedBottom() {
    WakelockPlus.disable();
    if (mounted && _isPlaying) {
      setState(() => _isPlaying = false);
    }
  }

  void _onAdvancing() {
    // Navigating to the next chapter — keep playing and resume on load.
    _resumeOnLoad = true;
  }

  Future<void> _refreshNav() async {
    final hasNext = await _js?.hasNext() ?? false;
    final hasPrev = await _js?.hasPrev() ?? false;
    if (mounted) {
      setState(() {
        _hasNext = hasNext;
        _hasPrev = hasPrev;
      });
    }
  }

  void _goNext() {
    _showControls();
    if (_isPlaying) _resumeOnLoad = true;
    _js?.goNext();
  }

  void _goPrev() {
    _showControls();
    if (_isPlaying) _resumeOnLoad = true;
    _js?.goPrev();
  }

  Future<void> _toggleContinuous() async {
    _showControls();
    final next = !_continuous;
    setState(() => _continuous = next);
    await widget.settings.setContinuousReading(next);
    await _js?.setContinuous(next);
  }

  void _togglePlayPause() {
    _showControls();
    if (!_pageReady) return;
    if (_isPlaying) {
      _stopAutoRead();
    } else {
      _startAutoRead();
    }
  }

  Future<void> _onSpeedChanged(double value) async {
    _showControls();
    setState(() => _speed = value);
    await widget.settings.setSpeed(value);
    if (_isPlaying) {
      await _js?.setSpeed(value);
    }
  }

  Future<void> _toggleCompact() async {
    _showControls();
    final next = !_compact;
    setState(() => _compact = next);
    await widget.settings.setCompactControls(next);
  }

  // --- Speed calibration --------------------------------------------------

  /// On the first loaded page of a session, if the device hasn't been
  /// calibrated yet, measure the display refresh rate and offer a recommended
  /// speed. Runs at most once per session and never while auto-read is active.
  Future<void> _maybeCalibrateSpeed() async {
    if (_calibrationChecked ||
        widget.settings.calibrated ||
        _isPlaying ||
        !mounted) {
      return;
    }
    await _runCalibration(forced: false);
  }

  /// Measures the refresh rate and, on success, prompts the user to optimize
  /// their scroll speed for it. [forced] is true when re-run from the menu, so
  /// it bypasses the already-calibrated guard.
  Future<void> _runCalibration({required bool forced}) async {
    final hz = await _js?.measureRefreshHz();
    if (hz == null) {
      // Probe failed (mid-navigation, etc.). Leave _calibrationChecked unset so
      // a later page load can retry; surface it only on an explicit re-run.
      if (forced) _snack('Could not measure the display — try again');
      return;
    }
    _calibrationChecked = true;
    await widget.settings.setRefreshHz(hz);
    if (mounted) setState(() {}); // refresh the slider's smooth-ceiling marker.
    await _showCalibrationDialog(hz);
    await widget.settings.setCalibrated(true);
  }

  Future<void> _showCalibrationDialog(double hz) async {
    if (!mounted) return;
    final recommended = ReaderSettings.recommendedSpeedFor(hz);
    final ceiling = ReaderSettings.smoothCeilingFor(hz);
    final useRecommended = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Optimize scroll speed'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Detected a ${hz.round()} Hz display.'),
            const SizedBox(height: 12),
            Text(
              'At this refresh rate, auto-read stays smooth up to about speed '
              '${formatSpeed(ceiling)}. Higher speeds still work — they just '
              'scroll in bigger steps.',
            ),
            const SizedBox(height: 12),
            Text(
              'Recommended starting speed: ${formatSpeed(recommended)}',
              style: Theme.of(dialogContext).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'You can always adjust it with the slider.',
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep current'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Use recommended'),
          ),
        ],
      ),
    );
    if (useRecommended == true) {
      await _onSpeedChanged(recommended);
      _snack('Speed set to ${formatSpeed(recommended)} for ${hz.round()} Hz');
    }
  }

  // --- Translation --------------------------------------------------------

  void _clearTranslation() {
    if (_translation != null && mounted) {
      setState(() => _translation = null);
    }
  }

  Future<void> _translate() async {
    _showControls();
    final controller = _controller;
    if (controller == null || _translating) return;
    await _stopAutoRead();
    setState(() {
      _translating = true;
      _translation = null;
    });
    try {
      final Uint8List? shot = await controller.takeScreenshot();
      if (shot == null) {
        _snack('Could not capture the page');
      } else {
        final result = await _translator.translateImage(
          pngBytes: shot,
          sourceCode: widget.settings.translateSource,
          targetCode: widget.settings.translateTarget,
        );
        if (mounted) setState(() => _translation = result);
        if (!result.translationAvailable) {
          _snack('Apple Intelligence unavailable — showing recognized text');
        } else if (result.blocks.isEmpty) {
          _snack('No text detected in this view');
        }
      }
    } catch (_) {
      _snack('Translation failed — the language model may still be downloading');
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showTranslateLanguages() async {
    var source = widget.settings.translateSource;
    var target = widget.settings.translateTarget;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Translation languages'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: source,
                decoration: const InputDecoration(labelText: 'From'),
                items: [
                  for (final l in kTranslateLanguages)
                    DropdownMenuItem(value: l.$1, child: Text(l.$2)),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => source = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: target,
                decoration: const InputDecoration(labelText: 'To'),
                items: [
                  for (final l in kTranslateLanguages)
                    DropdownMenuItem(value: l.$1, child: Text(l.$2)),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => target = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                widget.settings.setTranslateSource(source);
                widget.settings.setTranslateTarget(target);
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  // --- Navigation helpers -------------------------------------------------

  Future<void> _loadUrl(String rawUrl) async {
    final url = MangaSite.normalizeUrl(rawUrl);
    if (url.isEmpty) return;
    await _stopAutoRead();
    setState(() => _currentUrl = url);
    await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  Future<void> _showChangeUrlDialog() async {
    final controller = TextEditingController(text: _currentUrl);
    final newUrl = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Change URL'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          autocorrect: false,
          textInputAction: TextInputAction.go,
          decoration: const InputDecoration(
            labelText: 'URL',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.link),
          ),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Go'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newUrl != null) {
      await _loadUrl(newUrl);
    }
  }

  Future<void> _showEyeComfortSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            void update(VoidCallback apply) {
              setSheetState(apply);
              setState(() {});
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.nightlight_round),
                      const SizedBox(width: 10),
                      Text('Eye comfort',
                          style: Theme.of(context).textTheme.titleLarge),
                      const Spacer(),
                      TextButton(
                        onPressed: () => update(() {
                          _dim = 0;
                          _warmth = 0;
                          widget.settings.setDimLevel(0);
                          widget.settings.setWarmth(0);
                        }),
                        child: const Text('Off'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('Dim', style: Theme.of(context).textTheme.labelLarge),
                  Slider(
                    min: 0,
                    max: ReaderSettings.maxDim,
                    value: _dim,
                    onChanged: (v) => update(() {
                      _dim = v;
                      widget.settings.setDimLevel(v);
                    }),
                  ),
                  Text('Warmth',
                      style: Theme.of(context).textTheme.labelLarge),
                  Slider(
                    min: 0,
                    max: ReaderSettings.maxWarmth,
                    value: _warmth,
                    onChanged: (v) => update(() {
                      _warmth = v;
                      widget.settings.setWarmth(v);
                    }),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _applyTweaks() {
    return _js?.applyTweaks(
          fitToScreen: _tweaks.fitToScreen,
          hideHeader: _tweaks.hideHeader,
          hideFooter: _tweaks.hideFooter,
          customCss: _tweaks.customCss,
          autoHideSelectors: _tweaks.autoHideSelectors,
        ) ??
        Future.value();
  }

  Future<void> _updateTweaks(ReaderTweaks tweaks) async {
    setState(() => _tweaks = tweaks);
    widget.onTweaksChanged?.call(tweaks);
    await _applyTweaks();
  }

  Future<void> _showReaderTweaksSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => _ReaderTweaksSheet(
        initialTweaks: _tweaks,
        onChanged: _updateTweaks,
        onDetect: () async => await _js?.detectHideRules() ?? const [],
      ),
    );
  }

  Future<void> _onMenuSelected(_ReaderMenuAction action) async {
    switch (action) {
      case _ReaderMenuAction.eyeComfort:
        await _showEyeComfortSheet();
      case _ReaderMenuAction.readerTweaks:
        await _showReaderTweaksSheet();
      case _ReaderMenuAction.optimizeSpeed:
        await _stopAutoRead();
        await _runCalibration(forced: true);
      case _ReaderMenuAction.translateLanguages:
        await _showTranslateLanguages();
      case _ReaderMenuAction.edgeTaps:
        final next = !_edgeTaps;
        setState(() => _edgeTaps = next);
        await widget.settings.setEdgeTapNavigation(next);
        _snack(next ? 'Edge tap navigation: On' : 'Edge tap navigation: Off');
      case _ReaderMenuAction.changeUrl:
        await _showChangeUrlDialog();
      case _ReaderMenuAction.reload:
        await _stopAutoRead();
        await _controller?.reload();
      case _ReaderMenuAction.backToSites:
        if (mounted) {
          Navigator.of(context).maybePop();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _webViewSupported ? _buildReader() : _buildUnsupported(context),
    );
  }

  Widget _buildReader() {
    return Listener(
      onPointerDown: (_) => _showControls(),
      child: Stack(
        children: [
          Positioned.fill(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
              initialSettings: InAppWebViewSettings(
                transparentBackground: false,
                mediaPlaybackRequiresUserGesture: false,
                useHybridComposition: true,
                supportZoom: true,
                incognito: widget.incognito,
              ),
              onWebViewCreated: _onWebViewCreated,
              onLoadStart: (controller, url) {
                if (mounted) setState(() => _pageReady = false);
                _clearTranslation();
                if (!_resumeOnLoad) _stopAutoRead();
              },
              onLoadStop: (controller, url) async {
                await _js?.install();
                await _js?.setContinuous(_continuous);
                await _applyTweaks();
                _recordUrl(url?.toString());
                if (mounted) setState(() => _pageReady = true);
                await _refreshNav();
                if (_resumeOnLoad) {
                  _resumeOnLoad = false;
                  await _startAutoRead();
                }
                await _maybeCalibrateSpeed();
              },
              onUpdateVisitedHistory: (controller, url, isReload) {
                _recordUrl(url?.toString());
              },
              onScrollChanged: (controller, x, y) {
                if (_translation != null) _clearTranslation();
              },
            ),
          ),
          // Eye-comfort tint — over the page but never blocks touches.
          if (_dim > 0 || _warmth > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: Stack(
                  children: [
                    if (_warmth > 0)
                      Positioned.fill(
                        child: ColoredBox(
                          color: const Color(0xFFFF8A1E)
                              .withValues(alpha: _warmth),
                        ),
                      ),
                    if (_dim > 0)
                      Positioned.fill(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: _dim),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          // Edge tap zones for previous/next chapter.
          if (_edgeTaps && _translation == null && _hasPrev)
            _buildEdgeZone(context, isNext: false),
          if (_edgeTaps && _translation == null && _hasNext)
            _buildEdgeZone(context, isNext: true),
          if (_translation != null)
            Positioned.fill(
              child: TranslationOverlay(
                result: _translation!,
                onClose: _clearTranslation,
                sourceLabel: _languageLabel(widget.settings.translateSource),
                targetLabel: _languageLabel(widget.settings.translateTarget),
              ),
            ),
          if (!_pageReady || _translating)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: _pageReady ? 0.35 : 1),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      if (_translating) ...[
                        const SizedBox(height: 16),
                        const Text('Translating…',
                            style: TextStyle(color: Colors.white)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            child: _fadeOverlay(
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.4),
                    shape: const CircleBorder(),
                    child: PopupMenuButton<_ReaderMenuAction>(
                      tooltip: 'Menu',
                      icon: const Icon(Icons.menu, color: Colors.white),
                      onSelected: _onMenuSelected,
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: _ReaderMenuAction.eyeComfort,
                          child: ListTile(
                            leading: Icon(Icons.nightlight_round),
                            title: Text('Eye comfort'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: _ReaderMenuAction.readerTweaks,
                          child: ListTile(
                            leading: Icon(Icons.tune),
                            title: Text('Reader tweaks'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: _ReaderMenuAction.optimizeSpeed,
                          child: ListTile(
                            leading: Icon(Icons.speed),
                            title: Text('Optimize scroll speed'),
                          ),
                        ),
                        if (_translationSupported)
                          const PopupMenuItem(
                            value: _ReaderMenuAction.translateLanguages,
                            child: ListTile(
                              leading: Icon(Icons.translate),
                              title: Text('Translation languages'),
                            ),
                          ),
                        CheckedPopupMenuItem(
                          value: _ReaderMenuAction.edgeTaps,
                          checked: _edgeTaps,
                          child: const Text('Edge tap navigation'),
                        ),
                        const PopupMenuItem(
                          value: _ReaderMenuAction.changeUrl,
                          child: ListTile(
                            leading: Icon(Icons.link),
                            title: Text('Change URL'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: _ReaderMenuAction.reload,
                          child: ListTile(
                            leading: Icon(Icons.refresh),
                            title: Text('Reload'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: _ReaderMenuAction.backToSites,
                          child: ListTile(
                            leading: Icon(Icons.home_outlined),
                            title: Text('Back to sites'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _fadeOverlay(
              ReaderControls(
                isPlaying: _isPlaying,
                speed: _speed,
                smoothCeiling: widget.settings.smoothCeiling,
                compact: _compact,
                continuous: _continuous,
                hasNext: _hasNext,
                hasPrev: _hasPrev,
                canTranslate: _translationSupported,
                translating: _translating,
                onPlayPause: _togglePlayPause,
                onStop: () {
                  _showControls();
                  _stopAutoRead();
                },
                onSpeedChanged: _onSpeedChanged,
                onToggleCompact: _toggleCompact,
                onToggleContinuous: _toggleContinuous,
                onNext: _hasNext ? _goNext : null,
                onPrev: _hasPrev ? _goPrev : null,
                onTranslate: _translate,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A tappable strip at the left/right edge that goes to prev/next chapter.
  /// A faint chevron hints at it while the controls are visible.
  Widget _buildEdgeZone(BuildContext context, {required bool isNext}) {
    final width = MediaQuery.sizeOf(context).width * 0.14;
    return Positioned(
      top: 72,
      bottom: 150,
      left: isNext ? null : 0,
      right: isNext ? 0 : null,
      width: width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: isNext ? _goNext : _goPrev,
        child: AnimatedOpacity(
          opacity: _controlsVisible ? 0.55 : 0,
          duration: const Duration(milliseconds: 250),
          child: Align(
            alignment: isNext ? Alignment.centerRight : Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                isNext ? Icons.chevron_right : Icons.chevron_left,
                color: Colors.white,
                size: 32,
                shadows: const [Shadow(blurRadius: 6, color: Colors.black)],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _fadeOverlay(Widget child) {
    return IgnorePointer(
      ignoring: !_controlsVisible,
      child: AnimatedOpacity(
        opacity: _controlsVisible ? 1 : 0,
        duration: const Duration(milliseconds: 250),
        child: child,
      ),
    );
  }

  Widget _buildUnsupported(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.devices_other, size: 48, color: Colors.white70),
            const SizedBox(height: 16),
            Text(
              'WebView not available on this platform yet',
              textAlign: TextAlign.center,
              style: textTheme.titleMedium?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 8),
            Text(
              'The reader currently runs on Android and iOS. Desktop support '
              'can be added later with a compatible WebView backend.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: Colors.white70),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Go back'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom-sheet body for the per-site reader tweaks. Kept as its own
/// [StatefulWidget] so the [TextEditingController] for the custom-CSS field is
/// created and disposed in lock-step with the widget that uses it — disposing
/// it manually after `showModalBottomSheet` returned caused the field to be
/// rebuilt against a disposed controller during the sheet's dismissal.
class _ReaderTweaksSheet extends StatefulWidget {
  const _ReaderTweaksSheet({
    required this.initialTweaks,
    required this.onChanged,
    required this.onDetect,
  });

  final ReaderTweaks initialTweaks;
  final ValueChanged<ReaderTweaks> onChanged;

  /// Runs the local declutter heuristic against the live page and returns the
  /// CSS selectors it found for surrounding chrome.
  final Future<List<String>> Function() onDetect;

  @override
  State<_ReaderTweaksSheet> createState() => _ReaderTweaksSheetState();
}

class _ReaderTweaksSheetState extends State<_ReaderTweaksSheet> {
  late ReaderTweaks _tweaks = widget.initialTweaks;
  late final TextEditingController _cssController =
      TextEditingController(text: _tweaks.customCss);
  bool _detecting = false;

  @override
  void dispose() {
    _cssController.dispose();
    super.dispose();
  }

  void _apply(ReaderTweaks next) {
    setState(() => _tweaks = next);
    widget.onChanged(next);
  }

  Future<void> _detect() async {
    setState(() => _detecting = true);
    final found = await widget.onDetect();
    if (!mounted) return;
    setState(() => _detecting = false);
    // Merge with any rules the user already kept, so re-running on a different
    // chapter only adds newly-found chrome rather than discarding edits.
    final merged = <String>{..._tweaks.autoHideSelectors, ...found}.toList();
    _apply(_tweaks.copyWith(autoHideSelectors: merged));
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(found.isEmpty
            ? 'Could not confidently find the reading area on this page.'
            : 'Decluttered — ${merged.length} rule(s) saved for this site.'),
      ),
    );
  }

  void _removeRule(String selector) {
    final next = _tweaks.autoHideSelectors.where((s) => s != selector).toList();
    _apply(_tweaks.copyWith(autoHideSelectors: next));
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        8,
        0,
        8,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Row(
              children: [
                const Icon(Icons.tune),
                const SizedBox(width: 10),
                Text('Reader tweaks',
                    style: Theme.of(context).textTheme.titleLarge),
              ],
            ),
          ),
          SwitchListTile(
            title: const Text('Fit to screen'),
            subtitle: const Text('Fix pages that render zoomed-out'),
            value: _tweaks.fitToScreen,
            onChanged: (v) => _apply(_tweaks.copyWith(fitToScreen: v)),
          ),
          SwitchListTile(
            title: const Text('Hide top header / nav'),
            subtitle: const Text('Turn off to reach the site login / menu'),
            value: _tweaks.hideHeader,
            onChanged: (v) => _apply(_tweaks.copyWith(hideHeader: v)),
          ),
          SwitchListTile(
            title: const Text('Hide footer bar'),
            value: _tweaks.hideFooter,
            onChanged: (v) => _apply(_tweaks.copyWith(hideFooter: v)),
          ),
          const Divider(height: 24),
          _buildAutoDeclutter(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _cssController,
              minLines: 2,
              maxLines: 5,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Custom CSS (advanced)',
                border: const OutlineInputBorder(),
                helperText: 'Layout only — not for hiding ads',
                suffixIcon: IconButton(
                  tooltip: 'Apply CSS',
                  icon: const Icon(Icons.check),
                  onPressed: () =>
                      _apply(_tweaks.copyWith(customCss: _cssController.text)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAutoDeclutter(BuildContext context) {
    final theme = Theme.of(context);
    final rules = _tweaks.autoHideSelectors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Auto-declutter',
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      'Finds the reading area on this page and hides the '
                      'surrounding nav/sidebars. Saved per site.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.tonalIcon(
                onPressed: _detecting ? null : _detect,
                icon: _detecting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_fix_high, size: 18),
                label: Text(rules.isEmpty ? 'Detect' : 'Re-detect'),
              ),
            ],
          ),
        ),
        if (rules.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final sel in rules)
                  InputChip(
                    label: Text(
                      sel,
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 11),
                    ),
                    onDeleted: () => _removeRule(sel),
                    deleteIcon: const Icon(Icons.close, size: 16),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
