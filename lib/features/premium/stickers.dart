import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';

/// Premium sticker packs (Run 149, `API.md` 90). A sticker is sent as the
/// text `:sticker:pack.id:` so it travels through the normal comment
/// API and its safety checks; the app draws it as a die-cut sticker: a
/// glossy gradient badge, a thick white outline, a soft shadow and a small
/// tilt, gently bobbing where motion is allowed.
class StickerDef {
  const StickerDef(this.id, this.emoji, this.caption, this.colors);

  final String id;
  final String emoji;
  final String caption;
  final List<Color> colors;
}

class StickerPack {
  const StickerPack(this.id, this.name, this.stickers);

  final String id;
  final String name;
  final List<StickerDef> stickers;
}

const stickerPacks = <StickerPack>[
  StickerPack('campus', 'Campus life', [
    StickerDef('exam', '📚', 'Exam mode', [
      Color(0xFF6366F1),
      Color(0xFF8B5CF6),
    ]),
    StickerDef('coffee', '☕', 'Need coffee', [
      Color(0xFF92400E),
      Color(0xFFD97706),
    ]),
    StickerDef('grad', '🎓', 'Graduated!', [
      Color(0xFF0EA5E9),
      Color(0xFF6366F1),
    ]),
    StickerDef('allnighter', '🌙', 'All-nighter', [
      Color(0xFF1E1B4B),
      Color(0xFF4338CA),
    ]),
    StickerDef('placed', '🎉', 'Placed!', [
      Color(0xFFEC4899),
      Color(0xFFF59E0B),
    ]),
    StickerDef('attendance', '🙋', '75% please', [
      Color(0xFF14B8A6),
      Color(0xFF0EA5E9),
    ]),
  ]),
  StickerPack('dev', 'Dev life', [
    StickerDef('feature', '🐛', "It's a feature", [
      Color(0xFF16A34A),
      Color(0xFF65A30D),
    ]),
    StickerDef('shipped', '🚀', 'Shipped!', [
      Color(0xFFF97316),
      Color(0xFFEF4444),
    ]),
    StickerDef('mymachine', '💻', 'Works on my machine', [
      Color(0xFF334155),
      Color(0xFF0F172A),
    ]),
    StickerDef('merge', '✅', 'LGTM', [Color(0xFF22C55E), Color(0xFF15803D)]),
    StickerDef('prod', '🔥', 'Prod is on fire', [
      Color(0xFFDC2626),
      Color(0xFFF59E0B),
    ]),
    StickerDef('debug', '🧠', 'Big brain', [
      Color(0xFFDB2777),
      Color(0xFF7C3AED),
    ]),
  ]),
  StickerPack('vibes', 'Good vibes', [
    StickerDef('collab', '🤝', "Let's collab", [
      Color(0xFF2563EB),
      Color(0xFF06B6D4),
    ]),
    StickerDef('respect', '🙌', 'Respect', [
      Color(0xFFF59E0B),
      Color(0xFFEAB308),
    ]),
    StickerDef('yougot', '🫶', 'You got this', [
      Color(0xFFE11D48),
      Color(0xFFF472B6),
    ]),
    StickerDef('keepgoing', '💪', 'Keep going', [
      Color(0xFF7C3AED),
      Color(0xFF2563EB),
    ]),
    StickerDef('thanks', '🙏', 'Thank you!', [
      Color(0xFF0D9488),
      Color(0xFF22C55E),
    ]),
    StickerDef('mind', '🤯', 'Mind blown', [
      Color(0xFFEA580C),
      Color(0xFFDB2777),
    ]),
  ]),
];

final _token = RegExp(r'^:sticker:([a-z]+)\.([a-z0-9]+):$');

/// The text that sends [sticker] from [pack].
String stickerToken(StickerPack pack, StickerDef sticker) =>
    ':sticker:${pack.id}.${sticker.id}:';

/// The sticker a comment's text stands for, or null for ordinary text.
StickerDef? stickerFromText(String text) {
  final m = _token.firstMatch(text.trim());
  if (m == null) return null;
  for (final pack in stickerPacks) {
    if (pack.id != m[1]) continue;
    for (final s in pack.stickers) {
      if (s.id == m[2]) return s;
    }
  }
  return null;
}

/// One die-cut sticker.
class StickerView extends StatefulWidget {
  const StickerView({super.key, required this.sticker, this.size = 120});

  final StickerDef sticker;
  final double size;

  @override
  State<StickerView> createState() => _StickerViewState();
}

class _StickerViewState extends State<StickerView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bob = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.ambientAllowed(context)) {
      if (!_bob.isAnimating) _bob.repeat(reverse: true);
    } else {
      _bob.stop();
    }
  }

  @override
  void dispose() {
    _bob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sticker;
    final size = widget.size;
    final tilt = ((s.id.hashCode % 9) - 4) * math.pi / 180;
    // Stickers keep their colours in dark mode.
    // A sticker is a picture: its caption does not grow with text size.
    return MediaQuery.withNoTextScaling(
      child: TrueColors(
        child: Semantics(
          label: 'Sticker: ${s.caption}',
          child: AnimatedBuilder(
            animation: _bob,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, -3 * Curves.easeInOut.transform(_bob.value)),
              child: Transform.rotate(angle: tilt, child: child),
            ),
            child: Container(
              width: size,
              height: size,
              padding: EdgeInsets.all(size * 0.045),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(size * 0.28),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 14,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(size * 0.24),
                  gradient: LinearGradient(
                    colors: s.colors,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Stack(
                  children: [
                    // Gloss.
                    Positioned(
                      left: size * 0.08,
                      right: size * 0.08,
                      top: size * 0.05,
                      height: size * 0.3,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(size),
                          gradient: const LinearGradient(
                            colors: [Color(0x66FFFFFF), Color(0x00FFFFFF)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            s.emoji,
                            style: TextStyle(
                              fontSize: size * 0.36,
                              height: 1.1,
                            ),
                          ),
                          SizedBox(height: size * 0.03),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: size * 0.06,
                            ),
                            child: Text(
                              s.caption,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: size * 0.105,
                                height: 1.1,
                                shadows: const [
                                  Shadow(
                                    color: Color(0x55000000),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pick a sticker (Premium). Returns the token to send, or null.
Future<String?> showStickerPicker(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => DefaultTabController(
      length: stickerPacks.length,
      child: SizedBox(
        key: const ValueKey('sticker-picker'),
        height: MediaQuery.sizeOf(ctx).height * 0.55,
        child: Column(
          children: [
            const Text(
              'Premium stickers',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            TabBar(
              isScrollable: true,
              labelColor: Brand.ink,
              indicatorColor: Brand.ink,
              tabs: [for (final p in stickerPacks) Tab(text: p.name)],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  for (final pack in stickerPacks)
                    GridView.count(
                      padding: const EdgeInsets.all(16),
                      crossAxisCount: 3,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      children: [
                        for (final s in pack.stickers)
                          InkWell(
                            key: ValueKey('sticker-${pack.id}-${s.id}'),
                            borderRadius: BorderRadius.circular(24),
                            onTap: () =>
                                Navigator.of(ctx).pop(stickerToken(pack, s)),
                            child: Center(
                              child: StickerView(sticker: s, size: 92),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
