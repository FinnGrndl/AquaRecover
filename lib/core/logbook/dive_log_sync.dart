import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'dive_log.dart';
import 'media_matching.dart';

/// Thrown when a sync or backup file cannot be used. The file is left as it
/// is.
class SyncFormatException implements Exception {
  const SyncFormatException({required this.newerVersion});

  /// The file was written by a newer version of the app.
  final bool newerVersion;

  @override
  String toString() => newerVersion
      ? 'The logbook file was written by a newer version of AquaRecover.'
      : 'The file is not an AquaRecover logbook file, or it is damaged.';
}

const _format = 'aquarecover-logbook';
const _version = 1;

/// The content of a sync or backup file: the whole log without links to
/// photos and videos, which only mean something on the device they are on.
/// Compressed, because dive profiles are long and repetitive.
Uint8List encodeSyncFile(DiveLog log) =>
    Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(_shared(log)))));

Map<String, Object?> _shared(DiveLog log) => {
  'format': _format,
  ...DiveLog(
    sites: [...log.sites]..sort((a, b) => a.id.compareTo(b.id)),
    dives: [for (final d in log.dives) d.copyWith(media: const [])]
      ..sort((a, b) => a.id.compareTo(b.id)),
    deleted: Map.fromEntries(
      log.deleted.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    ),
  ).toJson(),
  'version': _version,
};

/// Whether two logs would write the same file.
bool sameSyncContent(DiveLog a, DiveLog b) =>
    jsonEncode(_shared(a)) == jsonEncode(_shared(b));

/// Reads a file written by [encodeSyncFile]. An empty file, as some cloud
/// apps create it before the first upload, is an empty log.
DiveLog decodeSyncFile(Uint8List bytes) {
  if (bytes.isEmpty) return const DiveLog();
  try {
    final json = jsonDecode(utf8.decode(gzip.decode(bytes)));
    if (json is Map && json['format'] == _format) {
      final version = json['version'];
      if (version is! int || version > _version) {
        throw const SyncFormatException(newerVersion: true);
      }
      return DiveLog.fromJson(json.cast<String, Object?>());
    }
  } on SyncFormatException {
    rethrow;
  } on Object {
    // Reported below.
  }
  throw const SyncFormatException(newerVersion: false);
}

/// Combines the logbooks of two devices.
///
/// The later change to a dive or site wins, and a deletion wins over changes
/// made before it. Every device reaches the same result whatever the order
/// of syncs, so no device needs to know what another one saw last.
/// Photo and video links stay those of [local].
DiveLog syncDiveLogs(DiveLog local, DiveLog remote) {
  final deleted = {...local.deleted};
  for (final MapEntry(:key, :value) in remote.deleted.entries) {
    final known = deleted[key];
    if (known == null || value.isAfter(known)) deleted[key] = value;
  }

  // Sites with the same name are the same place, as everywhere in the app.
  // The lowest id stays, so all devices choose the same one.
  final byId = <String, DiveSite>{};
  for (final site in [...local.sites, ...remote.sites]) {
    final other = byId[site.id];
    byId[site.id] = other == null ? site : _later(other, site);
  }
  final sites = <DiveSite>[];
  final alias = <String, String>{};
  final byName = <String, List<DiveSite>>{};
  for (final site in byId.values) {
    final name = site.name.trim().toLowerCase();
    if (name.isEmpty) {
      sites.add(site);
    } else {
      (byName[name] ??= []).add(site);
    }
  }
  for (final group in byName.values) {
    final id = group
        .map((s) => s.id)
        .reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final winner = group.reduce(_later);
    for (final site in group) {
      alias[site.id] = id;
    }
    sites.add(
      DiveSite(
        id: id,
        name: winner.name,
        latitude: winner.latitude,
        longitude: winner.longitude,
        updatedAt: winner.updatedAt,
      ),
    );
  }

  final localDives = {for (final d in local.dives) d.id: d};
  final remoteDives = {for (final d in remote.dives) d.id: d};
  final dives = <String, Dive>{};
  for (final id in {...localDives.keys, ...remoteDives.keys}) {
    final mine = localDives[id];
    final theirs = remoteDives[id];
    var dive = mine == null
        ? theirs!
        : theirs == null
        ? mine
        : _laterDive(mine, theirs);
    final deletedAt = deleted[id];
    if (deletedAt != null) {
      if (!_time(dive.updatedAt).isAfter(deletedAt)) continue;
      deleted.remove(id);
    }
    if (alias[dive.siteId] case final siteId?) {
      dive = dive.copyWith(siteId: siteId);
    }
    dives[id] = withMediaDepths(dive.copyWith(media: mine?.media ?? const []));
  }

  // The same computer log imported on both devices before they were
  // connected: one of each pair stays.
  final onlyRemote = [
    for (final id in dives.keys)
      if (!localDives.containsKey(id)) id,
  ];
  for (final mineId in [
    for (final id in dives.keys)
      if (!remoteDives.containsKey(id)) id,
  ]) {
    final twinId = onlyRemote
        .where((id) => _sameDive(dives[mineId]!, dives[id]!))
        .firstOrNull;
    if (twinId == null) continue;
    onlyRemote.remove(twinId);
    final mine = dives[mineId]!;
    final twin = dives[twinId]!;
    final (keep, drop) = mineId.compareTo(twinId) < 0
        ? (mineId, twinId)
        : (twinId, mineId);
    final dropped = dives.remove(drop)!;
    deleted[drop] = _time(dropped.updatedAt);
    dives[keep] = withMediaDepths(
      _laterDive(mine, twin).copyWith(id: keep, media: mine.media),
    );
  }

  return DiveLog(
    sites: sites,
    dives: dives.values.toList()..sort((a, b) => b.start.compareTo(a.start)),
    deleted: deleted,
  );
}

/// Puts the dives of a backup back that [local] no longer has, including
/// deleted ones. Dives still in [local] keep their later version. Returns the
/// log and how many dives came back.
(DiveLog, int) restoreDiveLog(DiveLog local, DiveLog backup, DateTime now) {
  final kept = {for (final d in local.dives) d.id};
  final before = local.dives.length;
  final merged = syncDiveLogs(
    local,
    DiveLog(
      sites: backup.sites,
      dives: [
        for (final d in backup.dives)
          // A fresh change is later than the deletion it undoes.
          kept.contains(d.id) ? d : d.copyWith(updatedAt: now),
      ],
    ),
  );
  return (merged, merged.dives.length - before);
}

final _never = DateTime.utc(1970);

DateTime _time(DateTime? t) => t ?? _never;

/// The later version, except that one without a position never hides where
/// the place is. The same on every device, also when the times are equal.
DiveSite _later(DiveSite a, DiveSite b) {
  if (a.hasPosition != b.hasPosition) return a.hasPosition ? a : b;
  final order = _time(a.updatedAt).compareTo(_time(b.updatedAt));
  if (order != 0) return order > 0 ? a : b;
  String key(DiveSite s) => '${s.name}\n${s.latitude}\n${s.longitude}';
  return key(a).compareTo(key(b)) >= 0 ? a : b;
}

Dive _laterDive(Dive a, Dive b) {
  final order = _time(a.updatedAt).compareTo(_time(b.updatedAt));
  if (order != 0) return order > 0 ? a : b;
  String key(Dive d) => jsonEncode(d.copyWith(media: const []).toJson());
  return key(a).compareTo(key(b)) >= 0 ? a : b;
}

/// Strict on purpose: joining two different dives would lose one.
bool _sameDive(Dive a, Dive b) =>
    a.start.difference(b.start).inSeconds.abs() < 60 &&
    a.maxDepth != null &&
    b.maxDepth != null &&
    (a.maxDepth! - b.maxDepth!).abs() < .5 &&
    a.duration != null &&
    b.duration != null &&
    (a.duration! - b.duration!).inSeconds.abs() < 120;
