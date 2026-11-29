import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/features/feed/data/post.dart';

/// Muted words (Run 159, like X): questions containing a word or phrase you
/// mute are hidden from your feed and search. Kept on this device only.

/// Device storage for the list. Tests override it with null.
final mutedWordsStorageProvider = Provider<FlutterSecureStorage?>(
  (ref) => const FlutterSecureStorage(),
);

final mutedWordsProvider = NotifierProvider<MutedWordsNotifier, List<String>>(
  MutedWordsNotifier.new,
);

class MutedWordsNotifier extends Notifier<List<String>> {
  static const _key = 'muted_words';
  static const maxWords = 50;

  @override
  List<String> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    try {
      final raw = await ref.read(mutedWordsStorageProvider)?.read(key: _key);
      if (raw == null) return;
      final list = jsonDecode(raw);
      if (list is List) {
        state = [
          for (final w in list)
            if (w is String && w.trim().isNotEmpty) w,
        ];
      }
    } catch (_) {
      // Unreadable storage: start empty.
    }
  }

  void _save() {
    ref
        .read(mutedWordsStorageProvider)
        ?.write(key: _key, value: jsonEncode(state))
        .then((_) {}, onError: (_) {});
  }

  /// Adds a word or phrase; false when it is empty, a repeat or over the
  /// limit.
  bool add(String word) {
    final w = word.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (w.isEmpty || w.length > 40 || state.contains(w)) return false;
    if (state.length >= maxWords) return false;
    state = [...state, w];
    _save();
    return true;
  }

  void remove(String word) {
    state = [
      for (final w in state)
        if (w != word) w,
    ];
    _save();
  }
}

/// Whether [post] contains any of [words] as a whole word or phrase.
bool isMutedPost(Post post, List<String> words) {
  if (words.isEmpty) return false;
  final text = '${post.title ?? ''} ${post.content}'.toLowerCase();
  for (final w in words) {
    final pattern = RegExp(
      '(^|[^\\p{L}\\p{N}])${RegExp.escape(w)}(\$|[^\\p{L}\\p{N}])',
      unicode: true,
    );
    if (pattern.hasMatch(text)) return true;
  }
  return false;
}

Future<void> showMutedWords(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Brand.canvas,
    builder: (_) => const _MutedWordsSheet(),
  );
}

class _MutedWordsSheet extends ConsumerStatefulWidget {
  const _MutedWordsSheet();

  @override
  ConsumerState<_MutedWordsSheet> createState() => _MutedWordsSheetState();
}

class _MutedWordsSheetState extends ConsumerState<_MutedWordsSheet> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _add() {
    if (ref.read(mutedWordsProvider.notifier).add(_field.text)) {
      tapFeedback();
      _field.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = ref.watch(mutedWordsProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        key: const ValueKey('muted-words-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppStrings.mutedWordsTitle,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: Brand.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            AppStrings.mutedWordsHint,
            style: TextStyle(fontSize: 13, height: 1.4, color: Brand.inkSoft),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('muted-words-field'),
                  controller: _field,
                  maxLength: 40,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(
                    hintText: AppStrings.mutedWordsField,
                    counterText: '',
                    filled: true,
                    fillColor: Brand.card,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Brand.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('muted-words-add'),
                onPressed: _add,
                style: FilledButton.styleFrom(
                  backgroundColor: Brand.accent,
                  foregroundColor: Brand.onAccent,
                  minimumSize: const Size(0, 48),
                ),
                child: const Text(AppStrings.mutedWordsAdd),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (words.isEmpty)
            Text(
              AppStrings.mutedWordsEmpty,
              style: TextStyle(fontSize: 12.5, color: Brand.inkFaint),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final w in words)
                  InputChip(
                    key: ValueKey('muted-$w'),
                    label: Text(w),
                    backgroundColor: Brand.card,
                    side: BorderSide(color: Brand.border),
                    deleteIcon: Icon(
                      PhosphorIconsRegular.x,
                      size: 14,
                      color: Brand.inkSoft,
                    ),
                    deleteButtonTooltipMessage: AppStrings.mutedWordsUnmute,
                    onDeleted: () =>
                        ref.read(mutedWordsProvider.notifier).remove(w),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
