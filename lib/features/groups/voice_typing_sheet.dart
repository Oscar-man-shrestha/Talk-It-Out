import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/core/voice/recorder.dart';
import 'package:talk_it_out/core/voice/transcript_cleanup.dart';

/// Languages offered for voice typing (null = detect automatically).
const voiceLanguages = <(String?, String)>[
  (null, 'Auto'),
  ('en', 'English'),
  ('hi', 'हिन्दी'),
  ('ta', 'தமிழ்'),
  ('te', 'తెలుగు'),
  ('bn', 'বাংলা'),
  ('mr', 'मराठी'),
  ('kn', 'ಕನ್ನಡ'),
  ('ml', 'മലയാളം'),
  ('ne', 'नेपाली'),
];

/// Longest recording; it stops on its own after this.
const maxVoiceSeconds = 120;

/// The last language picked, kept while the app is open (Run 149).
final voiceLanguageProvider = NotifierProvider<_VoiceLanguage, String?>(
  _VoiceLanguage.new,
);

/// Device storage for voice choices (Run 154). Tests override it with null.
final voicePrefsStorageProvider = Provider<FlutterSecureStorage?>(
  (ref) => const FlutterSecureStorage(),
);

/// The language picked for voice typing, remembered on this device (null:
/// detect automatically).
class _VoiceLanguage extends Notifier<String?> {
  static const _key = 'voice_language';

  @override
  String? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    try {
      final raw = await ref.read(voicePrefsStorageProvider)?.read(key: _key);
      if (raw != null && raw.isNotEmpty) state = raw == 'auto' ? null : raw;
    } catch (_) {
      // Unreadable storage: detect automatically.
    }
  }

  void set(String? id) {
    state = id;
    // Kept for this session if the device storage is unavailable.
    ref
        .read(voicePrefsStorageProvider)
        ?.write(key: _key, value: id ?? 'auto')
        .then((_) {}, onError: (_) {});
  }
}

/// Languages this person spoke recently, most recent first (Run 154). Sent
/// as hints so the server tells close languages apart.
final voiceRecentProvider = NotifierProvider<_VoiceRecent, List<String>>(
  _VoiceRecent.new,
);

class _VoiceRecent extends Notifier<List<String>> {
  static const _key = 'voice_recent';

  @override
  List<String> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    try {
      final raw = await ref.read(voicePrefsStorageProvider)?.read(key: _key);
      if (raw != null && raw.isNotEmpty) state = raw.split(',');
    } catch (_) {
      // Unreadable storage: no hints.
    }
  }

  void used(String language) {
    state = [language, ...state.where((l) => l != language)].take(3).toList();
    // Kept for this session if the device storage is unavailable.
    ref
        .read(voicePrefsStorageProvider)
        ?.write(key: _key, value: state.join(','))
        .then((_) {}, onError: (_) {});
  }
}

/// Whether recording stops by itself when you pause (Run 149).
final voiceAutoStopProvider = NotifierProvider<_VoiceAutoStop, bool>(
  _VoiceAutoStop.new,
);

class _VoiceAutoStop extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool on) => state = on;
}

/// Seconds of quiet after speaking that end the recording.
const _quietSeconds = 2.5;

/// Below this input level counts as quiet (0 to 1).
const _quietLevel = 0.08;

/// Voice typing (Run 143): record, the server's Whisper model writes it
/// down, and the words go into the message box to be checked and sent the
/// normal way. Returns null when cancelled. Nothing is sent from here: the
/// anonymity choice and Send stay in the composer (hard rule 7).
Future<String?> showVoiceTyping(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Brand.card,
    builder: (_) => const _VoiceTypingSheet(),
  );
}

enum _Phase { starting, recording, transcribing, done, unavailable, error }

class _VoiceTypingSheet extends ConsumerStatefulWidget {
  const _VoiceTypingSheet();

  @override
  ConsumerState<_VoiceTypingSheet> createState() => _VoiceTypingSheetState();
}

class _VoiceTypingSheetState extends ConsumerState<_VoiceTypingSheet>
    with SingleTickerProviderStateMixin {
  late final VoiceRecorder _recorder;
  late final AnimationController _pulse;
  final _words = TextEditingController();
  StreamSubscription<double>? _levelSub;
  Timer? _clock;
  var _phase = _Phase.starting;
  var _level = 0.0;
  var _seconds = 0;
  String? _error;
  String? _language;
  var _closed = false;

  /// The last recording, kept in memory only so it can be read again in
  /// another language (never stored or sent anywhere else).
  ({List<int> bytes, String filename})? _lastRecording;

  /// The text before the last recording was added, for re-reading it.
  String _beforeLast = '';

  /// The language the server wrote the last recording in, and whether it
  /// picked it automatically.
  String? _heardAs;
  var _autoDetected = false;

  /// Recent input levels for the live waveform.
  final _bars = List<double>.filled(28, 0);
  var _heardSpeech = false;
  var _quietFor = 0.0;
  DateTime? _lastLevelAt;

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(voiceRecorderFactoryProvider)();
    _language = ref.read(voiceLanguageProvider);
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    unawaited(_record());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Endless motion only where allowed (never in widget tests).
    if (Motion.ambientAllowed(context)) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _clock?.cancel();
    unawaited(_levelSub?.cancel());
    final recorder = _recorder;
    unawaited(() async {
      if (_phase == _Phase.recording) await recorder.cancel();
      await recorder.dispose();
    }());
    _pulse.dispose();
    _words.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) {
    if (!_closed) setState(change);
  }

  Future<void> _record() async {
    _set(() {
      _phase = _Phase.starting;
      _error = null;
      _seconds = 0;
      _level = 0;
      _heardSpeech = false;
      _quietFor = 0;
      _lastLevelAt = null;
      _bars.fillRange(0, _bars.length, 0);
    });
    if (!await _recorder.ready()) {
      _set(() => _phase = _Phase.unavailable);
      return;
    }
    try {
      await _recorder.start();
    } catch (_) {
      _set(() => _phase = _Phase.unavailable);
      return;
    }
    if (_closed) {
      unawaited(_recorder.cancel());
      return;
    }
    _levelSub = _recorder.levels().listen(_onLevel);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      _set(() => _seconds++);
      if (_seconds >= maxVoiceSeconds) unawaited(_finish());
    });
    _set(() => _phase = _Phase.recording);
  }

  /// Live level: drives the waveform, and stops after a pause in speech
  /// when auto-stop is on.
  void _onLevel(double l) {
    final now = DateTime.now();
    final dt = _lastLevelAt == null
        ? 0.0
        : now.difference(_lastLevelAt!).inMilliseconds / 1000;
    _lastLevelAt = now;
    _set(() {
      _level = l;
      _bars
        ..removeAt(0)
        ..add(l.clamp(0, 1));
    });
    if (l > _quietLevel * 2) {
      _heardSpeech = true;
      _quietFor = 0;
    } else if (_heardSpeech && l < _quietLevel) {
      _quietFor += dt;
      if (_quietFor >= _quietSeconds &&
          ref.read(voiceAutoStopProvider) &&
          _phase == _Phase.recording) {
        unawaited(_finish());
      }
    }
  }

  /// Sends the last recording to be written down in [language] (null:
  /// detect), with this person's recent languages as hints.
  Future<void> _read(String? language) async {
    final rec = _lastRecording;
    if (rec == null) return;
    final transcript = await ref
        .read(assistRepositoryProvider)
        .transcribe(
          Uint8List.fromList(rec.bytes),
          filename: rec.filename,
          language: language,
          hints: ref.read(voiceRecentProvider),
        );
    if (transcript.text.isEmpty) {
      _set(() {
        _phase = _Phase.error;
        _error = AppStrings.voiceNothingHeard;
      });
      return;
    }
    final heard = transcript.language;
    if (heard != null) ref.read(voiceRecentProvider.notifier).used(heard);
    final words = cleanTranscript(transcript.text);
    _words.text = appendSpoken(_beforeLast, words);
    _set(() {
      _heardAs = heard;
      _autoDetected = language == null;
      _phase = _Phase.done;
    });
  }

  /// "Wrong language?": read the same recording again in [language].
  Future<void> _rereadIn(String language) async {
    _set(() {
      _phase = _Phase.transcribing;
      _error = null;
    });
    try {
      await _read(language);
    } on RepositoryException catch (e) {
      _set(() {
        _phase = _Phase.error;
        _error = e.message;
      });
    } catch (_) {
      _set(() {
        _phase = _Phase.error;
        _error = AppStrings.voiceError;
      });
    }
  }

  Future<void> _finish() async {
    if (_phase != _Phase.recording) return;
    _clock?.cancel();
    await _levelSub?.cancel();
    _set(() => _phase = _Phase.transcribing);
    try {
      final recording = await _recorder.stop();
      if (recording == null) {
        _set(() {
          _phase = _Phase.error;
          _error = AppStrings.voiceNothingHeard;
        });
        return;
      }
      _lastRecording = (bytes: recording.bytes, filename: recording.filename);
      _beforeLast = _words.text.trim();
      await _read(_language);
    } on RepositoryException catch (e) {
      _set(() {
        _phase = _Phase.error;
        _error = e.message;
      });
    } catch (_) {
      _set(() {
        _phase = _Phase.error;
        _error = AppStrings.voiceError;
      });
    }
  }

  String get _clockText {
    final m = _seconds ~/ 60;
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final recording = _phase == _Phase.recording;
    final busy = _phase == _Phase.starting || _phase == _Phase.transcribing;
    final title = switch (_phase) {
      _Phase.starting => AppStrings.voiceStarting,
      _Phase.recording => AppStrings.voiceListening,
      _Phase.transcribing => AppStrings.voiceTranscribing,
      _Phase.done => AppStrings.voiceDone,
      _Phase.unavailable => AppStrings.voiceUnavailable,
      _Phase.error => AppStrings.voiceErrorTitle,
    };
    final hint = switch (_phase) {
      _Phase.unavailable => AppStrings.voiceUnavailableBody,
      _Phase.error => _error ?? AppStrings.voiceError,
      _Phase.done => AppStrings.voiceEditHint,
      _Phase.transcribing =>
        _language == null && _lastRecording != null
            ? 'Working out which language you spoke, then writing it down with proper punctuation…'
            : AppStrings.voiceTranscribingHint,
      _ => AppStrings.voiceHint,
    };
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          key: const ValueKey('voice-typing'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            AnimatedOpacity(
              opacity: recording ? 1 : 0,
              duration: Motion.fast,
              child: Text(
                '$_clockText · ${AppStrings.voiceTapToStop}',
                style: TextStyle(fontSize: 13, color: Brand.inkSoft),
              ),
            ),
            const SizedBox(height: 14),
            _Orb(
              pulse: _pulse,
              level: _level,
              active: recording,
              busy: busy,
              onTap: recording
                  ? _finish
                  : (_phase == _Phase.done || _phase == _Phase.error)
                  ? _record
                  : null,
            ),
            if (recording) ...[
              const SizedBox(height: 10),
              _Waveform(bars: _bars),
            ],
            if (_phase == _Phase.done)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton.icon(
                  key: const ValueKey('voice-add-more'),
                  onPressed: _record,
                  icon: const Icon(PhosphorIconsRegular.microphone, size: 16),
                  label: const Text('Keep talking to add more'),
                ),
              ),
            const SizedBox(height: 12),
            if (_phase == _Phase.done)
              TextField(
                key: const ValueKey('voice-words'),
                controller: _words,
                minLines: 2,
                maxLines: 6,
                style: const TextStyle(fontSize: 16, height: 1.45),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Brand.soft,
                  helperText: hint,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: Brand.border),
                  ),
                ),
              )
            else
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Brand.soft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Brand.border),
                ),
                child: Text(
                  hint,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.45,
                    color: Brand.inkSoft,
                  ),
                ),
              ),
            if (_phase == _Phase.done && _heardAs != null)
              _HeardAs(
                heard: _heardAs!,
                automatic: _autoDetected,
                onPick: _rereadIn,
              ),
            const SizedBox(height: 12),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final (id, label) in voiceLanguages)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _language == id,
                        showCheckmark: false,
                        selectedColor: Brand.accent,
                        labelStyle: TextStyle(
                          color: _language == id ? Brand.onAccent : Brand.ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                        shape: StadiumBorder(
                          side: BorderSide(color: Brand.border),
                        ),
                        onSelected: busy
                            ? null
                            : (_) {
                                _set(() => _language = id);
                                ref
                                    .read(voiceLanguageProvider.notifier)
                                    .set(id);
                              },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'Stop when I pause',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                Switch(
                  key: const ValueKey('voice-auto-stop'),
                  value: ref.watch(voiceAutoStopProvider),
                  onChanged: (v) =>
                      ref.read(voiceAutoStopProvider.notifier).set(v),
                ),
              ],
            ),
            Text(
              'Say "comma", "full stop", "question mark" or "new line" for punctuation.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Brand.inkSoft),
            ),
            const SizedBox(height: 6),
            Text(
              AppStrings.voicePrivacy,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Brand.inkSoft),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text(AppStrings.cancel),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: recording
                      ? FilledButton.icon(
                          key: const ValueKey('voice-stop'),
                          onPressed: _finish,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          icon: const Icon(
                            PhosphorIconsFill.microphone,
                            size: 18,
                          ),
                          label: const Text(AppStrings.voiceDoneSpeaking),
                        )
                      : FilledButton.icon(
                          key: const ValueKey('voice-insert'),
                          onPressed:
                              _phase == _Phase.done &&
                                  _words.text.trim().isNotEmpty
                              ? () =>
                                    Navigator.of(context)
                                        .pop(_words.text.trim())
                              : null,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          icon: const Icon(
                            PhosphorIconsRegular.check,
                            size: 18,
                          ),
                          label: const Text(AppStrings.voiceInsert),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The big mic: breathes while recording, swells with your voice, spins
/// while the words are being written down.
class _Orb extends StatelessWidget {
  const _Orb({
    required this.pulse,
    required this.level,
    required this.active,
    required this.busy,
    required this.onTap,
  });

  final Animation<double> pulse;
  final double level;
  final bool active;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: active ? AppStrings.voiceStop : AppStrings.voiceStart,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 140,
          height: 140,
          child: AnimatedBuilder(
            animation: pulse,
            builder: (context, _) {
              final ring = active ? pulse.value : 0.0;
              return Stack(
                alignment: Alignment.center,
                children: [
                  if (active)
                    Container(
                      width: 92 + 48 * ring,
                      height: 92 + 48 * ring,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Brand.ink.withValues(alpha: 0.10 * (1 - ring)),
                      ),
                    ),
                  if (busy)
                    SizedBox(
                      width: 112,
                      height: 112,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: Brand.ink,
                      ),
                    ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: 96 + (active ? 24 * level : 0),
                    height: 96 + (active ? 24 * level : 0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active ? Brand.ink : Brand.soft,
                      border: Border.all(
                        color: active ? Brand.ink : Brand.border,
                      ),
                      boxShadow: active
                          ? const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 24,
                                offset: Offset(0, 10),
                              ),
                            ]
                          : null,
                    ),
                    child: Icon(
                      active
                          ? PhosphorIconsFill.microphone
                          : PhosphorIconsRegular.microphone,
                      size: 38,
                      color: active ? Brand.onAccent : Brand.ink,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A live waveform of the last couple of seconds of your voice.
class _Waveform extends StatelessWidget {
  const _Waveform({required this.bars});
  final List<double> bars;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('voice-waveform'),
    height: 36,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final b in bars)
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            width: 4,
            height: 4 + 32 * b,
            decoration: BoxDecoration(
              color: Brand.ink.withValues(alpha: 0.25 + 0.75 * b),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    ),
  );
}

/// After a recording: which language it was written in, and a one-tap fix
/// when the guess was wrong (Run 154).
class _HeardAs extends StatelessWidget {
  const _HeardAs({
    required this.heard,
    required this.automatic,
    required this.onPick,
  });

  final String heard;
  final bool automatic;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    String name(String id) =>
        voiceLanguages.firstWhere((l) => l.$1 == id, orElse: () => (id, id)).$2;
    return Padding(
      key: const ValueKey('voice-heard-as'),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            automatic
                ? 'Heard as ${name(heard)}. Wrong language? Tap the right one:'
                : 'Written in ${name(heard)}. Spoke another language? Tap it:',
            style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (id, label) in voiceLanguages)
                if (id != null && id != heard)
                  ActionChip(
                    key: ValueKey('voice-reread-$id'),
                    label: Text(label),
                    onPressed: () => onPick(id),
                    visualDensity: VisualDensity.compact,
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
