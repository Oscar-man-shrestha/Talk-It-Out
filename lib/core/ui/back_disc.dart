import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';

/// The round back button from the Stitch export (Run 132): a 40 px soft
/// grey disc with a hairline border and an arrow. Sits inside an
/// IconButton, so the tap target stays 48 px.
class BackDisc extends StatelessWidget {
  const BackDisc({this.icon = PhosphorIconsRegular.arrowLeft, super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Brand.soft,
        shape: BoxShape.circle,
        border: Border.all(color: Brand.border),
      ),
      child: Icon(icon, size: 18, color: Brand.ink),
    );
  }
}
