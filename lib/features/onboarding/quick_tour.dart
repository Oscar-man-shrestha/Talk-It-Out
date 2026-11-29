import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';

/// The quick tour (Run 149): a first-time guide through the app. It opens
/// by itself once after a new account finishes the welcome screen, and any
/// time from Settings. Each step switches to the tab it talks about, so the
/// real screen shows behind the card.
class QuickTourNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  /// Ask the shell to show the tour on its next frame.
  void request() => state = true;

  void done() => state = false;
}

final quickTourProvider = NotifierProvider<QuickTourNotifier, bool>(
  QuickTourNotifier.new,
);

class TourStep {
  const TourStep(this.icon, this.title, this.body, {this.branch});

  final IconData icon;
  final String title;
  final String body;

  /// The bottom-bar tab to show behind the card (0 Groups, 1 Feed,
  /// 2 Alerts, 3 Profile), or null to stay put.
  final int? branch;
}

const tourSteps = <TourStep>[
  TourStep(
    PhosphorIconsRegular.usersThree,
    'Groups: say it safely',
    'Every message is rewritten for tone by AI, then the group controller approves it. Tick "Anonymous message" before Send to hide your name from the group. The controller still sees who wrote it.',
    branch: 0,
  ),
  TourStep(
    PhosphorIconsRegular.compass,
    'Feed: ask, answer, team up',
    'Posts carry labels: Doubt, Help, Collab, Work, Resource, Event and more. AI suggests the label as you write. For You learns from your interests.',
    branch: 1,
  ),
  TourStep(
    PhosphorIconsRegular.magnifyingGlass,
    'Find people',
    'Find people from your branch, your college and your city, filter by tech (ML, NLP, web...) and open X-style profiles with all their posts.',
    branch: 1,
  ),
  TourStep(
    PhosphorIconsRegular.bell,
    'Alerts',
    'Answers to your questions, messages published, invites and mentions all land here.',
    branch: 2,
  ),
  TourStep(
    PhosphorIconsRegular.userCircle,
    'Your profile',
    'Add a photo, skills and interests. Settings has dark mode, blocked people and Premium.',
    branch: 3,
  ),
  TourStep(
    PhosphorIconsRegular.shieldCheck,
    'A safe place',
    'Hate speech, threats, scams, spam and harmful promotion are blocked before they are posted. Breaking the rules suspends and then bans the account. Report anything from the ... menu.',
  ),
];

/// Shows the tour over the shell. [goBranch] switches tabs behind it.
Future<void> showQuickTour(
  BuildContext context, {
  required void Function(int branch) goBranch,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Quick tour',
    barrierColor: const Color(0x8A000000),
    pageBuilder: (ctx, _, _) => _TourCard(goBranch: goBranch),
  );
}

class _TourCard extends StatefulWidget {
  const _TourCard({required this.goBranch});

  final void Function(int branch) goBranch;

  @override
  State<_TourCard> createState() => _TourCardState();
}

class _TourCardState extends State<_TourCard> {
  var _i = 0;

  void _show(int i) {
    setState(() => _i = i);
    final branch = tourSteps[i].branch;
    if (branch != null) widget.goBranch(branch);
  }

  // The first card opens over wherever the person chose to start; the tour
  // switches tabs only when they step through it.
  @override
  Widget build(BuildContext context) {
    final step = tourSteps[_i];
    final last = _i == tourSteps.length - 1;
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Material(
              key: const ValueKey('quick-tour'),
              color: Brand.card,
              borderRadius: BorderRadius.circular(22),
              elevation: 12,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Brand.accent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            step.icon,
                            color: Brand.onAccent,
                            size: 22,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${_i + 1} of ${tourSteps.length}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Brand.inkSoft,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      step.title,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: Brand.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      step.body,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: Brand.inkSoft,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        for (var d = 0; d < tourSteps.length; d++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.only(right: 5),
                            width: d == _i ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: d == _i ? Brand.ink : Brand.border,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        const Spacer(),
                        if (!last)
                          TextButton(
                            key: const ValueKey('tour-skip'),
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Skip'),
                          ),
                        if (_i > 0)
                          IconButton(
                            tooltip: 'Back',
                            onPressed: () => _show(_i - 1),
                            icon: const Icon(PhosphorIconsRegular.arrowLeft),
                          ),
                        FilledButton(
                          key: const ValueKey('tour-next'),
                          onPressed: last
                              ? () => Navigator.of(context).pop()
                              : () => _show(_i + 1),
                          style: FilledButton.styleFrom(
                            backgroundColor: Brand.accent,
                            minimumSize: const Size(0, 44),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(last ? 'Start' : 'Next'),
                        ),
                      ],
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

/// Opens the tour when [quickTourProvider] asks for it. Wraps the shell.
class QuickTourHost extends ConsumerStatefulWidget {
  const QuickTourHost({super.key, required this.shell, required this.child});

  final StatefulNavigationShell shell;
  final Widget child;

  @override
  ConsumerState<QuickTourHost> createState() => _QuickTourHostState();
}

class _QuickTourHostState extends ConsumerState<QuickTourHost> {
  var _open = false;

  void _maybeOpen() {
    if (_open || !ref.read(quickTourProvider)) return;
    _open = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showQuickTour(context, goBranch: (b) => widget.shell.goBranch(b));
      ref.read(quickTourProvider.notifier).done();
      _open = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(quickTourProvider, (_, on) {
      if (on) _maybeOpen();
    });
    _maybeOpen();
    return widget.child;
  }
}
