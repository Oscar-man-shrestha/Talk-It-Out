import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/core/ui/celebrate.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/models/enums.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/labels.dart';
import 'package:talk_it_out/core/ui/screen_async.dart';
import 'package:talk_it_out/core/widgets/async_body.dart';
import 'package:talk_it_out/features/groups/group_providers.dart';
import 'package:talk_it_out/features/review/data/raw_message.dart';
import 'package:talk_it_out/features/review/review_providers.dart';
import 'package:talk_it_out/core/ui/back_disc.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/features/review/moderation_notes.dart';

// Stitch Monochrome Precision tokens
Color get _kPrimary => Brand.accent;
Color get _kSurface => Brand.card;
Color get _kSurfaceMuted => Brand.muted;
Color get _kSurfaceSubtle => Brand.canvas;
Color get _kBorderSubtle => Brand.border;
Color get _kTextPrimary => Brand.ink;
Color get _kTextSecondary => Brand.inkSoft;
Color get _kTextTertiary => Brand.inkFaint;

class ReviewQueueScreen extends ConsumerStatefulWidget {
  const ReviewQueueScreen({required this.groupId, super.key});

  final String groupId;

  @override
  ConsumerState<ReviewQueueScreen> createState() => _ReviewQueueScreenState();
}

class _ReviewQueueScreenState extends ConsumerState<ReviewQueueScreen> {
  int _activeTab = 0; // 0: Pending, 1: Approved, 2: Rejected
  double _relevanceThreshold = 70.0;
  int _anonymityFilter = 0; // 0: All, 1: Anonymous Only, 2: Named Only
  String _priorityMode = 'Normal FIFO';
  var _acceptingAll = false;

  /// Accept all (Run 149): asks first, then publishes every ready rewrite.
  Future<void> _acceptAll(int ready) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('accept-all-dialog'),
        title: Text(
          ready == 1
              ? 'Accept the 1 ready message?'
              : 'Accept all $ready ready messages?',
        ),
        content: const Text(
          'Each rewrite is published to the group exactly as shown in the queue. Messages still being rewritten stay in the queue. Anonymous messages stay anonymous.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('accept-all-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Accept all'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Haptics.decide();
    setState(() => _acceptingAll = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = await ref
          .read(reviewRepositoryProvider)
          .acceptAll(widget.groupId);
      ref.invalidate(reviewQueueProvider(widget.groupId));
      ref.invalidate(reviewCountsProvider(widget.groupId));
      ref.invalidate(reviewHistoryProvider);
      ref.invalidate(groupMessagesProvider(widget.groupId));
      if (n > 0 && mounted) Celebrate.burst(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            n == 1 ? '1 message published.' : '$n messages published.',
          ),
        ),
      );
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _acceptingAll = false);
    }
  }

  void _openFilterModal() {
    double tempThreshold = _relevanceThreshold;
    int tempAnon = _anonymityFilter;
    String tempPriority = _priorityMode;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _kSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            PhosphorIconsRegular.slidersHorizontal,
                            size: 18,
                            color: _kTextPrimary,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Review Queue Filters',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: _kTextPrimary,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: Icon(
                          PhosphorIconsRegular.x,
                          size: 20,
                          color: _kTextSecondary,
                        ),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Relevance Threshold Slider
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Mark messages under this relevance',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _kTextPrimary,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _kSurfaceMuted,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: _kBorderSubtle),
                        ),
                        child: Text(
                          '> ${tempThreshold.toInt()}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _kTextPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: tempThreshold,
                    min: 0,
                    max: 100,
                    divisions: 20,
                    activeColor: _kPrimary,
                    inactiveColor: _kBorderSubtle,
                    onChanged: (val) {
                      setModalState(() => tempThreshold = val);
                    },
                  ),
                  const SizedBox(height: 12),

                  // Anonymity Type Filter
                  Text(
                    'Sender',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final entry in [
                        (0, 'All'),
                        (1, 'Anonymous Only'),
                        (2, 'Attributed Only'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              onTap: () {
                                setModalState(() => tempAnon = entry.$1);
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: tempAnon == entry.$1
                                      ? _kPrimary
                                      : _kSurfaceMuted,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: tempAnon == entry.$1
                                        ? _kPrimary
                                        : _kBorderSubtle,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  entry.$2,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: tempAnon == entry.$1
                                        ? Brand.onAccent
                                        : _kTextSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Priority Sorting
                  Text(
                    'Order',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: _kSurfaceSubtle,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _kBorderSubtle),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: tempPriority,
                        isExpanded: true,
                        style: TextStyle(fontSize: 13, color: _kTextPrimary),
                        icon: Icon(
                          PhosphorIconsRegular.caretDown,
                          size: 18,
                          color: _kTextSecondary,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'Normal FIFO',
                            child: Text('Oldest first'),
                          ),
                          DropdownMenuItem(
                            value: 'Newest first',
                            child: Text('Newest first'),
                          ),
                          DropdownMenuItem(
                            value: 'Most relevant first',
                            child: Text('Most relevant first'),
                          ),
                          DropdownMenuItem(
                            value: 'Ready first',
                            child: Text('Rewrite ready first'),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() => tempPriority = val);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Bottom Buttons
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: _kBorderSubtle),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: () {
                            setModalState(() {
                              tempThreshold = 70.0;
                              tempAnon = 0;
                              tempPriority = 'Normal FIFO';
                            });
                          },
                          child: Text(
                            'Reset',
                            style: TextStyle(
                              fontSize: 13,
                              color: _kTextSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _kPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: () {
                            setState(() {
                              _relevanceThreshold = tempThreshold;
                              _anonymityFilter = tempAnon;
                              _priorityMode = tempPriority;
                            });
                            Navigator.of(ctx).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Review Queue filters applied.'),
                                duration: Duration(seconds: 1),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                          child: Text(
                            'Apply Filters',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Brand.onAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(reviewQueueProvider(widget.groupId));
    final groupAsync = ref.watch(groupDetailProvider(widget.groupId));
    final groupAgenda =
        groupAsync.value?.agenda ?? 'AI Ethics & Workplace Policy';
    final pending = queue.value ?? const <RawMessage>[];
    final ready = pending.where((m) => m.rewrittenText != null).length;
    // Only queued or running jobs are "rewriting"; a failed one is not.
    final rewriting = pending
        .where(
          (m) =>
              m.rewrittenText == null &&
              (m.pipelineStatus == PipelineStatus.queued ||
                  m.pipelineStatus == PipelineStatus.processing),
        )
        .length;
    final unavailable = pending
        .where((m) => m.rewrittenText == null && m.rewriteUnavailable)
        .length;
    final counts = ref.watch(reviewCountsProvider(widget.groupId)).value;
    final historyStatus = _activeTab == 1
        ? MessageStatus.accepted
        : MessageStatus.rejected;
    final history = _activeTab == 0
        ? null
        : ref.watch(
            reviewHistoryProvider((
              groupId: widget.groupId,
              status: historyStatus,
            )),
          );
    final hasHistory = counts != null && counts.accepted + counts.rejected > 0;
    // Relevance is advisory and never hides a message: the mark only labels,
    // the order only sorts. Only the identity filter narrows the list.
    final source = _activeTab == 0
        ? pending
        : history?.value ?? const <RawMessage>[];
    final items = source.where((m) {
      if (_anonymityFilter == 1) return m.isAnonymous;
      if (_anonymityFilter == 2) return !m.isAnonymous;
      return true;
    }).toList();
    int byAge(RawMessage a, RawMessage b) => a.createdAt.compareTo(b.createdAt);
    switch (_priorityMode) {
      case 'Newest first':
        items.sort((a, b) => byAge(b, a));
      case 'Most relevant first':
        items.sort((a, b) {
          final byScore = (b.relevanceScore ?? -1).compareTo(
            a.relevanceScore ?? -1,
          );
          return byScore != 0 ? byScore : byAge(a, b);
        });
      case 'Ready first':
        int ready(RawMessage m) =>
            m.pipelineStatus == PipelineStatus.done ? 0 : 1;
        items.sort((a, b) {
          final byReady = ready(a).compareTo(ready(b));
          return byReady != 0 ? byReady : byAge(a, b);
        });
      default:
        items.sort(byAge);
    }
    // Decided messages always read most recent decision first.
    if (_activeTab != 0) {
      items.sort(
        (a, b) =>
            (b.decidedAt ?? b.createdAt).compareTo(a.decidedAt ?? a.createdAt),
      );
    }
    final mark = _relevanceThreshold.round();
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= 900;
    final isMobile = screenWidth < 600;
    final hPad = isDesktop ? (screenWidth - 860) / 2 : (isMobile ? 12.0 : 20.0);

    return Scaffold(
      backgroundColor: _kSurface,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: Container(
          decoration: BoxDecoration(
            color: Brand.card,
            border: Border(bottom: BorderSide(color: Brand.border)),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isDesktop ? hPad : (isMobile ? 12.0 : 16.0),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const BackDisc(),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TALK IT OUT',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: Brand.inkSoft,
                          ),
                        ),
                        Text(
                          'Review queue',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: Brand.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_activeTab == 0 && ready > 0)
                    _AcceptAllButton(
                      count: ready,
                      busy: _acceptingAll,
                      compact: isMobile,
                      onPressed: () => _acceptAll(ready),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'Queue options',
                    icon: Icon(
                      PhosphorIconsRegular.dotsThreeVertical,
                      size: 20,
                      color: Brand.inkSoft,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(color: _kBorderSubtle),
                    ),
                    color: _kSurface,
                    elevation: 3,
                    onSelected: (val) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '${pending.length} pending • $ready rewrites ready',
                          ),
                          duration: const Duration(seconds: 2),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    itemBuilder: (ctx) => [
                      PopupMenuItem(
                        value: 'health',
                        height: 36,
                        child: Row(
                          children: [
                            Icon(
                              Icons.monitor_heart_outlined,
                              size: 15,
                              color: _kTextSecondary,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Queue status',
                              style: TextStyle(
                                fontSize: 12,
                                color: _kTextPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: AsyncBody(
        status: asyncStatus(queue, isEmpty: pending.isEmpty && !hasHistory),
        errorMessage: errorText(queue.error),
        onRetry: () => ref.invalidate(reviewQueueProvider(widget.groupId)),
        empty: _EmptyReviewState(hPad: hPad),
        child: ListView(
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 48),
          children: [
            // 1. Topic Context Header Sub-bar (matches HTML 3)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: _kPrimary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          groupAgenda.toUpperCase(),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: _kTextSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: _kSurfaceMuted,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sensors, size: 12, color: _kTextPrimary),
                      SizedBox(width: 4),
                      Text(
                        'LIVE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: _kTextPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 2. Operational Buffer Stats Card (matches HTML 3)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _kSurfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kBorderSubtle),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${pending.length} awaiting moderation',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: _kTextPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: _kPrimary,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'ACTIVE',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: Brand.onAccent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                ready == 1
                                    ? '1 rewrite ready'
                                    : '$ready rewrites ready',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _kTextSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '•',
                                style: TextStyle(color: _kTextTertiary),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                unavailable == 0
                                    ? '$rewriting rewriting'
                                    : '$rewriting rewriting • '
                                          '$unavailable not available',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _kTextSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: _openFilterModal,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color:
                            _relevanceThreshold != 70.0 || _anonymityFilter != 0
                            ? _kPrimary
                            : _kSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color:
                              _relevanceThreshold != 70.0 ||
                                  _anonymityFilter != 0
                              ? _kPrimary
                              : _kBorderSubtle,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            PhosphorIconsRegular.slidersHorizontal,
                            size: 16,
                            color:
                                _relevanceThreshold != 70.0 ||
                                    _anonymityFilter != 0
                                ? Brand.onAccent
                                : _kTextPrimary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Filter',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color:
                                  _relevanceThreshold != 70.0 ||
                                      _anonymityFilter != 0
                                  ? Brand.onAccent
                                  : _kTextPrimary,
                            ),
                          ),
                          if (_relevanceThreshold != 70.0 ||
                              _anonymityFilter != 0) ...[
                            const SizedBox(width: 4),
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: Brand.card,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 3. Filter Navigation Pills (matches HTML 3)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _FilterPill(
                    label: 'Pending',
                    count: '${counts?.pending ?? pending.length}',
                    selected: _activeTab == 0,
                    onTap: () => setState(() => _activeTab = 0),
                  ),
                  const SizedBox(width: 8),
                  _FilterPill(
                    label: 'Approved',
                    count: counts == null ? '–' : '${counts.accepted}',
                    selected: _activeTab == 1,
                    onTap: () => setState(() => _activeTab = 1),
                  ),
                  const SizedBox(width: 8),
                  _FilterPill(
                    label: 'Rejected',
                    count: counts == null ? '–' : '${counts.rejected}',
                    selected: _activeTab == 2,
                    onTap: () => setState(() => _activeTab = 2),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 4. Queue Cards List
            if (history != null && history.isLoading && !history.hasValue)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (history != null && history.hasError && !history.hasValue)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: TextButton(
                    onPressed: () => ref.invalidate(
                      reviewHistoryProvider((
                        groupId: widget.groupId,
                        status: historyStatus,
                      )),
                    ),
                    child: Text('${errorText(history.error)} Tap to retry.'),
                  ),
                ),
              )
            else if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    _activeTab == 0
                        ? AppStrings.reviewEmpty
                        : _activeTab == 1
                        ? AppStrings.reviewNoneApproved
                        : AppStrings.reviewNoneRejected,
                    style: TextStyle(fontSize: 12, color: _kTextSecondary),
                  ),
                ),
              ),
            for (final message in items) ...[
              _QueueCard(
                message: message,
                groupId: widget.groupId,
                belowMark:
                    message.relevanceScore != null &&
                        message.relevanceScore! * 100 < mark
                    ? mark
                    : null,
                onReject: () async {
                  try {
                    await ref.read(reviewRepositoryProvider).reject(message.id);
                    ref.invalidate(reviewQueueProvider(widget.groupId));
                    ref.invalidate(reviewCountsProvider(widget.groupId));
                    ref.invalidate(reviewHistoryProvider);
                  } on RepositoryException catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(e.message)));
                    }
                  }
                },
                onRerun: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await ref
                        .read(reviewRepositoryProvider)
                        .requestRewrite(message.id);
                    ref.invalidate(reviewQueueProvider(widget.groupId));
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text(AppStrings.rewriteRequested),
                      ),
                    );
                  } on RepositoryException catch (e) {
                    messenger.showSnackBar(SnackBar(content: Text(e.message)));
                  }
                },
              ),
              const SizedBox(height: 12),
            ],

            const SizedBox(height: 10),
            // Bottom Tip Indicator (matches HTML 3)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.swipe, size: 16, color: _kTextTertiary),
                SizedBox(width: 6),
                Text(
                  'Tip: Open a message to compare it with its rewrite',
                  style: TextStyle(fontSize: 11, color: _kTextTertiary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? _kPrimary : _kSurfaceMuted,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label.toUpperCase(),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: selected ? Brand.onAccent : _kTextSecondary,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? Brand.card.withValues(alpha: 0.25)
                    : _kSurface,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                count,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: selected ? Brand.onAccent : _kTextSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueCard extends StatelessWidget {
  const _QueueCard({
    required this.message,
    required this.groupId,
    required this.onReject,
    required this.onRerun,
    this.belowMark,
  });

  /// The controller's relevance mark when this message scores under it.
  /// Only a label: the message stays in the queue either way.
  final int? belowMark;

  final RawMessage message;
  final String groupId;
  final VoidCallback onReject;
  final VoidCallback onRerun;

  bool get _rewriting =>
      message.pipelineStatus == PipelineStatus.queued ||
      message.pipelineStatus == PipelineStatus.processing;

  @override
  Widget build(BuildContext context) {
    final isAnon = message.isAnonymous;
    // Controllers see who sent every message, including anonymous ones.
    final senderTitle = message.senderName;
    final relevance = message.relevanceScore == null
        ? 'Relevance pending'
        : belowMark != null
        ? '${(message.relevanceScore! * 100).round()}% · under $belowMark%'
        : '${(message.relevanceScore! * 100).round()}% Relevance';
    final label = message.relevanceLabel;
    final tag = label == null
        ? (isAnon ? 'SENT AS ANONYMOUS' : 'SENT WITH NAME')
        : relevanceText(label).toUpperCase();
    final intent = message.intentPreservationScore;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kSurfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Metadata Row
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: isAnon ? _kPrimary : _kSurfaceMuted,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: isAnon
                        ? Icon(
                            Icons.visibility_off,
                            size: 13,
                            color: Brand.onAccent,
                          )
                        : Text(
                            message.senderName.isNotEmpty
                                ? message.senderName[0].toUpperCase()
                                : '?',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _kTextPrimary,
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      senderTitle,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _kTextPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      formatWhen(message.createdAt),
                      style: TextStyle(fontSize: 11, color: _kTextTertiary),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: _kSurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _kBorderSubtle),
                ),
                child: Text(
                  relevance,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Tag Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
            decoration: BoxDecoration(
              color: _kSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _kBorderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.gavel, size: 12, color: _kTextPrimary),
                const SizedBox(width: 4),
                Text(
                  tag,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: _kTextPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          if (message.attachmentId != null) ...[
            Row(
              key: ValueKey('queue-image-${message.id}'),
              children: [
                Icon(
                  PhosphorIconsRegular.image,
                  size: 14,
                  color: _kTextSecondary,
                ),
                SizedBox(width: 4),
                Text(
                  'Photo attached',
                  style: TextStyle(fontSize: 11, color: _kTextSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],

          // Raw Input Block
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _kSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _kBorderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.format_quote, size: 13, color: _kTextTertiary),
                    SizedBox(width: 3),
                    Text(
                      'ORIGINAL',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: _kTextTertiary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '“${message.originalText}”',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: _kTextPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Neutral Synthesis Panel
          if (message.rewrittenText != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _kSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _kBorderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            PhosphorIconsRegular.magicWand,
                            size: 13,
                            color: _kTextSecondary,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'AI REWRITE',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: _kTextSecondary,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        intent == null
                            ? ''
                            : 'Meaning kept ${(intent * 100).round()}%',
                        style: TextStyle(fontSize: 9, color: _kTextTertiary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '“${message.rewrittenText}”',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: _kTextPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (message.moderationFlags.isNotEmpty) ...[
            ModerationFlagChips(message: message),
            const SizedBox(height: 10),
          ],
          if (message.rewrittenText == null && message.rewriteUnavailable) ...[
            RewriteReasonNote(message: message),
            const SizedBox(height: 10),
          ],

          // Decided messages: the outcome instead of the actions.
          if (message.status != MessageStatus.pending)
            _DecidedRow(message: message, groupId: groupId)
          else
            // Action Row (Reject / Rerun / Review & Decide)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: onReject,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: _kSurface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _kBorderSubtle),
                        ),
                        child: Icon(
                          PhosphorIconsRegular.x,
                          size: 18,
                          color: _kTextSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      key: ValueKey('rerun-${message.id}'),
                      onTap: _rewriting ? null : onRerun,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: _kSurface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _kBorderSubtle),
                        ),
                        child: Icon(
                          Icons.cached,
                          size: 18,
                          color: _kTextSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                FilledButton(
                  onPressed: () =>
                      context.push('/groups/$groupId/review/${message.id}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _kPrimary,
                    foregroundColor: Brand.onAccent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Review & Decide',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(width: 5),
                      Icon(PhosphorIconsRegular.arrowRight, size: 14),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DecidedRow extends StatelessWidget {
  const _DecidedRow({required this.message, required this.groupId});

  final RawMessage message;
  final String groupId;

  @override
  Widget build(BuildContext context) {
    final accepted = message.status == MessageStatus.accepted;
    final when = message.decidedAt;
    return Row(
      key: ValueKey('decided-${message.id}'),
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: accepted ? _kPrimary : _kSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: accepted ? _kPrimary : _kBorderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  accepted
                      ? PhosphorIconsRegular.check
                      : PhosphorIconsRegular.x,
                  size: 13,
                  color: accepted ? Brand.onAccent : _kTextSecondary,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    '${accepted ? 'APPROVED' : 'REJECTED'}'
                    '${when == null ? '' : ' · ${formatWhen(when)}'}',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: accepted ? Brand.onAccent : _kTextPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () =>
              context.push('/groups/$groupId/review/${message.id}'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _kTextPrimary,
            side: BorderSide(color: _kBorderSubtle),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: const Text(
            'View',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _EmptyReviewState extends StatelessWidget {
  const _EmptyReviewState({required this.hPad});

  final double hPad;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: _kSurfaceMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _kBorderSubtle),
              ),
              child: Icon(
                Icons.task_alt_outlined,
                size: 24,
                color: _kTextSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              AppStrings.reviewEmpty,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: _kTextSecondary,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Accept all (N)" in the queue header (Run 149).
class _AcceptAllButton extends StatelessWidget {
  const _AcceptAllButton({
    required this.count,
    required this.busy,
    required this.onPressed,
    this.compact = false,
  });

  final int count;
  final bool busy;
  final VoidCallback onPressed;

  /// Phones: a short "All (3)" so the header never overflows.
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: FilledButton.icon(
      key: const ValueKey('accept-all'),
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: Brand.accent,
        foregroundColor: Brand.onAccent,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: const StadiumBorder(),
      ),
      icon: busy
          ? SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Brand.onAccent,
              ),
            )
          : const Icon(PhosphorIconsRegular.checks, size: 16),
      label: Text(
        compact ? 'All ($count)' : 'Accept all ($count)',
        semanticsLabel: count == 1
            ? 'Accept 1 ready message'
            : 'Accept all $count ready messages',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    ),
  );
}
