import 'package:flutter/foundation.dart';

import '../../core/logbook/dive_log.dart';
import '../../core/logbook/dive_log_store.dart';
import '../../core/logbook/dive_log_sync.dart';
import '../../core/logbook/dive_media_vault.dart';
import '../../core/logbook/media_matching.dart';

/// Holds the logbook while its screens are open and saves every change.
class LogbookController extends ChangeNotifier {
  LogbookController({DiveLogStore? store, DiveMediaVault? vault})
    : _store = store ?? DiveLogStore(),
      _vault = vault ?? DiveMediaVault();

  final DiveLogStore _store;
  final DiveMediaVault _vault;
  DiveLog _log = const DiveLog();
  bool _loading = true;

  /// Why the saved log could not be read. Saving then would replace it with
  /// an almost empty one, so changes are refused until a load succeeds.
  Object? _loadError;

  DiveLog get log => _log;
  bool get loading => _loading;

  /// Whether the saved log exists but could not be read.
  bool get loadFailed => _loadError != null;

  Future<void> load() async {
    try {
      _log = await _store.load();
      _loadError = null;
    } on Object catch (error) {
      _loadError = error;
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> _set(DiveLog log) async {
    if (_loadError case final error?) throw error;
    final before = _log;
    _log = log;
    notifyListeners();
    await _store.save(log);
    // Only once the saved log no longer needs them.
    await _vault.dropUnused(before, _log);
  }

  Dive? dive(String id) {
    for (final dive in _log.dives) {
      if (dive.id == id) return dive;
    }
    return null;
  }

  /// Saves [dive] at a site called [siteName], creating the site if none has
  /// that name. An existing site only gets the given position when
  /// [positionEdited] says the person changed it; otherwise choosing a known
  /// site by name would move it, or erase where it is. A position without a
  /// name makes an unnamed site, or stays with the unnamed site the dive had.
  Future<void> saveDive(
    Dive dive, {
    required String siteName,
    double? latitude,
    double? longitude,
    bool positionEdited = true,
  }) async {
    final now = DateTime.now().toUtc();
    var log = _log;
    String? siteId;
    final name = siteName.trim();
    if (name.isNotEmpty || latitude != null) {
      final current = log.site(this.dive(dive.id)?.siteId);
      final existing = name.isEmpty
          ? (current?.name.trim().isEmpty ?? false ? current : null)
          : log.sites
                .where((s) => s.name.trim().toLowerCase() == name.toLowerCase())
                .firstOrNull;
      final keepPosition = existing != null && !positionEdited;
      siteId = existing?.id ?? uniqueId('s', {for (final s in log.sites) s.id});
      log = log.withSite(
        DiveSite(
          id: siteId,
          name: name,
          latitude: keepPosition ? existing.latitude : latitude,
          longitude: keepPosition ? existing.longitude : longitude,
          updatedAt: keepPosition ? existing.updatedAt : now,
        ),
      );
    }
    await _set(
      log.withDive(
        // The depth of a photo follows from when the dive started.
        withMediaDepths(dive.copyWith(siteId: siteId, updatedAt: now)),
      ),
    );
  }

  Future<void> updateDive(Dive dive) => _set(_log.withDive(dive));

  Future<void> deleteDive(String id) => _set(_log.withoutDive(id));

  /// Adds the dives and sites of an imported log; returns how many dives
  /// were new.
  Future<int> importLog(DiveLog imported) async {
    final (merged, added) = _log.merge(imported, at: DateTime.now().toUtc());
    await _set(merged);
    return added;
  }

  /// Takes over the outcome of a sync.
  Future<void> replaceLog(DiveLog log) => _set(log);

  /// Brings back dives from a backup; returns how many.
  Future<int> restore(DiveLog backup) async {
    final (restored, count) = restoreDiveLog(
      _log,
      backup,
      DateTime.now().toUtc(),
    );
    await _set(restored);
    return count;
  }

  /// Links [candidates] to the dives they were captured during; returns how
  /// many links were made.
  Future<int> linkByTime(Iterable<MediaCandidate> candidates) async {
    final (changed, linked) = matchMediaToDives(_log.dives, candidates);
    if (changed.isEmpty) return 0;
    var log = _log;
    for (final dive in changed) {
      log = log.withDive(dive);
    }
    await _set(log);
    return linked;
  }
}
