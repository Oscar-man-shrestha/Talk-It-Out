import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/core/ui/skeleton.dart';
import 'package:talk_it_out/features/feed/data/writing_help_repository.dart';

/// Rephrase a draft question with AI (Run 156), like the group Preview:
/// pick a style, see the suggestion, then use it or keep your own words.
/// The server keeps a suggestion only if it means the same as the draft.
class RephrasePanel extends ConsumerStatefulWidget {
  const RephrasePanel({
    required this.title,
    required this.details,
    required this.onUse,
    required this.onClose,
    this.initialStyle = RephraseStyle.clear,
    super.key,
  });

  final String title;
  final String details;
  final void Function(Rephrased suggestion) onUse;
  final VoidCallback onClose;
  final RephraseStyle initialStyle;

  @override
  ConsumerState<RephrasePanel> createState() => _RephrasePanelState();
}

class _RephrasePanelState extends ConsumerState<RephrasePanel> {
  late RephraseStyle _style = widget.initialStyle;
  Rephrased? _result;
  String? _error;
  var _loading = false;
  var _request = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    try {
      final out = await ref
          .read(writingHelpRepositoryProvider)
          .rephrase(
            title: widget.title.isEmpty ? null : widget.title,
            content: widget.details,
            style: _style,
          );
      if (!mounted || request != _request) return;
      setState(() => _result = out);
    } on RepositoryException catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() => _error = AppStrings.errorGeneric);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  void _pick(RephraseStyle style) {
    if (style == _style && _result != null) return;
    tapFeedback();
    setState(() => _style = style);
    _run();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('rephrase-panel'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 14),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Brand.border),
        boxShadow: [
          BoxShadow(
            color: Brand.ink.withValues(alpha: Brand.dark ? 0.3 : 0.06),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Brand.accent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  PhosphorIconsFill.sparkle,
                  size: 15,
                  color: Brand.onAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.rephraseTitle,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Brand.ink,
                      ),
                    ),
                    Text(
                      AppStrings.rephraseSubtitle,
                      style: TextStyle(fontSize: 12, color: Brand.inkSoft),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('rephrase-close'),
                tooltip: AppStrings.close,
                onPressed: widget.onClose,
                icon: Icon(PhosphorIconsRegular.x, size: 18, color: Brand.ink),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final style in RephraseStyle.values) ...[
                  ChoiceChip(
                    key: ValueKey('rephrase-style-${style.name}'),
                    label: Text(style.label),
                    tooltip: style.hint,
                    selected: _style == style,
                    showCheckmark: false,
                    selectedColor: Brand.accent,
                    backgroundColor: Brand.muted,
                    side: BorderSide(
                      color: _style == style ? Brand.accent : Brand.border,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _style == style ? Brand.onAccent : Brand.ink,
                    ),
                    onSelected: _loading ? null : (_) => _pick(style),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: _loading
                  ? const _Writing(key: ValueKey('rephrase-loading'))
                  : _error != null
                  ? _Failed(
                      key: const ValueKey('rephrase-error'),
                      message: _error!,
                      onRetry: _run,
                    )
                  : _result != null
                  ? _Suggestion(
                      key: ValueKey('rephrase-result-${_result.hashCode}'),
                      result: _result!,
                      onUse: () {
                        tapFeedback();
                        widget.onUse(_result!);
                      },
                      onAgain: _run,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

class _Writing extends StatelessWidget {
  const _Writing({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: AppStrings.rephraseWorking,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Shimmer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 220, height: 14),
                SizedBox(height: 10),
                SkeletonBox(height: 11),
                SizedBox(height: 6),
                SkeletonBox(width: 260, height: 11),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            AppStrings.rephraseWorking,
            style: TextStyle(fontSize: 12, color: Brand.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(PhosphorIconsRegular.info, size: 16, color: Brand.inkSoft),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text(AppStrings.retry)),
      ],
    );
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({
    super.key,
    required this.result,
    required this.onUse,
    required this.onAgain,
  });

  final Rephrased result;
  final VoidCallback onUse;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final match = result.similarity == null
        ? null
        : (result.similarity! * 100).round().clamp(0, 100);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Brand.soft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Brand.border),
          ),
          child: SelectionArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (result.title.isNotEmpty)
                  Text(
                    result.title,
                    key: const ValueKey('rephrase-new-title'),
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      color: Brand.ink,
                    ),
                  ),
                if (result.content.isNotEmpty) ...[
                  if (result.title.isNotEmpty) const SizedBox(height: 6),
                  Text(
                    result.content,
                    key: const ValueKey('rephrase-new-details'),
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: Brand.ink,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(
              PhosphorIconsRegular.checkCircle,
              size: 14,
              color: Brand.inkSoft,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                result.unchanged
                    ? AppStrings.rephraseAlreadyGood
                    : match == null
                    ? AppStrings.rephraseSameMeaning
                    : AppStrings.rephraseMatch(match),
                style: TextStyle(fontSize: 12, color: Brand.inkSoft),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const ValueKey('rephrase-use'),
              onPressed: result.unchanged ? null : onUse,
              style: FilledButton.styleFrom(
                backgroundColor: Brand.accent,
                foregroundColor: Brand.onAccent,
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(PhosphorIconsRegular.check, size: 16),
              label: const Text(AppStrings.rephraseUse),
            ),
            OutlinedButton.icon(
              key: const ValueKey('rephrase-again'),
              onPressed: onAgain,
              style: OutlinedButton.styleFrom(
                foregroundColor: Brand.ink,
                side: BorderSide(color: Brand.border),
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(PhosphorIconsRegular.arrowsClockwise, size: 16),
              label: const Text(AppStrings.rephraseAgain),
            ),
          ],
        ),
      ],
    );
  }
}
