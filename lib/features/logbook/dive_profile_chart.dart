import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../core/logbook/dive_log.dart';
import '../../l10n/l10n.dart';
import '../timeline/timeline_theme.dart';

/// Values of one moment of a dive profile.
typedef ProfileReading = ({double seconds, double? depth, double? temperature});

/// The dive's depth over time, with a smaller temperature chart below when
/// the computer logged one, and a dot for every linked photo or video.
/// Touching or hovering reads out the values at that moment.
class DiveProfileChart extends StatefulWidget {
  const DiveProfileChart({super.key, required this.dive});

  final Dive dive;

  /// Whether [dive] has enough readings to draw.
  static bool canShow(Dive dive) =>
      dive.samples.where((s) => s.depth != null).length > 1;

  /// The reading at [seconds], interpolated between neighbouring samples.
  static ProfileReading readingAt(Dive dive, double seconds) => (
    seconds: seconds,
    depth: _interpolate(dive.samples, seconds, (s) => s.depth),
    temperature: _interpolate(dive.samples, seconds, (s) => s.temperature),
  );

  @override
  State<DiveProfileChart> createState() => _DiveProfileChartState();
}

double? _interpolate(
  List<DiveSample> samples,
  double seconds,
  double? Function(DiveSample) value,
) {
  DiveSample? before;
  for (final sample in samples) {
    final v = value(sample);
    if (v == null) continue;
    if (sample.seconds >= seconds) {
      if (before == null) return sample.seconds == seconds ? v : null;
      final span = sample.seconds - before.seconds;
      if (span <= 0) return v;
      final from = value(before)!;
      return from + (v - from) * (seconds - before.seconds) / span;
    }
    before = sample;
  }
  return null;
}

class _DiveProfileChartState extends State<DiveProfileChart> {
  /// Seconds under the finger or pointer.
  double? _at;

  static const _depthHeight = 170.0;
  static const _temperatureHeight = 64.0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dive = widget.dive;
    final depth = [
      for (final s in dive.samples)
        if (s.depth != null) Offset(s.seconds, s.depth!),
    ];
    final temperature = [
      for (final s in dive.samples)
        if (s.temperature != null) Offset(s.seconds, s.temperature!),
    ];
    final seconds = math.max(1.0, dive.samples.last.seconds);
    final maxDepth = depth.map((p) => p.dy).reduce(math.max);
    final media = [
      for (final m in dive.media)
        if (m.capturedAt != null && m.depth != null)
          Offset(
            m.capturedAt!.difference(dive.start).inMilliseconds / 1000,
            m.depth!,
          ),
    ];
    final at = _at;
    final reading = at == null ? null : DiveProfileChart.readingAt(dive, at);
    final scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
    final average = dive.averageDepth;
    final labelStyle = DefaultTextStyle.of(context).style.copyWith(
      color: TimelineColors.secondaryText,
      fontSize: 11,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Semantics(
      container: true,
      label: l10n.profileSemantics(
        l10n.depthValue(maxDepth),
        l10n.minutesValue((seconds / 60).round()),
      ),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                reading == null
                    ? [
                        l10n.maxDepthShort(l10n.depthValue(maxDepth)),
                        if (average != null)
                          l10n.averageDepthShort(l10n.depthValue(average)),
                      ].join(' · ')
                    : [
                        _clock(reading.seconds),
                        if (reading.depth != null)
                          l10n.depthValue(reading.depth!),
                        if (reading.temperature != null)
                          l10n.temperatureValue(
                            reading.temperature!,
                            digits: 1,
                          ),
                      ].join(' · '),
                key: const Key('dive_profile_reading'),
                style: const TextStyle(
                  color: TimelineColors.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                void read(double x) => setState(
                  () => _at =
                      ((x - _ProfilePainter.left) /
                              (width - _ProfilePainter.left) *
                              seconds)
                          .clamp(0.0, seconds),
                );
                void clear() => setState(() => _at = null);
                // Only horizontal drags are taken, so the page still scrolls
                // vertically from the chart.
                return MouseRegion(
                  onHover: (e) => read(e.localPosition.dx),
                  onExit: (_) => clear(),
                  child: GestureDetector(
                    key: const Key('dive_profile_plot'),
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => read(d.localPosition.dx),
                    onHorizontalDragUpdate: (d) => read(d.localPosition.dx),
                    onHorizontalDragEnd: (_) => clear(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CustomPaint(
                          size: Size(width, _depthHeight),
                          painter: _ProfilePainter(
                            points: depth,
                            markers: media,
                            seconds: seconds,
                            min: 0,
                            max: maxDepth,
                            inverted: true,
                            color: depthColor,
                            at: at,
                            value: reading?.depth,
                            textScaler: scale,
                            labelStyle: labelStyle,
                            yLabel: (v) => l10n.depthValue(v, digits: 0),
                            xLabel: temperature.length > 1 ? null : _clock,
                          ),
                        ),
                        if (temperature.length > 1) ...[
                          const SizedBox(height: 10),
                          CustomPaint(
                            size: Size(width, _temperatureHeight + 18),
                            painter: _ProfilePainter(
                              points: temperature,
                              seconds: seconds,
                              min: temperature
                                  .map((p) => p.dy)
                                  .reduce(math.min),
                              max: temperature
                                  .map((p) => p.dy)
                                  .reduce(math.max),
                              inverted: false,
                              color: temperatureColor,
                              at: at,
                              value: reading?.temperature,
                              textScaler: scale,
                              labelStyle: labelStyle,
                              yLabel: (v) => l10n.temperatureValue(v),
                              xLabel: _clock,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Series colours, both at least 3:1 on the black page.
const depthColor = Color(0xff3987e5);
const temperatureColor = Color(0xffd95926);

String _clock(double seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).floor().toString().padLeft(2, '0')}';

class _ProfilePainter extends CustomPainter {
  _ProfilePainter({
    required this.points,
    this.markers = const [],
    required this.seconds,
    required this.min,
    required this.max,
    required this.inverted,
    required this.color,
    required this.at,
    required this.value,
    required this.textScaler,
    required this.labelStyle,
    required this.yLabel,
    required this.xLabel,
  });

  /// Room for the value labels beside the plot.
  static const left = 44.0;

  /// Time in seconds against the value.
  final List<Offset> points;
  final List<Offset> markers;
  final double seconds, min, max;

  /// Depth grows downward from the surface.
  final bool inverted;
  final Color color;
  final double? at, value;
  final TextScaler textScaler;
  final TextStyle labelStyle;
  final String Function(double) yLabel;

  /// Labels the time axis; `null` hides it.
  final String Function(double)? xLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height - (xLabel == null ? 0 : 18);
    final range = math.max(max - min, inverted ? 1.0 : 2.0);
    final floor = inverted ? 0.0 : (min + max) / 2 - range / 2;
    const inset = 6.0;
    double x(double t) => left + t / seconds * (size.width - left - inset);
    double y(double v) {
      final f = (v - floor) / range;
      return inverted
          ? f * (height - inset)
          : inset + (1 - f) * (height - 2 * inset);
    }

    final grid = Paint()
      ..color = TimelineColors.stroke
      ..strokeWidth = 1;
    final steps = inverted ? _ticks(max) : [floor, floor + range];
    for (final v in steps) {
      canvas.drawLine(Offset(left, y(v)), Offset(size.width, y(v)), grid);
      _label(canvas, yLabel(v), Offset(left - 6, y(v)), height);
    }

    final line = Path();
    for (final (i, p) in points.indexed) {
      i == 0 ? line.moveTo(x(p.dx), y(p.dy)) : line.lineTo(x(p.dx), y(p.dy));
    }
    if (inverted) {
      canvas.drawPath(
        Path.from(line)
          ..lineTo(x(points.last.dx), y(0))
          ..lineTo(x(points.first.dx), y(0))
          ..close(),
        Paint()..color = color.withValues(alpha: .14),
      );
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    for (final m in markers) {
      if (m.dx < 0 || m.dx > seconds) continue;
      _dot(canvas, Offset(x(m.dx), y(m.dy)), TimelineColors.text);
    }
    if (at case final at?) {
      canvas.drawLine(
        Offset(x(at), 0),
        Offset(x(at), height),
        Paint()
          ..color = TimelineColors.secondaryText
          ..strokeWidth = 1,
      );
      if (value case final value?) {
        _dot(canvas, Offset(x(at), y(value)), color);
      }
    }
    if (xLabel case final xLabel?) {
      for (final (i, t) in [0.0, seconds / 2, seconds].indexed) {
        final text = _text(xLabel(t));
        text.paint(
          canvas,
          Offset(
            (x(t) - text.width * i / 2).clamp(0, size.width - text.width),
            height + 4,
          ),
        );
      }
    }
  }

  void _dot(Canvas canvas, Offset center, Color fill) {
    canvas.drawCircle(center, 6, Paint()..color = TimelineColors.background);
    canvas.drawCircle(center, 4, Paint()..color = fill);
  }

  TextPainter _text(String text) => TextPainter(
    text: TextSpan(text: text, style: labelStyle),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout();

  void _label(Canvas canvas, String value, Offset anchor, double height) {
    final text = _text(value);
    text.paint(
      canvas,
      Offset(
        math.max(0, anchor.dx - text.width),
        (anchor.dy - text.height / 2).clamp(0, height - text.height),
      ),
    );
  }

  /// Round depths from the surface down, three to five of them.
  static List<double> _ticks(double max) {
    var step = 1.0;
    for (final candidate in const [1.0, 2.0, 5.0, 10.0, 20.0, 50.0]) {
      step = candidate;
      if (max / step <= 4) break;
    }
    return [for (var v = 0.0; v <= max; v += step) v];
  }

  @override
  bool shouldRepaint(_ProfilePainter old) =>
      old.at != at ||
      old.value != value ||
      old.points != points ||
      old.textScaler != textScaler ||
      old.labelStyle != labelStyle;
}
