import 'dart:async';

import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/celebrate.dart';
import 'package:talk_it_out/core/voice/transcript_cleanup.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/stitch_chrome.dart';
import 'package:talk_it_out/features/feed/data/draft_check.dart';
import 'package:talk_it_out/features/feed/data/post_kind.dart';
import 'package:talk_it_out/features/groups/tone_hint.dart';
import 'package:talk_it_out/features/groups/voice_typing_sheet.dart';
import 'package:talk_it_out/features/feed/data/post_topic.dart';
import 'package:talk_it_out/features/feed/feed_providers.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/features/discovery/data/discovery_models.dart';
import 'package:talk_it_out/features/discovery/discovery_providers.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/features/feed/data/writing_help_repository.dart';
import 'package:talk_it_out/features/feed/rephrase_panel.dart';

Color get _ink => Brand.ink;
Color get _muted => Brand.inkSoft;
Color get _faint => Brand.inkFaint;
Color get _border => Brand.border;
Color get _soft => Brand.muted;
Color get _error => Brand.danger;

/// Limits match the API (`API.md` 42 and endpoint 17).
const titleMax = 150;
const detailsMax = 5000;
const _titleMin = 8;

/// Ask a question in the public feed: title, topic and details.
class NewPostScreen extends ConsumerStatefulWidget {
  const NewPostScreen({this.initialTitle, super.key});

  /// A title to start from (the weekly prompt, Run 156).
  final String? initialTitle;

  @override
  ConsumerState<NewPostScreen> createState() => _NewPostScreenState();
}

class _NewPostScreenState extends ConsumerState<NewPostScreen> {
  final _title = TextEditingController();
  final _details = TextEditingController();
  final _detailsFocus = FocusNode();
  String? _topic;

  /// What the post is for (Run 145, `API.md` 82).
  String _kind = 'doubt';

  /// True once the author picks a label: the AI suggestion stops changing it.
  var _kindTouched = false;

  /// Your own topic when the topic is Other (Run 149).
  final _topicLabel = TextEditingController();

  /// The label and safety pipeline's view of the draft (`API.md` 85).
  DraftCheck? _check;
  ToneHint? _tone;
  var _busy = false;
  var _triedSubmit = false;
  String? _serverError;
  Timer? _ideasTimer;
  TopicIdeas? _ideas;
  List<SimilarQuestion> _similar = const [];
  var _ideasFor = '';

  /// Rephrase with AI (Run 156): open panel, its style, and a key that
  /// restarts it when it is opened again.
  var _rephraseOpen = false;
  var _rephraseStyle = RephraseStyle.clear;
  var _rephraseRun = 0;

  @override
  void initState() {
    super.initState();
    final start = widget.initialTitle?.trim() ?? '';
    if (start.isNotEmpty) {
      _title.text = start.length > titleMax
          ? start.substring(0, titleMax)
          : start;
      _kind = 'discussion';
    }
    _title.addListener(_changed);
    _details.addListener(_changed);
    // A prompt-started question gets its label and ideas right away.
    if (start.isNotEmpty) _scheduleIdeas();
  }

  void _changed() {
    setState(() => _tone = checkTone('$_titleText\n$_detailsText'));
    _scheduleIdeas();
  }

  /// Suggests a topic from the draft as the person writes.
  void _scheduleIdeas() {
    final text = '$_titleText\n$_detailsText';
    if (text == _ideasFor) return;
    _ideasTimer?.cancel();
    if (text.trim().length < 12) return;
    _ideasTimer = Timer(const Duration(milliseconds: 600), () async {
      _ideasFor = text;
      final repo = ref.read(discoveryRepositoryProvider);
      try {
        final check = await ref
            .read(feedRepositoryProvider)
            .checkDraft(title: _titleText, content: _detailsText);
        if (mounted && _ideasFor == text) {
          setState(() {
            _check = check;
            // The pipeline labels the post until the author picks one.
            if (!_kindTouched && check.blocked == null) _kind = check.kind;
          });
        }
      } on RepositoryException {
        // The check is a help; the server checks again on Post.
      }
      try {
        final results = await Future.wait([
          repo.classifyDraft(title: _titleText, content: _detailsText),
          repo.similarQuestions(title: _titleText, content: _detailsText),
        ]);
        if (mounted && _ideasFor == text) {
          setState(() {
            _ideas = results[0] as TopicIdeas;
            _similar = results[1] as List<SimilarQuestion>;
          });
        }
      } on RepositoryException {
        // Suggestions are optional.
      }
    });
  }

  @override
  void dispose() {
    _ideasTimer?.cancel();
    _title.dispose();
    _details.dispose();
    _topicLabel.dispose();
    _detailsFocus.dispose();
    super.dispose();
  }

  String get _titleText => _title.text.trim();
  String get _detailsText => _details.text.trim();
  bool get _hasDraft => _titleText.isNotEmpty || _detailsText.isNotEmpty;

  String? get _titleError {
    if (_titleText.isEmpty) return AppStrings.askTitleRequired;
    if (_titleText.length < _titleMin) return AppStrings.askTitleTooShort;
    if (_titleText.length > titleMax) return AppStrings.askTitleTooLong;
    return null;
  }

  String? get _topicError {
    if (_topic == null) return AppStrings.askTopicRequired;
    if (_topic == 'other' && _topicLabel.text.trim().length < 2) {
      return 'Name your topic in a word or two.';
    }
    return null;
  }

  String? get _detailsError {
    if (_detailsText.isEmpty) return AppStrings.askDetailsRequired;
    if (_detailsText.length > detailsMax) return AppStrings.askDetailsTooLong;
    return null;
  }

  bool get _valid =>
      _titleError == null && _topicError == null && _detailsError == null;

  Future<void> _submit() async {
    setState(() {
      _triedSubmit = true;
      _serverError = null;
    });
    if (!_valid) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(feedRepositoryProvider)
          .createPost(
            title: _titleText,
            topic: _topic,
            content: _detailsText,
            kind: _kind,
            topicLabel: _topic == 'other' ? _topicLabel.text.trim() : null,
          );
      ref.invalidate(feedProvider);
      ref.invalidate(forYouProvider);
      if (!mounted) return;
      Celebrate.burst(context);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(AppStrings.askPosted)));
      context.pop();
    } on RepositoryException catch (error) {
      if (mounted) setState(() => _serverError = error.message);
    } catch (_) {
      if (mounted) setState(() => _serverError = AppStrings.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Voice typing for the details (Run 149).
  Future<void> _dictate() async {
    final words = await showVoiceTyping(context);
    if (words == null || words.isEmpty || !mounted) return;
    _details.text = appendSpoken(_details.text, words);
    _details.selection = TextSelection.collapsed(offset: _details.text.length);
  }

  bool get _canRephrase => '$_titleText $_detailsText'.trim().length >= 8;

  void _openRephrase([RephraseStyle style = RephraseStyle.clear]) {
    tapFeedback();
    FocusScope.of(context).unfocus();
    setState(() {
      _rephraseOpen = true;
      _rephraseStyle = style;
      _rephraseRun++;
    });
  }

  /// Puts the suggestion in the fields, with Undo (Run 156).
  void _useRephrase(Rephrased suggestion) {
    final before = (_title.text, _details.text);
    setState(() {
      if (suggestion.title.isNotEmpty) _title.text = suggestion.title;
      if (suggestion.content.isNotEmpty) _details.text = suggestion.content;
      _rephraseOpen = false;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(AppStrings.rephraseApplied),
          action: SnackBarAction(
            label: AppStrings.undo,
            onPressed: () {
              if (!mounted) return;
              setState(() {
                _title.text = before.$1;
                _details.text = before.$2;
              });
            },
          ),
        ),
      );
  }

  Future<bool> _confirmDiscard() async {
    if (!_hasDraft || _busy) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.askDiscardTitle),
        content: const Text(AppStrings.askDiscardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppStrings.askKeepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Brand.accent),
            child: const Text(AppStrings.askDiscard),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final hPad = pageHPad(screenWidth);

    return PopScope(
      canPop: !_hasDraft || _busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) context.pop();
      },
      child: Scaffold(
        backgroundColor: Brand.canvas,
        appBar: StitchPageHeader(
          title: AppStrings.askTitle,
          leading: BackButton(
            onPressed: () async {
              if (await _confirmDiscard() && context.mounted) context.pop();
            },
          ),
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 40),
          children: [
            const _Notice(),
            const SizedBox(height: 20),
            _Label(
              AppStrings.askTitleLabel,
              counter: '${_titleText.length}/$titleMax',
              over: _titleText.length > titleMax,
            ),
            _Box(
              error: _triedSubmit ? _titleError : null,
              child: TextField(
                key: const ValueKey('ask-title'),
                controller: _title,
                enabled: !_busy,
                maxLength: titleMax,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _detailsFocus.requestFocus(),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: _ink,
                ),
                decoration: _inputDecoration(AppStrings.askTitleHint),
              ),
            ),
            if (_similar.isNotEmpty) _SimilarQuestions(items: _similar),
            const SizedBox(height: 18),
            const _Label('What is it for?'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final kind in PostKind.all)
                  ChoiceChip(
                    key: ValueKey('ask-kind-${kind.id}'),
                    avatar: Icon(
                      kind.icon,
                      size: 15,
                      color: _kind == kind.id ? Brand.onAccent : kind.color,
                    ),
                    label: Text(kind.label),
                    selected: _kind == kind.id,
                    showCheckmark: false,
                    selectedColor: Brand.accent,
                    backgroundColor: Brand.card,
                    side: BorderSide(
                      color: _kind == kind.id ? Brand.accent : _border,
                    ),
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _kind == kind.id ? Brand.onAccent : _ink,
                    ),
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                            _kind = kind.id;
                            _kindTouched = true;
                          }),
                  ),
              ],
            ),
            if (_check case final check? when check.blocked == null)
              _AutoLabelLine(
                check: check,
                touched: _kindTouched && _kind != check.kind,
                onUse: () => setState(() {
                  _kind = check.kind;
                  _kindTouched = false;
                }),
              ),
            const SizedBox(height: 18),
            const _Label(AppStrings.askTopicLabel),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final topic in PostTopic.all)
                  ChoiceChip(
                    key: ValueKey('ask-topic-${topic.id}'),
                    avatar: Icon(
                      topic.icon,
                      size: 16,
                      color: _topic == topic.id ? Brand.onAccent : _muted,
                    ),
                    label: Text(topic.label),
                    selected: _topic == topic.id,
                    showCheckmark: false,
                    color: WidgetStatePropertyAll(
                      _topic == topic.id ? Brand.accent : Brand.card,
                    ),
                    side: BorderSide(
                      color: _topic == topic.id ? Brand.accent : _border,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _topic == topic.id ? Brand.onAccent : _ink,
                    ),
                    onSelected: _busy
                        ? null
                        : (_) => setState(() => _topic = topic.id),
                  ),
              ],
            ),
            // The draft check's guess first (Run 155): the older classifier
            // can land on an unrelated topic.
            if (_check?.topic ?? _ideas?.topic case final suggested?)
              if (suggested != _topic)
                if (PostTopic.byId(suggested) case final topic?)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: InkWell(
                      key: const ValueKey('ask-topic-suggestion'),
                      onTap: _busy
                          ? null
                          : () => setState(() => _topic = topic.id),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(
                              PhosphorIconsRegular.sparkle,
                              size: 15,
                              color: _ink,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text.rich(
                                TextSpan(
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: _muted,
                                  ),
                                  children: [
                                    const TextSpan(text: 'Sounds like '),
                                    TextSpan(
                                      text: topic.label,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: _ink,
                                      ),
                                    ),
                                    const TextSpan(text: '. Tap to use it.'),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            if (_topic == 'other')
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _Box(
                  error: null,
                  child: TextField(
                    key: const ValueKey('ask-topic-own'),
                    controller: _topicLabel,
                    enabled: !_busy,
                    maxLength: 40,
                    onChanged: (_) => setState(() {}),
                    buildCounter: (
                      _, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) => null,
                    textCapitalization: TextCapitalization.words,
                    style: TextStyle(fontSize: 14, color: _ink),
                    decoration: _inputDecoration(
                      'Your topic, e.g. Robotics or GATE prep',
                    ),
                  ),
                ),
              ),
            if (_triedSubmit && _topicError != null) _ErrorLine(_topicError!),
            const SizedBox(height: 18),
            _Label(
              AppStrings.askDetailsLabel,
              counter: '${_detailsText.length}/$detailsMax',
              over: _detailsText.length > detailsMax,
            ),
            _Box(
              error: _triedSubmit ? _detailsError : null,
              child: TextField(
                key: const ValueKey('ask-details'),
                controller: _details,
                focusNode: _detailsFocus,
                enabled: !_busy,
                minLines: 6,
                maxLines: 14,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(fontSize: 14, height: 1.45, color: _ink),
                decoration: _inputDecoration(AppStrings.askDetailsHint),
              ),
            ),
            const SizedBox(height: 10),
            // Writing tools, side by side like the group composer's.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ToolPill(
                  key: const ValueKey('ask-voice'),
                  icon: PhosphorIconsRegular.microphone,
                  label: AppStrings.speakInstead,
                  onTap: _busy ? null : _dictate,
                ),
                _ToolPill(
                  key: const ValueKey('ask-rephrase'),
                  icon: PhosphorIconsFill.sparkle,
                  label: AppStrings.rephrase,
                  highlighted: true,
                  onTap: _busy || !_canRephrase ? null : _openRephrase,
                ),
              ],
            ),
            AnimatedSize(
              duration: Motion.medium,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _rephraseOpen
                  ? RephrasePanel(
                      key: ValueKey('rephrase-$_rephraseRun'),
                      title: _titleText,
                      details: _detailsText,
                      initialStyle: _rephraseStyle,
                      onUse: _useRephrase,
                      onClose: () => setState(() => _rephraseOpen = false),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            if (_check case final check? when check.blocked != null)
              _SafetyBanner(
                key: const ValueKey('ask-blocked'),
                message: check.message ?? AppStrings.errorGeneric,
              )
            else if (_check?.caution case final caution?)
              _Banner(
                key: const ValueKey('ask-caution'),
                icon: PhosphorIconsRegular.handHeart,
                color: Brand.danger,
                tint: Brand.dangerSoft,
                title: AppStrings.cautionTitle,
                message: caution,
                action: _rephraseOpen
                    ? null
                    : TextButton(
                        onPressed: () => _openRephrase(RephraseStyle.friendly),
                        child: const Text(AppStrings.rephraseKindly),
                      ),
              )
            else if (_tone case final tone?)
              _ToneBanner(
                key: const ValueKey('ask-tone'),
                message: tone.message,
                onRephrase: _rephraseOpen
                    ? null
                    : () => _openRephrase(RephraseStyle.friendly),
              )
            else if (_check?.tone == 'frustrated' && !_rephraseOpen)
              _ToneBanner(
                key: const ValueKey('ask-tone-neural'),
                message: 'It reads as frustrated. Calm, specific questions get more and better answers.',
                onRephrase: () => _openRephrase(RephraseStyle.friendly),
              ),
            if (_check?.selfHarm == true)
              _SupportBanner(message: _check!.message ?? ''),
            const SizedBox(height: 14),
            const _Tips(),
            if (_serverError != null) ...[
              const SizedBox(height: 14),
              _ErrorLine(_serverError!),
            ],
            const SizedBox(height: 20),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                key: const ValueKey('ask-submit'),
                onPressed: _busy || _check?.blocked != null ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: Brand.accent,
                  foregroundColor: Brand.onAccent,
                  disabledBackgroundColor: _faint,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: _busy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Brand.onAccent,
                        ),
                      )
                    : const Icon(PhosphorIconsRegular.arrowUp, size: 18),
                label: const Text(
                  AppStrings.askSubmit,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

InputDecoration _inputDecoration(String hint) => InputDecoration(
  hintText: hint,
  hintStyle: TextStyle(color: _faint, fontWeight: FontWeight.w400),
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  isDense: true,
);

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(PhosphorIconsRegular.eye, size: 18, color: _ink),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.askPublicNotice,
                  style: TextStyle(fontSize: 12.5, height: 1.45, color: _ink),
                ),
                const SizedBox(height: 6),
                Text(
                  AppStrings.askNoEditNotice,
                  key: const ValueKey('ask-no-edit'),
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: _ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tips extends StatelessWidget {
  const _Tips();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppStrings.askTipsTitle,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 6),
          for (final tip in AppStrings.askTips)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Icon(Icons.circle, size: 4, color: _muted),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tip,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: _muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.counter, this.over = false});

  final String text;
  final String? counter;
  final bool over;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
          ),
          if (counter != null)
            Text(
              counter!,
              style: TextStyle(fontSize: 11.5, color: over ? _error : _faint),
            ),
        ],
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.child, this.error});

  final Widget child;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Brand.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: error == null ? _border : _error),
          ),
          child: child,
        ),
        if (error != null) _ErrorLine(error!),
      ],
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: _error,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// "Already asked?": existing questions like the draft, as on Quora and
/// Stack Overflow, so people can read answers before posting a duplicate.
class _SimilarQuestions extends StatelessWidget {
  const _SimilarQuestions({required this.items});

  final List<SimilarQuestion> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('ask-similar'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      decoration: BoxDecoration(
        color: Brand.accentSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Brand.accentBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.manage_search, size: 16, color: _ink),
              SizedBox(width: 6),
              Text(
                'Already asked?',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: _ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'These look similar. You can still post yours.',
            style: TextStyle(fontSize: 11.5, color: _muted),
          ),
          for (final q in items)
            InkWell(
              onTap: () => context.push('/feed/${q.id}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        q.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      q.commentCount == 1
                          ? '1 answer'
                          : '${q.commentCount} answers',
                      style: TextStyle(fontSize: 11.5, color: _muted),
                    ),
                    Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 18,
                      color: _muted,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Auto-labelled: Doubt, 92% sure" under the label chips (Run 149).
class _AutoLabelLine extends StatelessWidget {
  const _AutoLabelLine({
    required this.check,
    required this.touched,
    required this.onUse,
  });

  final DraftCheck check;
  final bool touched;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final kind = PostKind.of(check.kind);
    final sure = (check.confidence * 100).round();
    return Padding(
      key: const ValueKey('ask-auto-label'),
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(PhosphorIconsFill.sparkle, size: 14, color: _ink),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(
                style: TextStyle(fontSize: 12.5, color: _muted),
                children: [
                  TextSpan(text: touched ? 'AI suggests ' : 'Auto-labelled '),
                  TextSpan(
                    text: kind.label,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: kind.color,
                    ),
                  ),
                  TextSpan(
                    text: check.byNeuralNetwork
                        ? ' · $sure% sure (neural network + rules)'
                        : ' · $sure% sure from what you wrote',
                  ),
                ],
              ),
            ),
          ),
          if (touched)
            TextButton(onPressed: onUse, child: const Text('Use it')),
        ],
      ),
    );
  }
}

class _SafetyBanner extends StatelessWidget {
  const _SafetyBanner({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => _Banner(
    icon: PhosphorIconsRegular.shieldCheck,
    color: _error,
    tint: Brand.dangerSoft,
    title: 'This can\'t be posted',
    message:
        '$message Talk It Out blocks hate speech, threats, scams, spam and harmful content. Trying to post it gives the account a strike; strikes suspend and then ban accounts.',
  );
}

class _ToneBanner extends StatelessWidget {
  const _ToneBanner({super.key, required this.message, this.onRephrase});
  final String message;
  final VoidCallback? onRephrase;

  @override
  Widget build(BuildContext context) => _Banner(
    icon: Icons.spa_outlined,
    color: Brand.accentInk,
    tint: Brand.accentSoft,
    title: 'Tone check',
    message: message,
    action: onRephrase == null
        ? null
        : TextButton(
            key: const ValueKey('ask-tone-rephrase'),
            onPressed: onRephrase,
            child: const Text(AppStrings.rephraseKindly),
          ),
  );
}

/// A pill-shaped tool button under the details (Run 156).
class _ToolPill extends StatelessWidget {
  const _ToolPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = highlighted && enabled ? Brand.onAccent : Brand.ink;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: PressScale(
        child: Material(
          color: highlighted && enabled ? Brand.accent : Brand.card,
          shape: StadiumBorder(
            side: BorderSide(
              color: highlighted && enabled ? Brand.accent : Brand.border,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 7),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SupportBanner extends StatelessWidget {
  const _SupportBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => _Banner(
    icon: PhosphorIconsRegular.heart,
    color: const Color(0xFF166534),
    tint: const Color(0xFFDCFCE7),
    title: 'You are not alone',
    message: message,
  );
}

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.icon,
    required this.color,
    required this.tint,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final Color color;
  final Color tint;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                message,
                style: TextStyle(fontSize: 12.5, height: 1.4, color: color),
              ),
              if (action != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButtonTheme(
                    data: TextButtonThemeData(
                      style: TextButton.styleFrom(
                        foregroundColor: color,
                        padding: EdgeInsets.zero,
                        textStyle: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    child: action!,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
