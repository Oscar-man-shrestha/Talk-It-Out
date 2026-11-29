import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/widgets/safe_image.dart';

/// Someone's profile photo, or their initials when they have none (Run 158).
/// Premium members get the story-style gradient ring, as in the feed. Used
/// wherever a named person appears: questions, answers, people lists.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    required this.name,
    this.url,
    this.size = 38,
    this.premium = false,
    super.key,
  });

  final String name;
  final String? url;
  final double size;
  final bool premium;

  static String initialsOf(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    return parts.isEmpty ? '?' : parts;
  }

  @override
  Widget build(BuildContext context) {
    final image = safeImageProvider(url);
    final ring = premium ? (size >= 32 ? 2.0 : 1.5) : 0.0;
    return Semantics(
      image: true,
      label: '$name, profile photo',
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(ring),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: premium ? SweepGradient(colors: Brand.ringGradient) : null,
        ),
        child: Container(
          padding: EdgeInsets.all(premium ? 1.5 : 0),
          decoration: BoxDecoration(shape: BoxShape.circle, color: Brand.card),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Brand.accent,
              image: image == null
                  ? null
                  : DecorationImage(
                      image: image,
                      fit: BoxFit.cover,
                      colorFilter: trueColorsFilter(context),
                    ),
            ),
            child: image == null
                ? Text(
                    initialsOf(name),
                    style: TextStyle(
                      color: Brand.onAccent,
                      fontWeight: FontWeight.w700,
                      fontSize: size * 0.36,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}
