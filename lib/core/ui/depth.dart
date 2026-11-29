import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';

/// Depth and movement for the app (Run 152), the Flutter counterpart of
/// the website's three.js / GSAP feel:
///
///   - [Tilt3D]: cards lean toward the pointer in 3D, with a soft light
///     that follows it, and spring back when it leaves;
///   - [DriftingLight]: two slow, blurred glows that drift behind headers;
///   - [DepthPageTransitionsBuilder]: pages arrive with a small 3D lift.
///
/// All of it respects reduced motion, and nothing loops in widget tests.

/// Leans its child toward the pointer in 3D (mouse and trackpad), with a
/// moving highlight. On touch it presses in slightly.
class Tilt3D extends StatefulWidget {
  const Tilt3D({
    required this.child,
    this.maxAngle = 0.06,
    this.radius = 20,
    super.key,
  });

  final Widget child;

  /// Largest lean, in radians (about 3.5 degrees by default).
  final double maxAngle;

  /// Corner radius for the highlight.
  final double radius;

  @override
  State<Tilt3D> createState() => _Tilt3DState();
}

class _Tilt3DState extends State<Tilt3D> {
  Offset _at = Offset.zero; // -1..1 in both axes
  var _hover = false;
  var _down = false;

  void _move(Offset local, Size size) {
    if (size.isEmpty) return;
    setState(() {
      _hover = true;
      _at = Offset(
        (local.dx / size.width * 2 - 1).clamp(-1, 1),
        (local.dy / size.height * 2 - 1).clamp(-1, 1),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!Motion.entrancesAllowed(context)) return widget.child;
    final target = _hover ? _at : Offset.zero;
    return MouseRegion(
      onHover: (e) => _move(e.localPosition, context.size ?? Size.zero),
      onExit: (_) => setState(() {
        _hover = false;
        _at = Offset.zero;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: TweenAnimationBuilder<Offset>(
          tween: Tween(end: target),
          duration: Duration(milliseconds: _hover ? 120 : 420),
          curve: _hover ? Curves.easeOut : Curves.elasticOut,
          builder: (context, at, child) {
            final m = Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateX(-at.dy * widget.maxAngle)
              ..rotateY(at.dx * widget.maxAngle);
            final lift = _hover ? 1.012 : 1.0;
            final press = _down ? 0.985 : 1.0;
            return Transform(
              alignment: Alignment.center,
              transform: m..scaleByDouble(lift * press, lift * press, 1, 1),
              child: Stack(
                children: [
                  child!,
                  // Always in the tree (stable layout and semantics); it
                  // only shows while the pointer is over the card.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(widget.radius),
                          gradient: RadialGradient(
                            center: Alignment(at.dx, at.dy),
                            radius: 0.9,
                            colors: [
                              (Brand.dark
                                      ? const Color(0xFFF1ECE2)
                                      : const Color(0xFFFFFFFF))
                                  .withValues(alpha: Brand.dark ? 0.07 : 0.35),
                              const Color(0x00FFFFFF),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Two slow, blurred glows drifting behind [child] (headers, heroes).
/// Static where motion is not allowed.
class DriftingLight extends StatefulWidget {
  const DriftingLight({required this.child, super.key});

  final Widget child;

  @override
  State<DriftingLight> createState() => _DriftingLightState();
}

class _DriftingLightState extends State<DriftingLight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.ambientAllowed(context)) {
      if (!_t.isAnimating) _t.repeat();
    } else {
      _t.stop();
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _t,
                builder: (context, _) =>
                    CustomPaint(painter: _GlowPainter(_t.value, Brand.dark)),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.t, this.dark);

  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final a = t * 2 * math.pi;
    void glow(Offset c, double r, Color color) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    final cream = dark ? const Color(0x2EF1E3C8) : const Color(0x66F3E7D3);
    final grey = dark ? const Color(0x22FFFFFF) : const Color(0x40D4D4D8);
    glow(
      Offset(
        size.width * (0.78 + 0.12 * math.cos(a)),
        size.height * (0.2 + 0.35 * math.sin(a)),
      ),
      size.height * 1.4,
      cream,
    );
    glow(
      Offset(
        size.width * (0.35 + 0.15 * math.sin(a * 0.7)),
        size.height * (0.9 + 0.3 * math.cos(a * 1.3)),
      ),
      size.height * 1.1,
      grey,
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.t != t || old.dark != dark;
}

/// Pages arrive with a small 3D lift (and leave by sinking back), instead
/// of a flat slide.
class DepthPageTransitionsBuilder extends PageTransitionsBuilder {
  const DepthPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final enter = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final behind = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
    );
    return AnimatedBuilder(
      animation: Listenable.merge([enter, behind]),
      child: child,
      builder: (context, child) {
        final e = enter.value;
        final b = behind.value;
        final m = Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..translateByDouble(0, 28 * (1 - e), 0, 1)
          ..rotateX(0.06 * (1 - e))
          ..scaleByDouble(
            (0.96 + 0.04 * e) * (1 - 0.03 * b),
            (0.96 + 0.04 * e) * (1 - 0.03 * b),
            1,
            1,
          );
        return Opacity(
          opacity: (e * (1 - 0.35 * b)).clamp(0, 1),
          child: Transform(
            alignment: Alignment.topCenter,
            transform: m,
            child: child,
          ),
        );
      },
    );
  }
}
