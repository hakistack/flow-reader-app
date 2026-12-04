/// Per-site reading tweaks injected as CSS/viewport adjustments to declutter
/// the page. Scoped to layout/comfort only — never ad/monetization removal.
class ReaderTweaks {
  const ReaderTweaks({
    this.fitToScreen = false,
    this.hideHeader = false,
    this.hideFooter = false,
    this.customCss = '',
    this.autoHideSelectors = const [],
  });

  /// Force a proper mobile viewport so the page scales correctly.
  final bool fitToScreen;

  /// Hide the site's sticky top header/nav.
  final bool hideHeader;

  /// Hide the site's sticky bottom bar.
  final bool hideFooter;

  /// Optional user CSS (advanced).
  final String customCss;

  /// CSS selectors for page chrome (nav/sidebars/sticky bars) that the local
  /// auto-declutter heuristic found around the reading content. Generated once
  /// per site and cached here so every later visit and chapter on the same
  /// site is decluttered instantly. Each selector is injected as
  /// `display:none`; the user can review and remove individual rules. Purely
  /// structural — derived from element layout, never from page content.
  final List<String> autoHideSelectors;

  bool get isActive =>
      fitToScreen ||
      hideHeader ||
      hideFooter ||
      customCss.trim().isNotEmpty ||
      autoHideSelectors.isNotEmpty;

  ReaderTweaks copyWith({
    bool? fitToScreen,
    bool? hideHeader,
    bool? hideFooter,
    String? customCss,
    List<String>? autoHideSelectors,
  }) =>
      ReaderTweaks(
        fitToScreen: fitToScreen ?? this.fitToScreen,
        hideHeader: hideHeader ?? this.hideHeader,
        hideFooter: hideFooter ?? this.hideFooter,
        customCss: customCss ?? this.customCss,
        autoHideSelectors: autoHideSelectors ?? this.autoHideSelectors,
      );

  Map<String, dynamic> toJson() => {
        'fitToScreen': fitToScreen,
        'hideHeader': hideHeader,
        'hideFooter': hideFooter,
        'customCss': customCss,
        'autoHideSelectors': autoHideSelectors,
      };

  factory ReaderTweaks.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ReaderTweaks();
    return ReaderTweaks(
      fitToScreen: json['fitToScreen'] as bool? ?? false,
      hideHeader: json['hideHeader'] as bool? ?? false,
      hideFooter: json['hideFooter'] as bool? ?? false,
      customCss: json['customCss'] as String? ?? '',
      autoHideSelectors: (json['autoHideSelectors'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}

/// A single saved reading site: a friendly [name] and the [url] to open.
///
/// Flow Reader never hosts or bundles any site — these are entries the user
/// adds themselves and opens in a WebView.
class MangaSite {
  const MangaSite({
    required this.id,
    required this.name,
    required this.url,
    this.lastUrl,
    this.lastReadAt,
    this.tweaks = const ReaderTweaks(),
  });

  final String id;
  final String name;

  /// The site's "home" URL — where opening starts if there is no saved spot.
  final String url;

  /// The last URL visited inside this site, so reopening resumes where the
  /// user left off (like a browser remembering the tab). Null until visited.
  final String? lastUrl;

  /// When the site was last read (ms since epoch), for "Continue reading".
  final int? lastReadAt;

  /// Per-site declutter/scaling tweaks injected into the page.
  final ReaderTweaks tweaks;

  /// URL to open: the last visited spot if available, otherwise [url].
  String get resumeUrl =>
      (lastUrl != null && lastUrl!.isNotEmpty) ? lastUrl! : url;

  MangaSite copyWith({
    String? name,
    String? url,
    String? lastUrl,
    int? lastReadAt,
    ReaderTweaks? tweaks,
  }) =>
      MangaSite(
        id: id,
        name: name ?? this.name,
        url: url ?? this.url,
        lastUrl: lastUrl ?? this.lastUrl,
        lastReadAt: lastReadAt ?? this.lastReadAt,
        tweaks: tweaks ?? this.tweaks,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'lastUrl': lastUrl,
        'lastReadAt': lastReadAt,
        'tweaks': tweaks.toJson(),
      };

  factory MangaSite.fromJson(Map<String, dynamic> json) => MangaSite(
        id: json['id'] as String,
        name: json['name'] as String,
        url: json['url'] as String,
        lastUrl: json['lastUrl'] as String?,
        lastReadAt: json['lastReadAt'] as int?,
        tweaks: ReaderTweaks.fromJson(json['tweaks'] as Map<String, dynamic>?),
      );

  /// Normalizes raw user input into a loadable https URL. A missing scheme is
  /// assumed to be https; empty input returns an empty string for the caller
  /// to treat as invalid.
  static String normalizeUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) {
      return '';
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      return 'https://$value';
    }
    return value;
  }
}
