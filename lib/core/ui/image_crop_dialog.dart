import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:flutter/rendering.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';

/// Lets the person move and zoom a picked photo inside a frame, then
/// returns the framed part as a PNG data URL (Run 147). `aspect` is
/// width / height: 1 for an avatar (shown with a round guide), 3 for a
/// cover. Returns null when they cancel or the image cannot be read.
///
/// Built on InteractiveViewer and RepaintBoundary, so it needs no extra
/// package and works the same on web and on phones.
Future<String?> cropImageDataUrl(
  BuildContext context,
  String dataUrl, {
  double aspect = 1,
  bool round = false,
  int outputWidth = 512,
}) async {
  final Uint8List bytes;
  try {
    bytes = UriData.parse(dataUrl).contentAsBytes();
  } on FormatException {
    return null;
  }
  final ui.Image image;
  try {
    image = await decodeImageFromList(bytes);
  } on Object {
    return null;
  }
  if (!context.mounted) return null;
  return showDialog<String>(
    context: context,
    builder: (_) => _CropDialog(
      bytes: bytes,
      imageSize: Size(image.width.toDouble(), image.height.toDouble()),
      aspect: aspect,
      round: round,
      outputWidth: outputWidth,
    ),
  );
}

class _CropDialog extends StatefulWidget {
  const _CropDialog({
    required this.bytes,
    required this.imageSize,
    required this.aspect,
    required this.round,
    required this.outputWidth,
  });

  final Uint8List bytes;
  final Size imageSize;
  final double aspect;
  final bool round;
  final int outputWidth;

  @override
  State<_CropDialog> createState() => _CropDialogState();
}

class _CropDialogState extends State<_CropDialog> {
  final _boundary = GlobalKey();
  final _ctrl = TransformationController();
  Size _frame = Size.zero;
  Size _content = Size.zero;
  double _zoom = 1;
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// Sizes the photo to cover the frame and centres it, once per frame size.
  void _layout(Size frame) {
    if (frame == _frame) return;
    _frame = frame;
    final s = math.max(
      frame.width / widget.imageSize.width,
      frame.height / widget.imageSize.height,
    );
    _content = Size(widget.imageSize.width * s, widget.imageSize.height * s);
    _zoom = 1;
    _ctrl.value = Matrix4.translationValues(
      -(_content.width - frame.width) / 2,
      -(_content.height - frame.height) / 2,
      0,
    );
  }

  /// Zooms around the centre of the frame, keeping the frame covered.
  void _setZoom(double z) {
    final m = _ctrl.value;
    final scale = m.getMaxScaleOnAxis();
    final tx = m.getTranslation().x;
    final ty = m.getTranslation().y;
    final cx = (_frame.width / 2 - tx) / scale;
    final cy = (_frame.height / 2 - ty) / scale;
    var nx = _frame.width / 2 - cx * z;
    var ny = _frame.height / 2 - cy * z;
    nx = nx.clamp(_frame.width - _content.width * z, 0).toDouble();
    ny = ny.clamp(_frame.height - _content.height * z, 0).toDouble();
    _ctrl.value = Matrix4.translationValues(nx, ny, 0)
      ..multiply(Matrix4.diagonal3Values(z, z, 1));
    setState(() => _zoom = z);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final ro = _boundary.currentContext?.findRenderObject();
      if (ro is! RenderRepaintBoundary) return;
      final shot = await ro.toImage(
        pixelRatio: widget.outputWidth / _frame.width,
      );
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      shot.dispose();
      if (png == null || !mounted) return;
      final b64 = base64Encode(png.buffer.asUint8List());
      Navigator.of(context).pop('data:image/png;base64,$b64');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(screen.width - 64, widget.aspect > 1.5 ? 560 : 340);
    final frame = Size(width.toDouble(), width / widget.aspect);
    _layout(frame);
    return Dialog(
      key: const ValueKey('crop-dialog'),
      backgroundColor: Brand.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Crop photo',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Brand.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Drag to move. Pinch, scroll or use the slider to zoom.',
              style: TextStyle(fontSize: 13, color: Brand.inkSoft),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox.fromSize(
                size: frame,
                // True colours in dark mode, outside the captured area so
                // the saved photo is never inverted.
                child: Stack(
                  children: [
                    TrueColors(
                      child: RepaintBoundary(
                        key: _boundary,
                        child: ClipRect(
                          child: InteractiveViewer(
                            transformationController: _ctrl,
                            constrained: false,
                            boundaryMargin: EdgeInsets.zero,
                            minScale: 1,
                            maxScale: 5,
                            onInteractionEnd: (_) => setState(
                              () => _zoom = _ctrl.value.getMaxScaleOnAxis(),
                            ),
                            child: Image.memory(
                              widget.bytes,
                              width: _content.width,
                              height: _content.height,
                              fit: BoxFit.fill,
                              gaplessPlayback: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (widget.round)
                      const Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(painter: _RoundGuide()),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(PhosphorIconsRegular.crop, size: 18, color: Brand.inkSoft),
                Expanded(
                  child: Slider(
                    key: const ValueKey('crop-zoom'),
                    value: _zoom.clamp(1, 5).toDouble(),
                    min: 1,
                    max: 5,
                    activeColor: Brand.accent,
                    semanticFormatterCallback: (v) =>
                        'Zoom ${v.toStringAsFixed(1)} times',
                    onChanged: _setZoom,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const ValueKey('crop-cancel'),
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('crop-save'),
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'Saving…' : 'Use photo'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Dims everything outside the circle an avatar will show.
class _RoundGuide extends CustomPainter {
  const _RoundGuide();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final hole = Path()..addOval(r.deflate(2));
    final shade = Path.combine(
      PathOperation.difference,
      Path()..addRect(r),
      hole,
    );
    canvas.drawPath(shade, Paint()..color = const Color(0x8C000000));
    canvas.drawPath(
      hole,
      Paint()
        ..color = Brand.card
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
