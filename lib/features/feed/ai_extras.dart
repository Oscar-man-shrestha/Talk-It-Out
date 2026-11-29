import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/core/ui/skeleton.dart';

/// AI extras for the question page (Run 156): "See translation" under
/// posts and answers that are not in English, and a short summary of the
/// answers once a question has three. Both come from the server's local
/// language model; nothing is stored.

final _hinglish = RegExp(
  r'\b(hai|hain|nahi|nahin|kya|kyun|kaise|karna|karo|kar|mein|mujhe|tum|aap|yaar|bhai|kuch|bahut|accha|achha|chahiye|raha|rahi|hoga|sab|koi|matlab|abhi|kal|thoda|zyada|lekin|toh|bhi)\b',
  caseSensitive: false,
);
final _nonLatin = RegExp(r'[ऀ-෿؀-ۿ฀-๿]');
final _words = RegExp(r"[A-Za-zऀ-෿']+");

/// Whether [text] is likely not plain English: an Indian or other
/// non-Latin script, or Hinglish (Hindi written in Latin letters).
bool looksTranslatable(String text) {
  final words = _words.allMatches(text).length;
  if (words < 3) return false;
  final scripted = _nonLatin.allMatches(text).length;
  if (scripted >= 6) return true;
  final hinglish = _hinglish.allMatches(text).length;
  return hinglish >= 2 && hinglish / words >= 0.15;
}

/// "See translation" (like Threads and Instagram): tap to show an English
/// translation under the original.
class TranslateLink extends ConsumerStatefulWidget {
  const TranslateLink({required this.text, this.indent = 0, super.key});

  final String text;
  final double indent;

  @override
  ConsumerState<TranslateLink> createState() => _TranslateLinkState();
}

class _TranslateLinkState extends ConsumerState<TranslateLink> {
  String? _translation;
  String? _error;
  var _loading = false;
  var _shown = false;

  Future<void> _toggle() async {
    tapFeedback();
    if (_shown) {
      setState(() => _shown = false);
      return;
    }
    setState(() {
      _shown = true;
      _error = null;
    });
    if (_translation != null) return;
    setState(() => _loading = true);
    try {
      final out = await ref
          .read(writingHelpRepositoryProvider)
          .translate(widget.text);
      if (mounted) setState(() => _translation = out.text);
    } on RepositoryException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = AppStrings.errorGeneric);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: widget.indent, top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: const ValueKey('see-translation'),
            onTap: _toggle,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PhosphorIconsRegular.translate,
                    size: 14,
                    color: Brand.inkSoft,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _shown
                        ? AppStrings.hideTranslation
                        : AppStrings.seeTranslation,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Brand.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: Motion.medium,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: !_shown
                ? const SizedBox(width: double.infinity)
                : Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: Brand.soft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border(
                        left: BorderSide(color: Brand.inkFaint, width: 2),
                      ),
                    ),
                    child: _loading
                        ? Text(
                            AppStrings.translating,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Brand.inkSoft,
                            ),
                          )
                        : _error != null
                        ? Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Brand.inkSoft,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SelectableText(
                                _translation ?? '',
                                key: const ValueKey('translation-text'),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.45,
                                  color: Brand.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                AppStrings.translatedByAi,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Brand.inkFaint,
                                ),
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

/// "Answers in brief": the main points of the answers, without names.
class AnswerSummaryCard extends ConsumerStatefulWidget {
  const AnswerSummaryCard({
    required this.postId,
    required this.answerCount,
    super.key,
  });

  final String postId;
  final int answerCount;

  @override
  ConsumerState<AnswerSummaryCard> createState() => _AnswerSummaryCardState();
}

class _AnswerSummaryCardState extends ConsumerState<AnswerSummaryCard> {
  List<String>? _points;
  int _used = 0;
  String? _error;
  var _loading = false;

  Future<void> _load() async {
    tapFeedback();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final summary = await ref
          .read(writingHelpRepositoryProvider)
          .summarizeAnswers(widget.postId);
      if (!mounted) return;
      setState(() {
        _points = summary.points;
        _used = summary.answersUsed;
      });
    } on RepositoryException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = AppStrings.errorGeneric);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void didUpdateWidget(AnswerSummaryCard old) {
    super.didUpdateWidget(old);
    // New answers make the old summary stale: offer a fresh one.
    if (old.answerCount != widget.answerCount && _points != null) {
      setState(() => _points = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final points = _points;
    return AnimatedSize(
      duration: Motion.medium,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Container(
        key: const ValueKey('answer-summary'),
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Brand.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Brand.border),
        ),
        child: points == null
            ? InkWell(
                key: const ValueKey('answer-summary-load'),
                onTap: _loading ? null : _load,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: _loading
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Shimmer(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SkeletonBox(width: 200, height: 12),
                                  SizedBox(height: 8),
                                  SkeletonBox(height: 10),
                                  SizedBox(height: 6),
                                  SkeletonBox(width: 240, height: 10),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              AppStrings.summaryWorking,
                              style: TextStyle(
                                fontSize: 12,
                                color: Brand.inkSoft,
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            _SparkleBadge(),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    AppStrings.summaryShow,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: Brand.ink,
                                    ),
                                  ),
                                  Text(
                                    _error ??
                                        '${widget.answerCount} answers in a few lines',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Brand.inkSoft,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              _error != null
                                  ? PhosphorIconsRegular.arrowsClockwise
                                  : PhosphorIconsRegular.caretRight,
                              size: 16,
                              color: Brand.inkSoft,
                            ),
                          ],
                        ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _SparkleBadge(),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppStrings.summaryTitle,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Brand.ink,
                                ),
                              ),
                              Text(
                                AppStrings.summaryFrom(_used),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Brand.inkSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (final (i, point) in points.indexed)
                      Reveal(
                        index: i,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                margin: const EdgeInsets.only(
                                  top: 7,
                                  right: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: Brand.ink,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  point,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.45,
                                    color: Brand.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _SparkleBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Brand.accent,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(PhosphorIconsFill.sparkle, size: 15, color: Brand.onAccent),
    );
  }
}
