import 'dart:io';

/// Phones and desktop: a temporary file, deleted after it is read.
String recordingPath(String extension) =>
    '${Directory.systemTemp.path}/tio_voice_${DateTime.now().microsecondsSinceEpoch}.$extension';

Future<void> deleteRecording(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}
