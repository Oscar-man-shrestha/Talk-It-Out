import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';

/// Largest image the server accepts (API.md 49).
const maxChatImageBytes = 5 * 1024 * 1024;

/// A photo chosen in the composer, not yet uploaded.
typedef PickedImage = ({Uint8List bytes, String filename});

/// Opens the system picker. Returns null when cancelled; throws a
/// [RepositoryException] with a readable message for a bad file.
/// Picks a photo for a chat message (Run 143): the gallery or the camera
/// on phones, the file chooser on the web. Big photos are shrunk on the
/// device (longest side 2048 px, JPEG) so any phone photo uploads quickly
/// and stays under the 5 MB limit.
Future<PickedImage?> pickChatImage({
  ImageSource source = ImageSource.gallery,
}) async {
  final file = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2048,
    maxHeight: 2048,
    imageQuality: 85,
  );
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty) {
    throw const RepositoryException(
      code: 'validation',
      message: AppStrings.imageUnreadable,
    );
  }
  if (bytes.length > maxChatImageBytes) {
    throw const RepositoryException(
      code: 'file_too_large',
      message: 'Images must be 5 MB or smaller.',
    );
  }
  final name = file.name.toLowerCase();
  final ext = name.endsWith('.png')
      ? 'png'
      : name.endsWith('.webp')
      ? 'webp'
      : 'jpg';
  return (bytes: bytes, filename: 'photo.$ext');
}

/// Phones: choose the camera or the photo library. Web: the file chooser
/// (and drag-and-drop or paste, see watchDroppedImages).
Future<PickedImage?> pickChatImageFrom(BuildContext context) async {
  if (kIsWeb) return pickChatImage();
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: Brand.card,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.of(sheet).pop(ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from library'),
            onTap: () => Navigator.of(sheet).pop(ImageSource.gallery),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null) return null;
  return pickChatImage(source: source);
}

typedef AttachmentKey = ({String groupId, String attachmentId});

/// Image bytes, fetched with the signed-in session (the server only
/// serves an image to people allowed to see its message).
final attachmentBytesProvider = FutureProvider.family<Uint8List, AttachmentKey>(
  (ref, key) {
    return ref
        .watch(groupRepositoryProvider)
        .fetchAttachment(key.groupId, key.attachmentId);
  },
);

/// An image inside a chat bubble or review card. Tap to view full size.
class ChatImage extends ConsumerWidget {
  const ChatImage({
    required this.groupId,
    required this.attachmentId,
    this.maxHeight = 260,
    this.width,
    this.square = false,
    super.key,
  });

  /// No rounded corners of its own: the chat bubble clips the photo.
  final bool square;

  final String groupId;
  final String attachmentId;
  final double maxHeight;

  /// When set, the photo is shown Instagram-style (Run 153): this wide,
  /// keeping its own shape between 4:5 (portrait) and 1.91:1 (landscape),
  /// filling the frame. Otherwise it is fitted under [maxHeight].
  final double? width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = ref.watch(
      attachmentBytesProvider((groupId: groupId, attachmentId: attachmentId)),
    );
    final radius = square ? BorderRadius.zero : BorderRadius.circular(10);
    return ClipRRect(
      key: ValueKey('chat-image-$attachmentId'),
      borderRadius: radius,
      child: ConstrainedBox(
        constraints: width != null
            ? BoxConstraints.tightFor(width: width)
            : BoxConstraints(maxHeight: maxHeight, minWidth: 120),
        child: image.when(
          data: (bytes) => GestureDetector(
            onTap: () => _openViewer(context, bytes),
            child: width != null
                ? _FramedPhoto(bytes: bytes, width: width!)
                : TrueColors(
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const _ImagePlaceholder(),
                    ),
                  ),
          ),
          loading: () => SizedBox(
            height: width != null ? width! * 1.25 : 160,
            child: ColoredBox(
              color: Brand.muted,
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          ),
          error: (_, _) => const _ImagePlaceholder(),
        ),
      ),
    );
  }

  void _openViewer(BuildContext context, Uint8List bytes) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(child: TrueColors(child: Image.memory(bytes))),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton.filled(
                tooltip: 'Close',
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                onPressed: () => Navigator.of(ctx).pop(),
                icon: Icon(PhosphorIconsRegular.x, color: Brand.onAccent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 80,
      child: ColoredBox(
        color: Brand.muted,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image_outlined, size: 16, color: Brand.inkSoft),
              SizedBox(width: 6),
              Text(
                AppStrings.imageUnavailable,
                style: TextStyle(fontSize: 12, color: Brand.inkSoft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chosen photo above the message box, with what happens to it.
class PendingImagePreview extends StatelessWidget {
  const PendingImagePreview({
    required this.image,
    required this.anonymous,
    required this.onRemove,
    super.key,
  });

  final PickedImage image;
  final bool anonymous;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('pending-image'),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Brand.accentSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Brand.accentBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: TrueColors(
              child: Image.memory(
                image.bytes,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => SizedBox(
                  width: 56,
                  height: 56,
                  child: Icon(PhosphorIconsRegular.image, color: Brand.inkSoft),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Photo ready to send',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Brand.accentInk,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  anonymous
                      ? AppStrings.imagePrivacyAnonymous
                      : AppStrings.imagePrivacyNamed,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: Brand.accentInk,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('remove-pending-image'),
            tooltip: AppStrings.removeImage,
            visualDensity: VisualDensity.compact,
            onPressed: onRemove,
            icon: Icon(
              PhosphorIconsRegular.x,
              size: 18,
              color: Brand.accentInk,
            ),
          ),
        ],
      ),
    );
  }
}

/// A photo in a fixed 4:5 frame, never cropped: it fits inside, over a
/// blurred copy of itself.
class _FramedPhoto extends StatefulWidget {
  const _FramedPhoto({required this.bytes, required this.width});

  final Uint8List bytes;
  final double width;

  @override
  State<_FramedPhoto> createState() => _FramedPhotoState();
}

class _FramedPhotoState extends State<_FramedPhoto> {
  late final MemoryImage _image = MemoryImage(widget.bytes);
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener((info, _) {
    final w = info.image.width, h = info.image.height;
    if (mounted && w > 0 && h > 0) setState(() => _ratio = w / h);
  });

  /// Width / height; portrait 4:5 until the real size is known.
  double _ratio = 0.8;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream?.removeListener(_listener);
    _stream = _image.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Every photo gets the same 4:5 frame (Run 153, user request); the
    // whole photo fits inside it, and any space left is a blurred copy.
    const ratio = 0.8;
    final fits = (_ratio - ratio).abs() < 0.01;
    final photo = Image(
      image: _image,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const _ImagePlaceholder(),
    );
    return SizedBox(
      width: widget.width,
      height: widget.width / ratio,
      child: fits
          ? photo
          : Stack(
              fit: StackFit.expand,
              children: [
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: Image(
                    image: _image,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),
                const ColoredBox(color: Color(0x33000000)),
                photo,
              ],
            ),
    );
  }
}
