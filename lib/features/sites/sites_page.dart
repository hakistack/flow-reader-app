import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';
import '../privacy/private_unlock.dart';
import '../reader/reader_page.dart';
import '../reader/reader_settings.dart';
import '../stats/stats_page.dart';
import 'manga_site.dart';
import 'site_edit_dialog.dart';
import 'sites_repository.dart';

/// Home screen: the user's list of reading sites. Each entry opens in the
/// full-screen auto-scroll reader. Sites can be added, edited, reordered and
/// removed.
class SitesPage extends StatefulWidget {
  const SitesPage({
    super.key,
    required this.themeMode,
    required this.onCycleThemeMode,
    this.isPrivate = false,
  });

  final ThemeMode themeMode;
  final VoidCallback onCycleThemeMode;

  /// When true, this is the locked, incognito private shelf: a separate site
  /// list, no stats/export, and reading leaves no traces.
  final bool isPrivate;

  @override
  State<SitesPage> createState() => _SitesPageState();
}

class _SitesPageState extends State<SitesPage>
    with SingleTickerProviderStateMixin {
  SitesRepository? _repository;
  ReaderSettings? _settings;
  List<MangaSite> _sites = const [];
  bool _loading = true;

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repository = await SitesRepository.load(
      storageKey: widget.isPrivate
          ? SitesRepository.privateKey
          : SitesRepository.defaultKey,
    );
    final settings = await ReaderSettings.load();
    if (!mounted) return;
    setState(() {
      _repository = repository;
      _settings = settings;
      _sites = repository.getSites();
      _loading = false;
    });
    _intro.forward();
  }

  String _newId() => DateTime.now().microsecondsSinceEpoch.toString();

  Future<void> _addSite() async {
    final repository = _repository;
    if (repository == null) return;
    final draft = await showSiteEditDialog(context);
    if (draft == null) return;
    final sites = await repository.add(
      MangaSite(id: _newId(), name: draft.name, url: draft.url),
    );
    if (mounted) {
      setState(() => _sites = sites);
    }
  }

  Future<void> _editSite(MangaSite site) async {
    final repository = _repository;
    if (repository == null) return;
    final draft = await showSiteEditDialog(
      context,
      initialName: site.name,
      initialUrl: site.url,
    );
    if (draft == null) return;
    final sites = await repository.update(
      site.copyWith(name: draft.name, url: draft.url),
    );
    if (mounted) {
      setState(() => _sites = sites);
    }
  }

  Future<void> _deleteSite(MangaSite site) async {
    final repository = _repository;
    if (repository == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove site'),
        content: Text('Remove "${site.name}" from your list?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final sites = await repository.remove(site.id);
    if (mounted) {
      setState(() => _sites = sites);
    }
  }

  void _openStats() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatsPage(
          sites: _sites,
          onOpenSite: _openSite,
        ),
      ),
    );
  }

  Future<void> _exportSites() async {
    final repository = _repository;
    if (repository == null) return;
    final json = repository.exportJson();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Export sites'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(
              json,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: json));
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              _showSnack('Backup copied to clipboard');
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy'),
          ),
        ],
      ),
    );
  }

  Future<void> _importSites() async {
    final repository = _repository;
    if (repository == null) return;
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Import sites'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Paste a previously exported backup. Existing sites '
                'are kept; only new ones are added.'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              minLines: 4,
              maxLines: 8,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '[ { "name": ..., "url": ... } ]',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final added = await repository.importJson(raw);
      if (mounted) {
        setState(() => _sites = repository.getSites());
      }
      _showSnack(added == 0 ? 'No new sites to add' : 'Added $added site(s)');
    } catch (_) {
      _showSnack("Couldn't read that backup — check the JSON");
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _resetProgress(MangaSite site) async {
    final repository = _repository;
    if (repository == null) return;
    final sites = await repository.clearLastUrl(site.id);
    if (mounted) {
      setState(() => _sites = sites);
    }
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    final repository = _repository;
    if (repository == null) return;
    final sites = await repository.reorder(oldIndex, newIndex);
    if (mounted) {
      setState(() => _sites = sites);
    }
  }

  Future<void> _openSite(MangaSite site) async {
    final settings = _settings;
    final repository = _repository;
    if (settings == null || repository == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(
          // Private shelf reads incognito: start from home, save nothing.
          initialUrl: widget.isPrivate ? site.url : site.resumeUrl,
          settings: settings,
          incognito: widget.isPrivate,
          tweaks: site.tweaks,
          onTweaksChanged: (t) => repository.updateTweaks(site.id, t),
          onUrlChanged: widget.isPrivate
              ? null
              : (url) => repository.updateLastUrl(site.id, url),
        ),
      ),
    );
    // Reflect the saved resume position back into the list.
    if (mounted) {
      setState(() => _sites = repository.getSites());
    }
  }

  Future<void> _enterPrivate() async {
    final ok = await unlockPrivateSpace(context);
    if (!ok || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SitesPage(
          themeMode: widget.themeMode,
          onCycleThemeMode: widget.onCycleThemeMode,
          isPrivate: true,
        ),
      ),
    );
  }

  IconData get _themeIcon => switch (widget.themeMode) {
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.system => Icons.brightness_auto_outlined,
      };

  String get _themeTooltip => switch (widget.themeMode) {
        ThemeMode.dark => 'Theme: Dark',
        ThemeMode.light => 'Theme: Light',
        ThemeMode.system => 'Theme: System',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: widget.isPrivate ? const _PrivateTitle() : const _Wordmark(),
        actions: widget.isPrivate
            ? [
                IconButton(
                  tooltip: 'Lock & exit',
                  icon: const Icon(Icons.lock),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 4),
              ]
            : [
                IconButton(
                  tooltip: _themeTooltip,
                  icon: Icon(_themeIcon),
                  onPressed: widget.onCycleThemeMode,
                ),
                IconButton(
                  tooltip: 'Private shelf',
                  icon: const Icon(Icons.lock_outline),
                  onPressed: _enterPrivate,
                ),
                PopupMenuButton<_AppMenuAction>(
                  tooltip: 'More',
                  onSelected: (action) => switch (action) {
                    _AppMenuAction.stats => _openStats(),
                    _AppMenuAction.export => _exportSites(),
                    _AppMenuAction.import => _importSites(),
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: _AppMenuAction.stats,
                      child: ListTile(
                        leading: Icon(Icons.bar_chart),
                        title: Text('Reading stats'),
                      ),
                    ),
                    PopupMenuItem(
                      value: _AppMenuAction.export,
                      child: ListTile(
                        leading: Icon(Icons.ios_share),
                        title: Text('Export / backup'),
                      ),
                    ),
                    PopupMenuItem(
                      value: _AppMenuAction.import,
                      child: ListTile(
                        leading: Icon(Icons.download),
                        title: Text('Import'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 4),
              ],
      ),
      floatingActionButton: _loading
          ? null
          : FloatingActionButton.extended(
              onPressed: _addSite,
              icon: const Icon(Icons.add),
              label: const Text('Add site'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _sites.isEmpty
              ? _buildEmptyState(context)
              : _buildList(),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return FadeTransition(
      opacity: _intro,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _StampMark(size: 76, radius: 22),
              const SizedBox(height: 28),
              Text(
                widget.isPrivate
                    ? 'Your private shelf is empty'
                    : 'Your shelf is empty',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 10),
              Text(
                widget.isPrivate
                    ? 'Sites added here stay locked behind your PIN / Face ID, '
                        'and reading them is incognito — no history, no resume, '
                        'no stats.'
                    : 'Add a reading site to open it in the smooth auto-scroll '
                        'reader. Flow Reader only opens sites you add — it never '
                        'hosts or bundles any content.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: _addSite,
                icon: const Icon(Icons.add),
                label: const Text('Add your first site'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildList() {
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 104),
      itemCount: _sites.length,
      onReorderItem: _reorder,
      proxyDecorator: (child, index, animation) => Material(
        color: Colors.transparent,
        child: child,
      ),
      itemBuilder: (context, index) {
        final site = _sites[index];
        // Staggered intro: each card eases up and fades in just after the
        // previous one.
        final start = (index * 0.08).clamp(0.0, 0.6);
        final anim = CurvedAnimation(
          parent: _intro,
          curve: Interval(start, 1, curve: Curves.easeOutCubic),
        );
        return _SiteCard(
          key: ValueKey(site.id),
          site: site,
          animation: anim,
          onTap: () => _openSite(site),
          onEdit: () => _editSite(site),
          onDelete: () => _deleteSite(site),
          onResetProgress: () => _resetProgress(site),
        );
      },
    );
  }
}

/// App-bar title for the private shelf.
class _PrivateTitle extends StatelessWidget {
  const _PrivateTitle();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock, size: 20, color: colors.primary),
        const SizedBox(width: 10),
        Text(
          'Private',
          style: TextStyle(
            fontFamily: AppTheme.bodyFamily,
            color: colors.onSurface,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}

/// The vermilion "stamp" mark + wordmark shown in the app bar.
class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _StampMark(size: 30, radius: 8),
        const SizedBox(width: 11),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Manga'),
                TextSpan(
                  text: 'Flow',
                  style: const TextStyle(color: AppTheme.vermilion),
                ),
                TextSpan(
                  text: ' Reader',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              // Manrope reads far better than Syne at app-bar size.
              fontFamily: AppTheme.bodyFamily,
              color: colors.onSurface,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
              height: 1.0,
            ),
          ),
        ),
      ],
    );
  }
}

/// The app's logo mark — the vermilion downward-flow icon on its ink ground.
class _StampMark extends StatelessWidget {
  const _StampMark({required this.size, required this.radius});

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: AppTheme.vermilion.withValues(alpha: 0.35),
            blurRadius: size * 0.4,
            offset: Offset(0, size * 0.12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          'assets/images/icon_master.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
  }
}

enum _AppMenuAction { stats, export, import }

enum _SiteAction { startFromHome, edit, delete }

class _SiteCard extends StatelessWidget {
  const _SiteCard({
    super.key,
    required this.site,
    required this.animation,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onResetProgress,
  });

  final MangaSite site;
  final Animation<double> animation;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onResetProgress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final letter = site.name.trim().isEmpty
        ? '#'
        : site.name.trim().characters.first.toUpperCase();
    final resuming = site.lastUrl != null &&
        site.lastUrl!.isNotEmpty &&
        site.lastUrl != site.url;

    final card = Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              // Monogram tile.
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.primary.withValues(alpha: 0.25),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  letter,
                  style: AppTheme.display(color: colors.primary, fontSize: 22),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      site.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (resuming) ...[
                          Icon(Icons.history, size: 13, color: colors.primary),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            site.resumeUrl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: resuming
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                    ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_SiteAction>(
                tooltip: 'Options',
                icon: Icon(Icons.more_vert, color: colors.onSurfaceVariant),
                onSelected: (action) => switch (action) {
                  _SiteAction.startFromHome => onResetProgress(),
                  _SiteAction.edit => onEdit(),
                  _SiteAction.delete => onDelete(),
                },
                itemBuilder: (_) => [
                  if (resuming)
                    const PopupMenuItem(
                      value: _SiteAction.startFromHome,
                      child: ListTile(
                        leading: Icon(Icons.restart_alt),
                        title: Text('Start from home'),
                      ),
                    ),
                  const PopupMenuItem(
                    value: _SiteAction.edit,
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Edit'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: _SiteAction.delete,
                    child: ListTile(
                      leading: Icon(Icons.delete_outline),
                      title: Text('Remove'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final t = animation.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 18),
            child: child,
          ),
        );
      },
      child: card,
    );
  }
}
