import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'package:talk_it_out/features/groups/chat_image.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/features/review/moderation_notes.dart';

// Stitch Monochrome Precision Tokens
Color get _kPrimary => Brand.accent;
Color get _kSurface => Brand.card;
Color get _kSurfaceMuted => Brand.muted;
Color get _kSurfaceSubtle => Brand.canvas;
Color get _kBorderSubtle => Brand.border;
Color get _kBorderStrong => Brand.borderStrong;
Color get _kTextPrimary => Brand.ink;
Color get _kTextSecondary => Brand.inkSoft;
Color get _kError => Brand.danger;

class ReviewDetailScreen extends ConsumerStatefulWidget {
  const ReviewDetailScreen({
    required this.groupId,
    required this.messageId,
    super.key,
  });

  final String groupId;
  final String messageId;

  @override
  ConsumerState<ReviewDetailScreen> createState() => _ReviewDetailScreenState();
}

class _ReviewDetailScreenState extends ConsumerState<ReviewDetailScreen> {
  Timer? _timer;
  var _busy = false;
  var _diffActive = false;
  String? _error;

  /// When this screen last asked for a new rewrite. The message's own
  /// time is when it was sent, which can be days before a retry.
  DateTime? _rewriteRequestedAt;

  ReviewKey get _key => (groupId: widget.groupId, messageId: widget.messageId);

  @override
  void initState() {
    super.initState();
    // Only refetches while the rewrite is still on its way (a warm model
    // answers in about 2 s), so a finished rewrite shows up quickly.
    _timer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _refreshPipeline(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _refreshPipeline() {
    final message = ref.read(reviewDetailProvider(_key)).value;
    if (message == null) return;
    final waiting =
        message.pipelineStatus == PipelineStatus.queued ||
        message.pipelineStatus == PipelineStatus.processing;
    if (waiting) ref.invalidate(reviewDetailProvider(_key));
  }

  bool _rewriting(RawMessage message) =>
      message.pipelineStatus == PipelineStatus.queued ||
      message.pipelineStatus == PipelineStatus.processing;

  Future<void> _requestRewrite() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(reviewRepositoryProvider).requestRewrite(widget.messageId);
      _rewriteRequestedAt = DateTime.now().toUtc();
      ref.invalidate(reviewDetailProvider(_key));
      ref.invalidate(reviewQueueProvider(widget.groupId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.rewriteRequested)),
        );
      }
    } on RepositoryException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = AppStrings.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide({required bool accept}) async {
    Haptics.decide();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(reviewRepositoryProvider);
      if (accept) {
        await repo.accept(widget.messageId);
      } else {
        await repo.reject(widget.messageId);
      }
      ref.invalidate(reviewQueueProvider(widget.groupId));
      ref.invalidate(reviewCountsProvider(widget.groupId));
      ref.invalidate(reviewHistoryProvider);
      ref.invalidate(reviewDetailProvider(_key));
      ref.invalidate(groupMessagesProvider(widget.groupId));
      ref.invalidate(myMessagesProvider(widget.groupId));
      ref.invalidate(groupsProvider);
      if (mounted) Navigator.of(context).maybePop();
    } on RepositoryException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = AppStrings.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(reviewDetailProvider(_key));
    final groupAsync = ref.watch(groupDetailProvider(widget.groupId));
    final groupAgenda = groupAsync.value?.agenda ?? 'Group Review';
    final message = detail.value;

    return Scaffold(
      backgroundColor: _kSurface,
      appBar: _ReviewDetailAppBar(
        onNewRewrite:
            message == null ||
                _busy ||
                _rewriting(message) ||
                message.status != MessageStatus.pending
            ? null
            : _requestRewrite,
      ),
      body: AsyncBody(
        status: asyncStatus(detail, isEmpty: false),
        errorMessage: errorText(detail.error),
        onRetry: () => ref.invalidate(reviewDetailProvider(_key)),
        empty: const SizedBox.shrink(),
        child: message == null
            ? const SizedBox.shrink()
            : ReviewDetailBody(
                message: message,
                groupAgenda: groupAgenda,
                busy: _busy,
                diffActive: _diffActive,
                error: _error,
                onToggleDiff: () => setState(() => _diffActive = !_diffActive),
                onAccept: () => _decide(accept: true),
                onReject: () => _decide(accept: false),
                onNewRewrite: _requestRewrite,
                rewriteRequestedAt: _rewriteRequestedAt,
              ),
      ),
    );
  }
}

class _ReviewDetailAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const _ReviewDetailAppBar({this.onNewRewrite});

  /// Null while a rewrite is already being prepared or a decision is busy.
  final VoidCallback? onNewRewrite;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= 900;
    final isMobile = screenWidth < 600;
    final hPad = isDesktop ? (screenWidth - 860) / 2 : (isMobile ? 12.0 : 16.0);

    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: Brand.card,
        border: Border(bottom: BorderSide(color: Brand.border)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: Row(
            children: [
              IconButton(
                icon: const BackDisc(),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 8),
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: Brand.accent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Center(
                  child: Text(
                    'T',
                    style: TextStyle(
                      color: Brand.onAccent,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TALK IT OUT',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.1,
                      color: Brand.inkSoft,
                    ),
                  ),
                  Text(
                    AppStrings.reviewTitle,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.015,
                      color: Brand.ink,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              PopupMenuButton<String>(
                key: const ValueKey('review-menu'),
                tooltip: 'More',
                icon: Icon(
                  PhosphorIconsRegular.dotsThreeVertical,
                  size: 20,
                  color: Brand.inkSoft,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                onSelected: (_) => onNewRewrite?.call(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'rewrite',
                    enabled: onNewRewrite != null,
                    child: const Row(
                      children: [
                        Icon(Icons.cached, size: 18),
                        SizedBox(width: 10),
                        Text(AppStrings.newRewrite),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: Brand.soft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Brand.border),
                ),
                child: Icon(
                  PhosphorIconsRegular.user,
                  size: 18,
                  color: Brand.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ReviewDetailBody extends StatelessWidget {
  const ReviewDetailBody({
    required this.message,
    required this.groupAgenda,
    required this.busy,
    required this.diffActive,
    required this.onToggleDiff,
    required this.onAccept,
    required this.onReject,
    this.onNewRewrite,
    this.error,
    this.rewriteRequestedAt,
    super.key,
  });

  final RawMessage message;
  final String groupAgenda;
  final bool busy;
  final bool diffActive;
  final VoidCallback onToggleDiff;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  /// Asks the AI for a new rewrite (`API.md` 43).
  final VoidCallback? onNewRewrite;
  final String? error;

  /// When a new rewrite was last asked for on this screen, if ever.
  final DateTime? rewriteRequestedAt;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= 900;
    final isMobile = screenWidth < 600;
    final hPad = isDesktop ? (screenWidth - 860) / 2 : (isMobile ? 12.0 : 20.0);

    return Stack(
      children: [
        Positioned.fill(
          child: ListView(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 120),
            children: [
              // 1. Submission Title Block
              _SubmissionHeader(
                messageId: message.id,
                agenda: groupAgenda,
                status: message.status,
              ),
              const SizedBox(height: 16),

              // 2. Metadata Card
              _MetadataCard(message: message),
              const SizedBox(height: 16),

              // 3. Section Title & Toggle
              _SectionToggleBar(diffActive: diffActive, onToggle: onToggleDiff),
              const SizedBox(height: 12),

              if (message.moderationFlags.isNotEmpty) ...[
                ModerationFlagChips(message: message),
                const SizedBox(height: 10),
              ],
              // 4. Card 1: Original Contributor Draft
              _OriginalDraftCard(message: message),
              if (message.rewrittenText == null &&
                  message.rewriteUnavailable) ...[
                const SizedBox(height: 10),
                RewriteReasonNote(message: message),
              ],
              if (message.attachmentId != null) ...[
                const SizedBox(height: 12),
                _AttachedImageCard(message: message),
              ],
              const SizedBox(height: 16),

              // 5. Card 2: the AI rewrite
              _AiProposalCard(
                message: message,
                diffActive: diffActive,
                busy: busy,
                onNewRewrite: onNewRewrite,
                rewriteRequestedAt: rewriteRequestedAt,
              ),
              const SizedBox(height: 16),

              if (error != null) ...[
                const SizedBox(height: 16),
                _ErrorBanner(error: error!),
              ],
            ],
          ),
        ),

        // 7. Fixed Bottom Actions Dock
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: message.status == MessageStatus.pending
              ? _FixedActionDock(
                  hPad: hPad,
                  busy: busy,
                  // Publishing needs a finished rewrite.
                  canPublish: _rewriteReady(message),
                  onAccept: onAccept,
                  onReject: onReject,
                )
              : _DecidedDock(hPad: hPad),
        ),
      ],
    );
  }
}

// ─── 1. Header with submission number & pending status ───────────────────────

class _SubmissionHeader extends StatelessWidget {
  const _SubmissionHeader({
    required this.messageId,
    required this.agenda,
    required this.status,
  });

  final String messageId;
  final String agenda;
  final MessageStatus status;

  @override
  Widget build(BuildContext context) {
    final subId = messageId.length > 5
        ? messageId.substring(messageId.length - 4).toUpperCase()
        : messageId.toUpperCase();

    return Container(
      padding: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _kBorderSubtle)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'REVIEW SUBMISSION #$subId',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.12,
                    fontWeight: FontWeight.w600,
                    color: _kTextSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  agenda,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.02,
                    color: _kTextPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: _kSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _kBorderStrong, width: 1.2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0A000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: _kPrimary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  status == MessageStatus.pending
                      ? 'PENDING REVIEW'
                      : status == MessageStatus.accepted
                      ? 'ACCEPTED'
                      : 'REJECTED',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.06,
                    color: _kTextPrimary,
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

// ─── 2. Metadata Card ────────────────────────────────────────────────────────

class _MetadataCard extends StatelessWidget {
  const _MetadataCard({required this.message});

  final RawMessage message;

  @override
  Widget build(BuildContext context) {
    // Controllers see the sender even when the message is anonymous.
    final senderLabel = message.senderName;

    final score = message.relevanceScore;
    final relevance = message.relevanceLabel != null
        ? relevanceText(message.relevanceLabel!)
        : 'Not scored yet';
    final scoreText = score == null
        ? relevance
        : '$relevance (${(score * 100).round()}% score)';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kSurfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: _kSurface,
              shape: BoxShape.circle,
              border: Border.all(color: _kBorderSubtle),
            ),
            child: Icon(
              message.isAnonymous
                  ? Icons.visibility_off_outlined
                  : PhosphorIconsRegular.user,
              size: 18,
              color: _kTextSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        senderLabel,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _kTextPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(
                      PhosphorIconsFill.shieldCheck,
                      size: 14,
                      color: _kTextSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Received ${formatWhen(message.createdAt)}',
                  style: TextStyle(fontSize: 12, color: _kTextSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: _kSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _kBorderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  message.relevanceLabel == null
                      ? Icons.hourglass_empty
                      : PhosphorIconsFill.checkCircle,
                  size: 14,
                  color: message.relevanceLabel == null
                      ? _kTextSecondary
                      : _kTextPrimary,
                ),
                const SizedBox(width: 4),
                Text(
                  scoreText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _kTextPrimary,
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

// ─── 3. Section Title Bar & Focus Diff Toggle ────────────────────────────────

class _SectionToggleBar extends StatelessWidget {
  const _SectionToggleBar({required this.diffActive, required this.onToggle});

  final bool diffActive;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          'ORIGINAL AND REWRITE',
          style: TextStyle(
            fontSize: 12,
            letterSpacing: 0.08,
            fontWeight: FontWeight.w600,
            color: _kTextSecondary,
          ),
        ),
        InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  PhosphorIconsRegular.slidersHorizontal,
                  size: 14,
                  color: _kTextPrimary,
                ),
                const SizedBox(width: 5),
                Text(
                  diffActive ? 'Hide changes' : 'Show changes',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ─── 4. Card 1: Original Contributor Draft ───────────────────────────────────

class _OriginalDraftCard extends StatelessWidget {
  const _OriginalDraftCard({required this.message});

  final RawMessage message;

  @override
  Widget build(BuildContext context) {
    final words = message.originalText
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .length;
    final intentScore = message.intentPreservationScore;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Brand.soft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kBorderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    PhosphorIconsRegular.notePencil,
                    size: 17,
                    color: _kTextSecondary,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Original (only you can see this)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.08,
                      color: _kTextSecondary,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: _kSurfaceMuted,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _kBorderSubtle),
                ),
                child: Text(
                  '$words words',
                  style: TextStyle(fontSize: 11, color: _kTextSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              '“${message.originalText}”',
              style: TextStyle(
                fontSize: 15,
                height: 22 / 15,
                color: _kTextPrimary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: _kSurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _kBorderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      PhosphorIconsRegular.info,
                      size: 13,
                      color: _kTextSecondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      message.isAnonymous
                          ? AppStrings.anonymousFlag
                          : 'Sent with name',
                      style: TextStyle(fontSize: 11, color: _kTextSecondary),
                    ),
                  ],
                ),
              ),
              Text(
                intentScore == null
                    ? 'Meaning kept: not scored yet'
                    : 'Meaning kept: ${(intentScore * 100).round()}%',
                style: TextStyle(fontSize: 11, color: _kTextSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── 5. Card 2: the AI rewrite ───────────────────────────────────────────────

class _AiProposalCard extends StatelessWidget {
  const _AiProposalCard({
    required this.message,
    required this.diffActive,
    required this.busy,
    this.onNewRewrite,
    this.rewriteRequestedAt,
  });

  final RawMessage message;
  final bool diffActive;
  final bool busy;
  final VoidCallback? onNewRewrite;
  final DateTime? rewriteRequestedAt;

  bool get _waiting =>
      message.pipelineStatus == PipelineStatus.queued ||
      message.pipelineStatus == PipelineStatus.processing;

  /// Still waiting after this long means something is slow (a busy or
  /// cold model); offer to try again. Counted from the later of when the
  /// message was sent and when a new rewrite was asked for, so an old
  /// message is not called slow the moment it is retried.
  bool get _slow {
    if (!_waiting) return false;
    final sent = message.createdAt.toUtc();
    final retried = rewriteRequestedAt?.toUtc();
    final since = retried != null && retried.isAfter(sent) ? retried : sent;
    return DateTime.now().toUtc().difference(since) >
        const Duration(minutes: 2);
  }

  String get _rewriteText => message.rewrittenText?.trim() ?? '';

  @override
  Widget build(BuildContext context) {
    final ready = _rewriteReady(message);
    final (badge, badgeDark) = ready
        ? ('READY', true)
        : _waiting
        ? ('REWRITING', false)
        : ('NOT AVAILABLE', false);
    return Container(
      key: const ValueKey('rewrite-card'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _kSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kBorderSubtle),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      // The black left edge from the Stitch export, clipped to the card.
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: ready ? _kPrimary : _kBorderSubtle,
              width: 4,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(PhosphorIconsRegular.sparkle, size: 18, color: _kPrimary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'AI rewrite (what the group will see)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: _kTextPrimary,
                    ),
                  ),
                ),
                Container(
                  key: ValueKey('rewrite-badge-$badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: badgeDark ? _kPrimary : _kSurfaceSubtle,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: badgeDark ? _kPrimary : _kBorderSubtle,
                    ),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: badgeDark ? Brand.onAccent : _kTextSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (ready)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _kSurfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _kBorderSubtle),
                ),
                child: diffActive
                    ? _buildHighlightedProposal(_rewriteText)
                    : Text(
                        _rewriteText,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: _kTextPrimary,
                        ),
                      ),
              )
            else if (_waiting)
              _StatusPanel(
                key: const ValueKey('rewrite-waiting'),
                icon: null,
                title: _slow
                    ? 'This is taking longer than usual'
                    : 'The AI is rewriting this message',
                body: _slow
                    ? 'The rewrite service may be busy. You can wait, ask for a new rewrite, or reject the message.'
                    : 'This usually takes a few seconds. This page updates by itself.',
                action: _slow ? 'Try a new rewrite' : null,
                onAction: busy ? null : onNewRewrite,
              )
            else
              _StatusPanel(
                key: const ValueKey('rewrite-failed'),
                icon: PhosphorIconsRegular.warningCircle,
                title: 'The AI could not rewrite this message',
                body: 'Ask for a new rewrite, or reject the message. Only a rewrite can be published, so the original wording never reaches the group.',
                action: 'Try a new rewrite',
                onAction: busy ? null : onNewRewrite,
              ),
            if (ready) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (message.intentPreservationScore != null)
                    _RationalePill(
                      text:
                          'Meaning kept: ${(message.intentPreservationScore! * 100).round()}%',
                    ),
                  if (message.relevanceLabel != null)
                    _RationalePill(
                      text: relevanceText(message.relevanceLabel!),
                    ),
                  _RationalePill(
                    text: _changedLabel(_changedWords(_rewriteText)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _changedLabel(int n) => switch (n) {
    0 => 'Wording kept',
    1 => '1 word changed',
    _ => '$n words changed',
  };

  static final _word = RegExp(r"[A-Za-z0-9']+");

  Set<String> get _originalWords => _word
      .allMatches(message.originalText.toLowerCase())
      .map((m) => m[0]!)
      .toSet();

  int _changedWords(String text) {
    final original = _originalWords;
    return _word
        .allMatches(text.toLowerCase())
        .where((m) => !original.contains(m[0]))
        .length;
  }

  /// Highlights the words in the rewrite that are not in the original.
  Widget _buildHighlightedProposal(String text) {
    final original = _originalWords;
    final spans = <TextSpan>[];
    var last = 0;
    for (final match in _word.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(text: text.substring(last, match.start)));
      }
      final changed = !original.contains(match[0]!.toLowerCase());
      spans.add(
        TextSpan(
          text: match[0],
          style: changed
              ? TextStyle(
                  backgroundColor: _kSurfaceMuted,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationThickness: 1.5,
                  decorationColor: _kPrimary,
                )
              : null,
        ),
      );
      last = match.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 15, height: 1.5, color: _kTextPrimary),
        children: spans,
      ),
    );
  }
}

class _RationalePill extends StatelessWidget {
  const _RationalePill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: _kSurfaceSubtle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _kBorderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIconsRegular.check, size: 13, color: _kTextPrimary),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: _kTextPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── 7. Fixed Bottom Action Dock ─────────────────────────────────────────────

/// Shown instead of Accept / Reject once a message is decided.
class _DecidedDock extends StatelessWidget {
  const _DecidedDock({required this.hPad});

  final double hPad;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('decided-dock'),
      padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 18),
      decoration: BoxDecoration(
        color: _kSurface,
        border: Border(top: BorderSide(color: _kBorderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Icon(
              PhosphorIconsRegular.lockSimple,
              size: 16,
              color: _kTextSecondary,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                AppStrings.reviewDecidedNote,
                style: TextStyle(fontSize: 12, color: _kTextSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A rewrite the controller can publish.
bool _rewriteReady(RawMessage m) =>
    !m.rewriteUnavailable &&
    m.pipelineStatus == PipelineStatus.done &&
    (m.rewrittenText?.trim().isNotEmpty ?? false);

class _FixedActionDock extends StatelessWidget {
  const _FixedActionDock({
    required this.hPad,
    required this.busy,
    required this.canPublish,
    required this.onAccept,
    required this.onReject,
  });

  final double hPad;
  final bool busy;
  final bool canPublish;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _kSurface,
        border: Border(top: BorderSide(color: _kBorderSubtle)),
        boxShadow: [
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 10,
            offset: Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  // Reject button (Outlined)
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: busy ? null : onReject,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _kTextPrimary,
                          backgroundColor: _kSurface,
                          side: BorderSide(color: _kBorderStrong, width: 1.2),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Icon(PhosphorIconsRegular.x, size: 18),
                            SizedBox(width: 8),
                            Text(
                              'Reject',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Accept / Publish button (Solid Black)
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: busy || !canPublish ? null : onAccept,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _kPrimary,
                          foregroundColor: Brand.onAccent,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: busy
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Brand.onAccent,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: const [
                                  Icon(Icons.task_alt, size: 18),
                                  SizedBox(width: 8),
                                  Text(
                                    'Publish rewrite',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Brand.dangerSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _kError.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsRegular.warningCircle, size: 16, color: _kError),
          const SizedBox(width: 8),
          Expanded(
            child: Text(error, style: TextStyle(fontSize: 13, color: _kError)),
          ),
        ],
      ),
    );
  }
}

/// The photo sent with the message. Published with the rewrite on accept,
/// deleted on reject. Hidden photo details were removed on upload.
class _AttachedImageCard extends StatelessWidget {
  const _AttachedImageCard({required this.message});

  final RawMessage message;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('review-image'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Brand.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsRegular.image, size: 16, color: Brand.inkSoft),
              SizedBox(width: 6),
              Text(
                'ATTACHED PHOTO',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: Brand.inkSoft,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Published with the rewrite if you accept. Check it does not '
            'show who sent it.',
            style: TextStyle(fontSize: 11.5, color: Brand.inkSoft),
          ),
          const SizedBox(height: 10),
          ChatImage(
            groupId: message.groupId,
            attachmentId: message.attachmentId!,
            maxHeight: 320,
          ),
        ],
      ),
    );
  }
}

/// Explains a rewrite that is not ready yet, with an optional action.
class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
    super.key,
  });

  /// Null shows a progress spinner.
  final IconData? icon;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kSurfaceSubtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _kBorderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: icon == null
                ? const CircularProgressIndicator(strokeWidth: 2)
                : Icon(icon, size: 20, color: _kTextPrimary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _kTextPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: _kTextSecondary,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('rewrite-retry'),
                    onPressed: onAction,
                    icon: const Icon(
                      PhosphorIconsRegular.arrowClockwise,
                      size: 16,
                    ),
                    label: Text(action!),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
