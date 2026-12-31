import 'dart:math';

import 'package:material_ui/material_ui.dart';

const ink = Color(0xFF17233C);
const muted = Color(0xFF56617A);
const ground = Color(0xFFF3F5FA);
const track = Color(0xFFE1E6F0);
const success = Color(0xFF1B7F46);
const danger = Color(0xFFB9331F);

/// One colour per course, all dark enough for white text.
const _accents = [
  Color(0xFF3D4FD1), Color(0xFFC23C26), Color(0xFF0B746F),
  Color(0xFF8A3B8F), Color(0xFF9A5200), Color(0xFF2C6E3A),
];

Color accentOf(int courseId) => _accents[courseId % _accents.length];

String hexOf(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

ThemeData buildTheme([Color accent = const Color(0xFF3D4FD1)]) {
  final scheme = ColorScheme.fromSeed(seedColor: accent)
      .copyWith(primary: accent, onPrimary: Colors.white, surface: ground, onSurface: ink, error: danger);
  final base = ThemeData(colorScheme: scheme, fontFamily: 'BeVietnamPro', scaffoldBackgroundColor: ground);
  return base.copyWith(
    // the styles below carry no family of their own
    textTheme: base.textTheme.copyWith(
      headlineMedium: const TextStyle(fontSize: 28, height: 1.25, fontWeight: FontWeight.w700, color: ink),
      titleLarge: const TextStyle(fontSize: 21, height: 1.35, fontWeight: FontWeight.w700, color: ink),
      titleMedium: const TextStyle(fontSize: 16, height: 1.4, fontWeight: FontWeight.w600, color: ink),
      bodyLarge: const TextStyle(letterSpacing: 0, fontSize: 16, height: 1.5, color: ink),
      bodyMedium: const TextStyle(letterSpacing: 0, fontSize: 14, height: 1.45, color: muted),
    ).apply(fontFamily: 'BeVietnamPro'),
    appBarTheme: const AppBarTheme(
      backgroundColor: ground,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 17, fontWeight: FontWeight.w600, color: ink),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      // not an outline: its label would sit across the edge of the field
      border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: ink),
  );
}

/// Progress ring; what it holds sits in the middle.
class Ring extends StatelessWidget {
  const Ring(this.value, {super.key, required this.color, required this.child, this.size = 64, this.back = track});
  final double value;
  final Color color;
  final Color back;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0, 1)),
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, shown, _) => SizedBox.square(
          dimension: size,
          child: CustomPaint(painter: _RingPainter(shown, color, back, size / 9), child: Center(child: child)),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.back, this.width);
  final double value;
  final Color color;
  final Color back;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final area = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(area, 0, 2 * pi, false, paint..color = back);
    if (value > 0) canvas.drawArc(area, -pi / 2, 2 * pi * value, false, paint..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color;
}

/// Coloured panel with the ring motif of the app, cut by its edge.
class AccentPanel extends StatelessWidget {
  const AccentPanel({super.key, required this.color, required this.child, this.motif = true});
  final Color color;
  final Widget child;
  final bool motif;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: ColoredBox(color: color, child: CustomPaint(painter: motif ? _Motif() : null, child: child)),
      );
}

class _Motif extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width - 24, 12);
    final paint = Paint()..style = PaintingStyle.stroke;
    for (final (index, radius) in [54.0, 96.0, 138.0].indexed) {
      paint
        ..strokeWidth = 20
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.13 - index * 0.03);
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), pi * (0.45 + index * 0.12), pi * 0.8, false, paint);
    }
  }

  @override
  bool shouldRepaint(_Motif old) => false;
}
