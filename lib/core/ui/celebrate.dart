import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';

/// A short burst of confetti for big moments (Run 156): a question posted,
/// a group created, messages published. In the app's own colours (ink,
/// cream, gold, warm grey), about a second long, never in the way of taps,
/// and skipped entirely with reduced motion.
abstract final class Celebrate {
  /// Bursts from [at] (screen coordinates), or from the upper middle.
  static void burst(BuildContext context, {Offset? at}) {
    if (!Motion.entrancesAllowed(context)) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final size = MediaQuery.sizeOf(context);
    final origin = at ?? Offset(size.width / 2, size.height * 0.32);
    Haptics.decide();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Burst(
        origin: origin,
        onDone: () {
          if (entry.mounted) entry.remove();
        },
      ),
    );
    overlay.insert(entry);
  }
}

class _Burst extends StatefulWidget {
  const _Burst({required this.origin, required this.onDone});

  final Offset origin;
  final VoidCallback onDone;

  @override
  State<_Burst> createState() => _BurstState();
}

class _Particle {
  _Particle(math.Random r)
    : angle = -math.pi / 2 + (r.nextDouble() - 0.5) * math.pi * 1.5,
      speed = 260 + r.nextDouble() * 420,
      spin = (r.nextDouble() - 0.5) * 14,
      size = 4 + r.nextDouble() * 5,
      round = r.nextBool(),
      colour = r.nextInt(4),
      drift = (r.nextDouble() - 0.5) * 60;

  final double angle;
  final double speed;
  final double spin;
  final double size;
  final bool round;
  final int colour;
  final double drift;
}

class _BurstState extends State<_Burst> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..forward().whenComplete(widget.onDone);
  late final List<_Particle> _particles = List.generate(
    70,
    (i) => _Particle(math.Random(i * 7919 + 17)),
  );

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colours = [
      Brand.ink,
      const Color(0xFFE9DCC3), // cream
      const Color(0xFFC9A86A), // gold
      const Color(0xFF8A847A), // warm grey
    ];
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _t,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _BurstPainter(
              progress: _t.value,
              origin: widget.origin,
              particles: _particles,
              colours: colours,
            ),
          ),
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter({
    required this.progress,
    required this.origin,
    required this.particles,
    required this.colours,
  });

  final double progress;
  final Offset origin;
  final List<_Particle> particles;
  final List<Color> colours;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress * 1.3; // seconds
    final fade = progress < 0.7 ? 1.0 : (1 - (progress - 0.7) / 0.3);
    final paint = Paint();
    for (final p in particles) {
      // Thrown outwards, slowed by air, pulled down by gravity.
      final travel = p.speed * (1 - math.exp(-2.2 * t)) / 2.2;
      final x = origin.dx + math.cos(p.angle) * travel + p.drift * t;
      final y = origin.dy + math.sin(p.angle) * travel + 420 * t * t;
      paint.color = colours[p.colour].withValues(alpha: fade.clamp(0, 1));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.spin * t);
      if (p.round) {
        canvas.drawCircle(Offset.zero, p.size / 2, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.size,
              height: p.size * 0.5,
            ),
            const Radius.circular(1.5),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.progress != progress;
}
