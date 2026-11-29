import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';

class SafeImage extends StatelessWidget {
  const SafeImage({
    required this.imageUrl,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.fallbackIcon = PhosphorIconsRegular.image,
    this.fallbackColor,
    super.key,
  });

  final String? imageUrl;
  final BoxFit fit;
  final double? width;
  final double? height;
  final IconData fallbackIcon;
  final Color? fallbackColor;

  @override
  Widget build(BuildContext context) => TrueColors(child: _image());

  Widget _image() {
    final url = imageUrl?.trim();
    if (url == null || url.isEmpty) {
      return _buildFallback();
    }

    if (url.startsWith('data:')) {
      try {
        final commaIndex = url.indexOf(',');
        if (commaIndex != -1) {
          final base64String = url.substring(commaIndex + 1);
          final Uint8List bytes = base64Decode(base64String);
          return Image.memory(
            bytes,
            fit: fit,
            width: width,
            height: height,
            errorBuilder: (ctx, err, stack) => _buildFallback(),
          );
        }
      } catch (_) {
        return _buildFallback();
      }
    }

    if (url.startsWith('http://') || url.startsWith('https://')) {
      return Image.network(
        url,
        fit: fit,
        width: width,
        height: height,
        errorBuilder: (ctx, err, stack) => _buildFallback(),
      );
    }

    return _buildFallback();
  }

  Widget _buildFallback() {
    return Container(
      width: width,
      height: height,
      color: fallbackColor ?? Brand.border,
      child: Center(
        child: Icon(
          fallbackIcon,
          size: (width != null && width! < 40) ? 18 : 28,
          color: Brand.inkSoft,
        ),
      ),
    );
  }
}

/// An image provider for a data URL or an http(s) URL, or null when the
/// URL is empty or unreadable. Used for round avatars painted as a
/// `DecorationImage` with `BoxFit.cover`, so the photo always fills the
/// whole circle (Run 148: no white strips at the sides).
ImageProvider? safeImageProvider(String? imageUrl) {
  final url = imageUrl?.trim();
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('data:')) {
    final comma = url.indexOf(',');
    if (comma == -1) return null;
    try {
      return MemoryImage(base64Decode(url.substring(comma + 1)));
    } on FormatException {
      return null;
    }
  }
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return NetworkImage(url);
  }
  return null;
}
