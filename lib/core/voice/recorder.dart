import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:record/record.dart';
import 'package:talk_it_out/core/voice/recorder_path_stub.dart'
    if (dart.library.io) 'package:talk_it_out/core/voice/recorder_path_io.dart';

/// A finished recording, ready to upload.
typedef Recording = ({Uint8List bytes, String filename});

/// Voice typing (Run 143): the microphone records, and the server's local
/// Whisper model turns it into text. It works in every browser (Brave and
/// Firefox included) and on phones. Nothing is kept after transcribing.
abstract class VoiceRecorder {
  /// Asks for the microphone the first time; false when refused or absent.
  Future<bool> ready();

  Future<void> start();

  /// Loudness from 0 to 1 while recording, for the animation.
  Stream<double> levels();

  /// Stops and returns the audio (null when nothing was recorded).
  Future<Recording?> stop();

  Future<void> cancel();

  Future<void> dispose();
}

class MicRecorder implements VoiceRecorder {
  final _recorder = AudioRecorder();
  String _ext = 'webm';
  String _path = '';

  @override
  Future<bool> ready() async {
    try {
      return await _recorder.hasPermission();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> start() async {
    // The best format each platform records well; Whisper reads them all.
    final encoders = kIsWeb
        ? [
            (AudioEncoder.opus, 'webm'),
            (AudioEncoder.aacLc, 'm4a'),
            (AudioEncoder.wav, 'wav'),
          ]
        : [(AudioEncoder.aacLc, 'm4a'), (AudioEncoder.wav, 'wav')];
    var encoder = encoders.last;
    for (final candidate in encoders) {
      if (await _recorder.isEncoderSupported(candidate.$1)) {
        encoder = candidate;
        break;
      }
    }
    _ext = encoder.$2;
    _path = recordingPath(_ext);
    await _recorder.start(
      RecordConfig(
        encoder: encoder.$1,
        numChannels: 1,
        sampleRate: 16000,
        bitRate: 48000,
        echoCancel: true,
        noiseSuppress: true,
        autoGain: true,
      ),
      path: _path,
    );
  }

  @override
  Stream<double> levels() => _recorder
      .onAmplitudeChanged(const Duration(milliseconds: 120))
      // dBFS: about -60 (quiet) to 0 (loud).
      .map((a) => ((a.current + 50) / 50).clamp(0.0, 1.0));

  @override
  Future<Recording?> stop() async {
    final where = await _recorder.stop();
    if (where == null || where.isEmpty) return null;
    final bytes = await XFile(where).readAsBytes();
    await deleteRecording(where);
    if (bytes.isEmpty) return null;
    return (bytes: bytes, filename: 'voice.$_ext');
  }

  @override
  Future<void> cancel() async {
    try {
      await _recorder.cancel();
    } catch (_) {}
  }

  @override
  Future<void> dispose() => _recorder.dispose();
}

/// Makes a recorder for each voice-typing sheet; the sheet owns it and
/// disposes it when it closes.
final voiceRecorderFactoryProvider = Provider<VoiceRecorder Function()>(
  (ref) => MicRecorder.new,
);
