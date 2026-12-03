import 'package:flutter/material.dart';

/// Architectural heritage-arch and compass emblem matching Android native splash art.
class NakshaCrest extends StatelessWidget {
  const NakshaCrest({
    super.key,
    this.size = 88,
    this.primaryColor,
    this.accentColor,
  });

  final double size;
  final Color? primaryColor;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = primaryColor ?? scheme.primary;
    final accent = accentColor ?? scheme.secondary;

    return Semantics(
      image: true,
      label: 'Naksha AI crest',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _NakshaCrestPainter(
            primary: primary,
            accent: accent,
          ),
        ),
      ),
    );
  }
}

class _NakshaCrestPainter extends CustomPainter {
  const _NakshaCrestPainter({
    required this.primary,
    required this.accent,
  });

  final Color primary;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 108.0;
    final center = Offset(54 * s, 54 * s);

    final ringPaint = Paint()
      ..color = primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * s;
    canvas.drawCircle(center, 32 * s, ringPaint);

    // Subtle secondary architectural hairlines.
    final subtleRing = Paint()
      ..color = primary.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0 * s;
    canvas.drawCircle(center, 38 * s, subtleRing);

    final archFill = Paint()
      ..color = primary
      ..style = PaintingStyle.fill;

    final arch = Path()
      ..moveTo(37 * s, 72 * s)
      ..lineTo(37 * s, 51 * s)
      ..cubicTo(37 * s, 40 * s, 44 * s, 33 * s, 54 * s, 30 * s)
      ..cubicTo(64 * s, 33 * s, 71 * s, 40 * s, 71 * s, 51 * s)
      ..lineTo(71 * s, 72 * s)
      ..lineTo(64 * s, 72 * s)
      ..lineTo(64 * s, 53 * s)
      ..cubicTo(64 * s, 46 * s, 59.5 * s, 41 * s, 54 * s, 39 * s)
      ..cubicTo(48.5 * s, 41 * s, 44 * s, 46 * s, 44 * s, 53 * s)
      ..lineTo(44 * s, 72 * s)
      ..close();
    canvas.drawPath(arch, archFill);

    final diamond = Path()
      ..moveTo(54 * s, 44 * s)
      ..lineTo(60 * s, 57 * s)
      ..lineTo(54 * s, 67 * s)
      ..lineTo(48 * s, 57 * s)
      ..close();
    canvas.drawPath(
      diamond,
      Paint()
        ..color = accent
        ..style = PaintingStyle.fill,
    );

    final plinthPaint = Paint()
      ..color = primary
      ..strokeWidth = 2.4 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(33 * s, 72 * s), Offset(75 * s, 72 * s), plinthPaint);
  }

  @override
  bool shouldRepaint(covariant _NakshaCrestPainter oldDelegate) {
    return oldDelegate.primary != primary || oldDelegate.accent != accent;
  }
}
