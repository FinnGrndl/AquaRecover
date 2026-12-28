import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';

import '../../core/logbook/dive_log.dart';
import '../../l10n/l10n.dart';
import '../timeline/timeline_theme.dart';

/// One dive as a 4:5 picture for sharing: a photo, the site, the key
/// figures, and the shape of the profile. It leaves out the position, the
/// buddy, and the notes, which the person may not want to publish.
class DiveCard extends StatelessWidget {
  const DiveCard({super.key, required this.dive, this.site, this.photo});

  final Dive dive;
  final DiveSite? site;
  final Uint8List? photo;

  /// Logical size; [pixelRatio] turns it into 1080 × 1350 pixels.
  static const size = Size(360, 450);
  static const pixelRatio = 3.0;

  static const _shade = Color(0xff000000);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = site?.name.trim() ?? '';
    final figures = [
      if (dive.maxDepth case final depth?)
        (l10n.depthValue(depth), l10n.maxDepth),
      if (dive.duration case final duration?)
        (l10n.minutesValue(duration.inMinutes), l10n.duration),
      if (dive.waterTemperature case final celsius?)
        (l10n.temperatureValue(celsius), l10n.waterTemperature),
    ];
    final profile = [
      for (final s in dive.samples)
        if (s.depth != null) Offset(s.seconds, s.depth!),
    ];
    // The picture looks the same whatever text size the device uses.
    return MediaQuery.withNoTextScaling(
      child: SizedBox.fromSize(
        size: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: _shade),
            if (photo case final photo?)
              Image.memory(
                photo,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            if (photo != null)
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x99000000), _shade],
                    stops: [.3, .62, 1],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (profile.length > 1) ...[
                    // Without a photo the profile is the picture.
                    Flexible(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: photo == null ? 220 : 64,
                        ),
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: DiveSilhouettePainter(profile),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  Text(
                    name.isEmpty ? diveNumber(l10n) : name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 30,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (name.isNotEmpty && dive.number > 0) diveNumber(l10n),
                      l10n.mediumDate(dive.start),
                    ].join(' · '),
                    style: const TextStyle(
                      color: Color(0xd9ffffff),
                      fontSize: 15,
                    ),
                  ),
                  if (figures.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (index, (value, label)) in figures.indexed)
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                left: index == 0 ? 0 : 8,
                              ),
                              child: _figure(value, label),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String diveNumber(AppLocalizations l10n) => dive.number > 0
      ? l10n.diveTitleNumber(dive.number)
      : l10n.diveTitleUnnamed;

  Widget _figure(String value, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          style: const TextStyle(
            color: CupertinoColors.white,
            fontSize: 22,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Color(0xd9ffffff), fontSize: 12),
      ),
    ],
  );
}

/// The dive profile as a plain shape without axes; the figures beside it
/// carry the values.
class DiveSilhouettePainter extends CustomPainter {
  const DiveSilhouettePainter(this.points);

  /// Seconds against metres below the surface.
  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    final first = points.first.dx;
    final span = math.max(1.0, points.last.dx - first);
    final deepest = math.max(1.0, points.map((p) => p.dy).reduce(math.max));
    const inset = 1.5;
    Offset at(Offset p) => Offset(
      inset + (p.dx - first) / span * (size.width - 2 * inset),
      inset + p.dy / deepest * (size.height - 2 * inset),
    );
    final line = Path()..moveTo(at(points.first).dx, at(points.first).dy);
    for (final p in points.skip(1)) {
      line.lineTo(at(p).dx, at(p).dy);
    }
    canvas
      ..drawPath(
        Path.from(line)
          ..lineTo(at(points.last).dx, 0)
          ..lineTo(at(points.first).dx, 0)
          ..close(),
        Paint()..color = TimelineColors.accent.withValues(alpha: .22),
      )
      ..drawPath(
        line,
        Paint()
          ..color = CupertinoColors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(DiveSilhouettePainter old) => old.points != points;
}
