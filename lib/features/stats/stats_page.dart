import 'package:flutter/material.dart';

import '../../services/stats_service.dart';
import '../../theme/app_theme.dart';
import '../sites/manga_site.dart';

/// Reading dashboard: chapters read, time spent, day streak, and a
/// "Continue reading" list across all sites. All data is local.
class StatsPage extends StatefulWidget {
  const StatsPage({
    super.key,
    required this.sites,
    required this.onOpenSite,
  });

  final List<MangaSite> sites;
  final ValueChanged<MangaSite> onOpenSite;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  ReadingStats? _stats;

  @override
  void initState() {
    super.initState();
    StatsService.load().then((s) {
      if (mounted) setState(() => _stats = s.snapshot());
    });
  }

  String _formatDuration(int seconds) {
    if (seconds < 60) return '${seconds}s';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  String _relative(int ms) {
    final diff = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final continueReading = widget.sites
        .where((s) => s.lastReadAt != null)
        .toList()
      ..sort((a, b) => b.lastReadAt!.compareTo(a.lastReadAt!));

    return Scaffold(
      appBar: AppBar(title: const Text('Reading stats')),
      body: stats == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    _StatCard(
                      icon: Icons.menu_book,
                      value: '${stats.chapters}',
                      label: 'Chapters',
                    ),
                    const SizedBox(width: 12),
                    _StatCard(
                      icon: Icons.timer_outlined,
                      value: _formatDuration(stats.seconds),
                      label: 'Time read',
                    ),
                    const SizedBox(width: 12),
                    _StatCard(
                      icon: Icons.local_fire_department,
                      value: '${stats.streak}',
                      label: 'Day streak',
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text('Continue reading',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                if (continueReading.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'Open a site to start building your history.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final site in continueReading)
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        leading: const Icon(Icons.history),
                        title: Text(site.name),
                        subtitle: Text(_relative(site.lastReadAt!)),
                        trailing: const Icon(Icons.play_arrow),
                        onTap: () => widget.onOpenSite(site),
                      ),
                    ),
              ],
            ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
          child: Column(
            children: [
              Icon(icon, color: colors.primary),
              const SizedBox(height: 8),
              Text(
                value,
                style: AppTheme.display(color: colors.onSurface, fontSize: 22),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
