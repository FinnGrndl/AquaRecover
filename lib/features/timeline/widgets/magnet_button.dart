import 'package:flutter/cupertino.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/widgets/app_tooltip.dart';
import '../timeline_theme.dart';

/// CapCut's magnet: when on, the clips on every video and audio track stay
/// end to end. Filled with the accent colour while on.
class MagnetButton extends StatelessWidget {
  const MagnetButton({super.key, required this.on, required this.onPressed});

  final bool on;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppTooltip(
      message: on ? l10n.magnetOn : l10n.magnetOff,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        onTap: onPressed,
        toggled: on,
        label: l10n.magnetLabel,
        hint: on ? l10n.magnetOn : l10n.magnetOff,
        excludeSemantics: true,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: onPressed,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: on ? TimelineColors.accent : TimelineColors.fill,
              shape: BoxShape.circle,
            ),
            child: CustomPaint(
              painter: _MagnetPainter(
                on ? CupertinoColors.white : TimelineColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A horseshoe magnet opening downwards, with light tips.
class _MagnetPainter extends CustomPainter {
  const _MagnetPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const r = 6.5, w = 4.0, leg = 5.0;
    final body = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    final top = c.dy - 3;
    final path = Path()
      ..moveTo(c.dx - r, top + leg)
      ..lineTo(c.dx - r, top)
      ..arcToPoint(Offset(c.dx + r, top), radius: const Radius.circular(r))
      ..lineTo(c.dx + r, top + leg);
    canvas.drawPath(path, body);
    final tips = Paint()..color = color.withValues(alpha: .55);
    for (final x in [c.dx - r, c.dx + r]) {
      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, top + leg + 2), width: w, height: 3),
        tips,
      );
    }
  }

  @override
  bool shouldRepaint(_MagnetPainter oldDelegate) => oldDelegate.color != color;
}
