import 'package:flutter/cupertino.dart';
import '../../shared/widgets/app_tooltip.dart';

import '../../core/logbook/dive_log.dart';
import '../../core/logbook/media_matching.dart';
import '../../core/timeline/timeline_project.dart';
import '../../l10n/l10n.dart';
import '../timeline/timeline_theme.dart';

/// A round 44 pt glass button with a labelled symbol, as on the home screen.
class LogbookIconButton extends StatelessWidget {
  const LogbookIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => AppTooltip(
    message: label,
    child: Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(
          kMinInteractiveDimensionCupertino,
          kMinInteractiveDimensionCupertino,
        ),
        borderRadius: BorderRadius.circular(99),
        color: CupertinoColors.white.withValues(alpha: .11),
        onPressed: onPressed,
        child: Icon(icon, color: CupertinoColors.white, size: 20),
      ),
    ),
  );
}

/// A wide 44 pt action with a symbol and a title.
class LogbookActionButton extends StatelessWidget {
  const LogbookActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    minimumSize: const Size(44, 44),
    borderRadius: BorderRadius.circular(12),
    color: primary ? TimelineColors.accent : TimelineColors.fill,
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: CupertinoColors.white, size: 18),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              color: CupertinoColors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// A section title inside a logbook page.
class LogbookHeading extends StatelessWidget {
  const LogbookHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          color: TimelineColors.text,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// A rounded group of rows.
class LogbookSection extends StatelessWidget {
  const LogbookSection(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: TimelineColors.fill,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: TimelineColors.stroke),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// A label with its value at the end of the row.
class LogbookField extends StatelessWidget {
  const LogbookField(this.label, this.value, {super.key});

  final String label, value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: TimelineColors.secondaryText,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(color: TimelineColors.text, fontSize: 15),
            ),
          ),
        ],
      ),
    ),
  );
}

/// "Oct 11, 2026 · 09:41" in the app language.
String formatDiveDate(AppLocalizations l10n, DateTime t) =>
    '${l10n.mediumDate(t)} · ${l10n.time24(t)}';

/// "18.4 m · 45 min · 26 °C", leaving out what is unknown.
String formatDiveStats(AppLocalizations l10n, Dive dive) => [
  if (dive.maxDepth != null) l10n.depthValue(dive.maxDepth!),
  if (dive.duration != null) l10n.minutesValue(dive.duration!.inMinutes),
  if (dive.waterTemperature != null)
    l10n.temperatureValue(dive.waterTemperature!),
].join(' · ');

/// "#12 Blue Hole", or "Dive 12" without a site, in the app language. The
/// files the logbook exports use the English [diveTitle].
String diveTitleIn(AppLocalizations l10n, Dive dive, DiveSite? site) {
  final name = site?.name.trim() ?? '';
  if (dive.number <= 0) return name.isEmpty ? l10n.diveTitleUnnamed : name;
  return name.isEmpty
      ? l10n.diveTitleNumber(dive.number)
      : l10n.diveTitleNumberSite(dive.number, name);
}

/// A movie with one clip per linked medium, in capture order.
TimelineProject movieFromDive(
  List<({String path, bool isVideo, double? seconds})> media, {
  required String id,
  required String name,
  List<List<ClipReading>> readings = const [],
}) {
  final clips = <TimelineClip>[];
  for (final item in media) {
    clips.add(
      TimelineClip(
        id: 'd${clips.length}',
        path: item.path,
        kind: item.isVideo ? TimelineClipKind.video : TimelineClipKind.image,
        sourceDuration: item.seconds,
        sourceEnd: item.isVideo ? item.seconds : null,
        transition: clips.isEmpty
            ? ClipTransition.cut
            : ClipTransition.crossfade,
        readings: readings.elementAtOrNull(clips.length) ?? const [],
      ),
    );
  }
  return TimelineProject(id: id, name: name, clips: clips);
}

/// "Air" for 21 %, otherwise "Nitrox 32".
String gasName(AppLocalizations l10n, double oxygenPercent) =>
    (oxygenPercent - 21).abs() < .5
    ? l10n.gasAir
    : l10n.gasNitrox(l10n.decimal(oxygenPercent, digits: 0));

/// The depth and temperature of [dive] while a clip was filmed, as shown in
/// the movie: "18.4 m · 24 °C".
List<ClipReading> clipReadings(
  AppLocalizations l10n,
  Dive dive,
  DateTime capturedAt, {
  double seconds = 0,
}) => [
  for (final r in readingsDuring(dive, capturedAt, seconds: seconds))
    ClipReading(
      r.seconds,
      [
        l10n.depthValue(r.depth),
        if (r.temperature case final celsius?) l10n.temperatureValue(celsius),
      ].join(' · '),
    ),
];
