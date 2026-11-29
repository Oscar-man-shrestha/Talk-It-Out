// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;

/// An image dropped on the page or pasted with Cmd/Ctrl+V (Run 143).
typedef DroppedImage = ({List<int> bytes, String filename});

/// Longest side after shrinking: sharp on any screen, small to upload.
const _maxSide = 2048;

/// Listens for images dropped onto the page or pasted, shrinks big ones
/// to JPEG, and hands them over. Returns a function that stops listening.
void Function() watchDroppedImages(void Function(DroppedImage image) onImage) {
  final subs = <StreamSubscription<dynamic>>[
    html.document.onDragOver.listen((e) {
      if (_hasFiles(e.dataTransfer)) e.preventDefault();
    }),
    html.document.onDrop.listen((e) {
      final files = e.dataTransfer.files;
      if (files == null || files.isEmpty) return;
      e.preventDefault();
      final image = files.firstWhere(
        (f) => f.type.startsWith('image/'),
        orElse: () => files.first,
      );
      if (image.type.startsWith('image/')) _read(image, onImage);
    }),
    html.document.onPaste.listen((e) {
      final items = e.clipboardData?.items;
      if (items == null) return;
      for (var i = 0; i < (items.length ?? 0); i++) {
        final item = items[i];
        if (item.kind == 'file' && (item.type ?? '').startsWith('image/')) {
          final file = item.getAsFile();
          if (file != null) {
            e.preventDefault();
            _read(file, onImage);
            return;
          }
        }
      }
    }),
  ];
  return () {
    for (final s in subs) {
      s.cancel();
    }
  };
}

bool _hasFiles(html.DataTransfer? transfer) =>
    transfer?.types?.contains('Files') ?? false;

void _read(html.File file, void Function(DroppedImage image) onImage) {
  final reader = html.FileReader();
  reader.onLoadEnd.listen((_) async {
    final dataUrl = reader.result as String?;
    if (dataUrl == null) return;
    final shrunk = await _shrink(dataUrl, file.type);
    final comma = shrunk.indexOf(',');
    if (comma < 0) return;
    final jpeg = shrunk.startsWith('data:image/jpeg');
    onImage((
      bytes: base64Decode(shrunk.substring(comma + 1)),
      filename: jpeg
          ? 'photo.jpg'
          : (file.type.contains('png') ? 'photo.png' : 'photo.webp'),
    ));
  });
  reader.readAsDataUrl(file);
}

/// Big photos are scaled down and saved as JPEG; small ones stay as they are.
Future<String> _shrink(String dataUrl, String type) async {
  final img = html.ImageElement(src: dataUrl);
  try {
    await img.onLoad.first.timeout(const Duration(seconds: 10));
  } catch (_) {
    return dataUrl;
  }
  final w = img.naturalWidth, h = img.naturalHeight;
  final big = w > _maxSide || h > _maxSide || dataUrl.length > 2 * 1024 * 1024;
  if (!big || w == 0 || h == 0) return dataUrl;
  final scale = w >= h ? _maxSide / w : _maxSide / h;
  final cw = (w * (scale < 1 ? scale : 1)).round();
  final ch = (h * (scale < 1 ? scale : 1)).round();
  final canvas = html.CanvasElement(width: cw, height: ch);
  canvas.context2D.drawImageScaled(img, 0, 0, cw, ch);
  return canvas.toDataUrl('image/jpeg', 0.85);
}
