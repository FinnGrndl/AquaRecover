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
    byId[site.id] = other == null ? site : _joinSites([other, site]);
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
    final winner = _joinSites(group);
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
  final fallen = <Dive>[];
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
      if (!_time(dive.updatedAt).isAfter(deletedAt)) {
        if (mine != null && mine.media.isNotEmpty) fallen.add(mine);
        continue;
      }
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
      _joinTwins(mine, twin).copyWith(id: keep, media: mine.media),
    );
  }

  // Another device joined such a pair and dropped the dive this one linked
  // its photos to: they move on to the dive that stayed.
  for (final gone in fallen) {
    final heir = dives.values.where((d) => _sameDive(d, gone)).firstOrNull;
    if (heir == null) continue;
    final keys = {for (final m in heir.media) m.key};
    dives[heir.id] = withMediaDepths(
      heir.copyWith(
        media: [
          ...heir.media,
          for (final m in gone.media)
            if (keys.add(m.key)) m,
        ],
      ),
    );
  }

  return DiveLog(
    sites: sites,
    dives: dives.values.toList()..sort((a, b) => b.start.compareTo(a.start)),
    deleted: deleted,
  );
}

/// Puts the dives of a backup back that [local] no longer has, including
/// deleted ones. Dives still in [local] keep their later version, also when
/// they are there under another id because two devices imported them. Returns
/// the log and how many dives came back.
(DiveLog, int) restoreDiveLog(DiveLog local, DiveLog backup, DateTime now) {
  final kept = {for (final d in local.dives) d.id};
  final before = local.dives.length;
  final merged = syncDiveLogs(
    local,
    DiveLog(
      sites: backup.sites,
      dives: [
        for (final d in backup.dives)
          if (kept.contains(d.id))
            d
          else if (!local.dives.any((mine) => _sameDive(mine, d)))
            // A fresh change is later than the deletion it undoes.
            d.copyWith(updatedAt: now),
      ],
    ),
  );
  return (merged, merged.dives.length - before);
}

final _never = DateTime.utc(1970);

DateTime _time(DateTime? t) => t ?? _never;

/// The latest version of one place. A version without a position never hides
/// where the place is, so the latest known position is kept with it. The same
/// on every device, also when the times are equal.
DiveSite _joinSites(List<DiveSite> versions) {
  String key(DiveSite s) => '${s.name}\n${s.latitude}\n${s.longitude}';
  int order(DiveSite a, DiveSite b) {
    final byTime = _time(a.updatedAt).compareTo(_time(b.updatedAt));
    if (byTime != 0) return byTime;
    if (a.hasPosition != b.hasPosition) return a.hasPosition ? 1 : -1;
    return key(a).compareTo(key(b));
  }

  DiveSite latest(Iterable<DiveSite> sites) =>
      sites.reduce((a, b) => order(a, b) >= 0 ? a : b);
  final winner = latest(versions);
  final located = versions.where((s) => s.hasPosition);
  if (winner.hasPosition || located.isEmpty) return winner;
  final place = latest(located);
  return DiveSite(
    id: winner.id,
    name: winner.name,
    latitude: place.latitude,
    longitude: place.longitude,
    updatedAt: winner.updatedAt,
  );
}

Dive _laterDive(Dive a, Dive b) {
  final order = _time(a.updatedAt).compareTo(_time(b.updatedAt));
  if (order != 0) return order > 0 ? a : b;
  String key(Dive d) => jsonEncode(d.copyWith(media: const []).toJson());
  return key(a).compareTo(key(b)) >= 0 ? a : b;
}

/// One dive out of two imports of it: the later one, with what only the
/// other says filled in, and both notes when they differ.
Dive _joinTwins(Dive a, Dive b) {
  final later = _laterDive(a, b);
  final other = identical(later, a) ? b : a;
  final notes = later.notes.contains(other.notes)
      ? later.notes
      : other.notes.contains(later.notes)
      ? other.notes
      : '${later.notes}\n\n${other.notes}';
  final joined = later.copyWith(
    number: later.number > 0 ? later.number : other.number,
    siteId: later.siteId ?? other.siteId,
    waterTemperature: later.waterTemperature ?? other.waterTemperature,
    buddy: later.buddy.isEmpty ? other.buddy : later.buddy,
    notes: notes,
    samples: later.samples.isEmpty ? other.samples : later.samples,
    tankVolume: later.tankVolume ?? other.tankVolume,
    startPressure: later.startPressure ?? other.startPressure,
    endPressure: later.endPressure ?? other.endPressure,
    oxygenPercent: later.oxygenPercent ?? other.oxygenPercent,
    visibility: later.visibility ?? other.visibility,
    weight: later.weight ?? other.weight,
    rating: later.rating > 0 ? later.rating : other.rating,
    sightings: {...later.sightings, ...other.sightings}.toList(),
  );
  // Imports from before sync existed have no time, so equal times are common.
  // Then the other half could win a later tie unless the whole is stamped.
  String content(Dive d) =>
      jsonEncode(d.copyWith(id: '', media: const []).toJson());
  final settled =
      content(other) == content(later) ||
      _time(later.updatedAt).isAfter(_time(other.updatedAt));
  if (settled && content(joined) == content(later)) return later;
  // Later than both, so that neither half wins against the whole on a device
  // that still has it.
  return joined.copyWith(
    updatedAt: _time(later.updatedAt).add(const Duration(milliseconds: 1)),
  );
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
