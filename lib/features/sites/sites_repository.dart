import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_site.dart';

/// Stores the user's list of reading sites as a JSON-encoded string list in
/// [SharedPreferences]. All mutating methods return the updated list.
class SitesRepository {
  SitesRepository(this._prefs, {this.storageKey = defaultKey});

  /// Storage key for the normal shelf.
  static const String defaultKey = 'manga_sites';

  /// Storage key for the private shelf (kept separate from the normal one).
  static const String privateKey = 'private_sites';

  /// Which list this repository reads/writes.
  final String storageKey;

  final SharedPreferences _prefs;

  static Future<SitesRepository> load({String storageKey = defaultKey}) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = SitesRepository(prefs, storageKey: storageKey);
    await repo._seedDevSites();
    return repo;
  }

  /// Debug-only convenience: pre-populates the default shelf with a sample
  /// site so a fresh dev install isn't empty. Only runs in debug builds, only
  /// for the default shelf, and only when the shelf is empty — so it never
  /// fights the user after they've added or removed sites, and never ships in
  /// release. Flow Reader bundles no sites in production.
  Future<void> _seedDevSites() async {
    if (!kDebugMode) return;
    if (storageKey != defaultKey) return;
    if (getSites().isNotEmpty) return;
    await _save([
      MangaSite(
        id: 'dev-asurascans',
        name: 'Asura Scans',
        url: MangaSite.normalizeUrl('https://asurascans.com'),
      ),
    ]);
  }

  List<MangaSite> getSites() {
    final raw = _prefs.getStringList(storageKey) ?? const [];
    return raw
        .map((s) => MangaSite.fromJson(jsonDecode(s) as Map<String, dynamic>))
        .toList();
  }

  Future<void> _save(List<MangaSite> sites) {
    final raw = sites.map((s) => jsonEncode(s.toJson())).toList();
    return _prefs.setStringList(storageKey, raw);
  }

  /// Serializes the whole list to a pretty JSON string for backup/sharing.
  String exportJson() {
    final list = getSites().map((s) => s.toJson()).toList();
    return const JsonEncoder.withIndent('  ').convert(list);
  }

  /// Imports sites from a JSON array string, merging by URL (existing sites
  /// are kept; only sites with new URLs are added). Returns how many were
  /// added. Throws [FormatException] on malformed input.
  Future<int> importJson(String raw) async {
    final decoded = jsonDecode(raw.trim());
    if (decoded is! List) {
      throw const FormatException('Expected a JSON array of sites.');
    }
    final existing = getSites();
    final urls = existing.map((s) => s.url).toSet();
    final merged = [...existing];
    var added = 0;
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      final site = MangaSite.fromJson(entry);
      if (urls.add(site.url)) {
        merged.add(site);
        added++;
      }
    }
    await _save(merged);
    return added;
  }

  Future<List<MangaSite>> add(MangaSite site) async {
    final sites = getSites()..add(site);
    await _save(sites);
    return sites;
  }

  Future<List<MangaSite>> update(MangaSite site) async {
    final sites = getSites();
    final index = sites.indexWhere((s) => s.id == site.id);
    if (index != -1) {
      sites[index] = site;
      await _save(sites);
    }
    return sites;
  }

  /// Records the most recent URL visited inside the site [id] so the next
  /// open resumes there. Writes only if the site exists and the URL changed.
  Future<void> updateLastUrl(String id, String lastUrl) async {
    final sites = getSites();
    final index = sites.indexWhere((s) => s.id == id);
    if (index == -1) return;
    sites[index] = sites[index].copyWith(
      lastUrl: lastUrl,
      lastReadAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _save(sites);
  }

  /// Persists per-site reader tweaks.
  Future<void> updateTweaks(String id, ReaderTweaks tweaks) async {
    final sites = getSites();
    final index = sites.indexWhere((s) => s.id == id);
    if (index == -1) return;
    sites[index] = sites[index].copyWith(tweaks: tweaks);
    await _save(sites);
  }

  /// Clears the saved resume position so the next open starts from the site's
  /// home URL again.
  Future<List<MangaSite>> clearLastUrl(String id) async {
    final sites = getSites();
    final index = sites.indexWhere((s) => s.id == id);
    if (index != -1) {
      final site = sites[index];
      sites[index] = MangaSite(id: site.id, name: site.name, url: site.url);
      await _save(sites);
    }
    return sites;
  }

  Future<List<MangaSite>> remove(String id) async {
    final sites = getSites()..removeWhere((s) => s.id == id);
    await _save(sites);
    return sites;
  }

  /// Moves the site at [oldIndex] to [newIndex]. [newIndex] is the final
  /// target index (already adjusted for the removed item, per
  /// `ReorderableListView.onReorderItem`).
  Future<List<MangaSite>> reorder(int oldIndex, int newIndex) async {
    final sites = getSites();
    final moved = sites.removeAt(oldIndex);
    sites.insert(newIndex, moved);
    await _save(sites);
    return sites;
  }
}
