import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/features/premium/data/billing_repository.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/back_disc.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/floating_emblem.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';
import 'package:talk_it_out/core/ui/surfaces.dart';
import 'package:talk_it_out/features/premium/data/premium_models.dart';
import 'package:talk_it_out/features/premium/premium_providers.dart';
import 'package:talk_it_out/features/premium/plan_compare.dart';
import 'package:talk_it_out/features/premium/store_purchases.dart';

/// Premium (`docs/PREMIUM_PLAN.md`): Free stays complete; Premium adds new
/// tools for ₹99 a month, sold through the app stores on phones.
class PremiumScreen extends ConsumerStatefulWidget {
  const PremiumScreen({super.key});

  @override
  ConsumerState<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends ConsumerState<PremiumScreen> {
  var _busy = false;
  String? _storePrice;

  @override
  void initState() {
    super.initState();
    _loadPrice();
  }

  Future<void> _loadPrice() async {
    final store = ref.read(storePurchasesProvider);
    if (!store.available) return;
    final price = await store.monthlyPrice();
    if (mounted && price != null) setState(() => _storePrice = price);
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _buy() async {
    tapFeedback();
    setState(() => _busy = true);
    try {
      final outcome = await ref.read(storePurchasesProvider).buy();
      switch (outcome) {
        case PurchaseOutcome.purchased:
          await _refresh();
          _snack(AppStrings.premiumThanks);
        case PurchaseOutcome.cancelled:
          _snack(AppStrings.premiumCancelled);
        case PurchaseOutcome.failed:
          _snack(AppStrings.premiumFailed);
        case PurchaseOutcome.unavailable:
          _snack(AppStrings.premiumStoreUnavailable);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startBeta() async {
    tapFeedback();
    setState(() => _busy = true);
    try {
      final next = await ref.read(billingRepositoryProvider).startBeta();
      ref.invalidate(entitlementsProvider);
      ref.invalidate(betaOfferProvider);
      final end = next.expiresAt;
      _snack(
        end == null
            ? AppStrings.premiumThanks
            : AppStrings.premiumBetaStarted(shortDate(end)),
      );
    } on RepositoryException catch (e) {
      ref.invalidate(betaOfferProvider);
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    try {
      await ref.read(storePurchasesProvider).restore();
      await _refresh();
      _snack(AppStrings.premiumRestored);
    } catch (_) {
      _snack(AppStrings.premiumFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Web (Razorpay) subscriptions are cancelled here; store ones in the store.
  Future<void> _cancelWeb() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.premiumCancelWeb),
        content: const Text(AppStrings.premiumCancelWebConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Premium'),
          ),
          FilledButton(
            key: const ValueKey('premium-cancel-web-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel renewal'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(billingRepositoryProvider).cancelWebSubscription();
      ref.invalidate(entitlementsProvider);
      _snack(AppStrings.premiumCancelledWeb);
    } catch (_) {
      _snack(AppStrings.premiumFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The server decides; a slow webhook is covered by asking it to sync.
  Future<void> _refresh() async {
    try {
      await ref.read(entitlementsProvider.notifier).syncNow();
    } catch (_) {
      ref.invalidate(entitlementsProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ent = ref.watch(entitlementsProvider).value ?? Entitlements.free;
    final store = ref.watch(storePurchasesProvider);
    final beta = ref.watch(betaOfferProvider).value ?? BetaOffer.none;
    final webPayReady = ref.watch(razorpayEnabledProvider).value ?? false;
    final hPad = pageHPad(MediaQuery.sizeOf(context).width, maxContent: 760);
    return Scaffold(
      backgroundColor: Brand.canvas,
      appBar: AppBar(
        // Stays light: the page opens with its own crown header.
        backgroundColor: Brand.canvas,
        foregroundColor: Brand.ink,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        shape: Border(bottom: BorderSide(color: Brand.border)),
        title: const Text('Premium'),
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Close',
          icon: const BackDisc(icon: PhosphorIconsRegular.x),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/profile'),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 32),
        children: [
          const Center(
            child: Reveal(
              child: FloatingEmblem(icon: PhosphorIconsFill.crown, size: 84),
            ),
          ),
          Reveal(
            index: 1,
            child: Text(
              AppStrings.premiumTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
                color: Brand.ink,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Reveal(
            index: 2,
            child: Text(
              AppStrings.premiumTagline,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: Brand.inkSoft,
              ),
            ),
          ),
          const SizedBox(height: 24),
          Reveal(
            index: 3,
            child: ent.premium
                ? _YouArePremium(
                    ent: ent,
                    onCancelWeb:
                        ent.provider == 'razorpay' && ent.willRenew && !_busy
                        ? _cancelWeb
                        : null,
                  )
                : Column(
                    children: [
                      // While payments are off, the free beta comes first.
                      if (beta.available) ...[
                        _BetaCard(
                          days: beta.days,
                          busy: _busy,
                          onStart: _startBeta,
                        ),
                        const SizedBox(height: 12),
                      ],
                      _PriceCard(
                        price: _storePrice ?? AppStrings.premiumPrice,
                        busy: _busy,
                        // On the web, only once Razorpay is set up.
                        available: store.available && (!kIsWeb || webPayReady),
                        unavailableText: kIsWeb
                            ? AppStrings.premiumPaidSoon
                            : AppStrings.premiumStoreUnavailable,
                        onBuy: _buy,
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 22),
          PlanCompare(premium: ent.premium),
          const SizedBox(height: 14),
          const HowYouPay(),
          const SizedBox(height: 14),
          const _NeverSold(),
          const SizedBox(height: 20),
          Text(
            AppStrings.premiumDisclosure,
            key: ValueKey('premium-disclosure'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, height: 1.45, color: Brand.inkSoft),
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              TextButton(
                onPressed: () => context.push('/legal/terms'),
                child: const Text(AppStrings.premiumTerms),
              ),
              TextButton(
                onPressed: () => context.push('/legal/privacy'),
                child: const Text(AppStrings.premiumPrivacy),
              ),
              if (store.available && !kIsWeb)
                TextButton(
                  key: const ValueKey('premium-restore'),
                  onPressed: _busy ? null : _restore,
                  child: const Text(AppStrings.premiumRestore),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Free beta Premium (`API.md` 76): no payment, once per account.
class _BetaCard extends StatelessWidget {
  const _BetaCard({
    required this.days,
    required this.busy,
    required this.onStart,
  });

  final int days;
  final bool busy;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('premium-beta'),
      padding: const EdgeInsets.all(18),
      // Gold-tinted, as in the Stitch Premium export (Run 132).
      decoration: BoxDecoration(
        color: Brand.goldSoft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFC9A227)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                PhosphorIconsRegular.sparkle,
                size: 18,
                color: Color(0xFFC9A227),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppStrings.premiumBetaTitle,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Brand.ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: Brand.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFC9A227)),
                ),
                child: Text(
                  '₹0',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Brand.goldInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            AppStrings.premiumBetaBody(days),
            style: TextStyle(fontSize: 14, height: 1.45, color: Brand.goldInk),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('premium-beta-start'),
              onPressed: busy ? null : onStart,
              style: FilledButton.styleFrom(
                backgroundColor: Brand.accent,
                foregroundColor: Brand.onAccent,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text(AppStrings.premiumBetaStart),
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.price,
    required this.busy,
    required this.available,
    required this.onBuy,
    this.unavailableText = AppStrings.premiumStoreUnavailable,
  });

  final String price;
  final bool busy;
  final bool available;
  final VoidCallback onBuy;

  /// Said instead of the button when paying is not possible here.
  final String unavailableText;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Brand.accent,
        borderRadius: BorderRadius.circular(20),
        boxShadow: Surfaces.raisedShadow,
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                price,
                key: const ValueKey('premium-price'),
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1.2,
                  color: Brand.onAccent,
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  AppStrings.premiumPerMonth,
                  style: TextStyle(
                    fontSize: 14,
                    color: Brand.onAccent.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (available)
            PressScale(
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('premium-subscribe'),
                  onPressed: busy ? null : onBuy,
                  style: FilledButton.styleFrom(
                    backgroundColor: Brand.card,
                    foregroundColor: Brand.ink,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          AppStrings.premiumSubscribe,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            )
          else
            Text(
              unavailableText,
              key: const ValueKey('premium-store-unavailable'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: Brand.onAccent.withValues(alpha: 0.85),
              ),
            ),
          if (available && kIsWeb)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    PhosphorIconsRegular.lockSimple,
                    size: 13,
                    color: Brand.onAccent.withValues(alpha: 0.7),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      AppStrings.premiumWebPayNote,
                      key: const ValueKey('premium-web-pay-note'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Brand.onAccent.withValues(alpha: 0.75),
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

class _YouArePremium extends StatelessWidget {
  const _YouArePremium({required this.ent, this.onCancelWeb});

  final Entitlements ent;

  /// Set for a renewing web (Razorpay) subscription.
  final VoidCallback? onCancelWeb;

  @override
  Widget build(BuildContext context) {
    final end = ent.expiresAt;
    final line = end == null
        ? AppStrings.premiumNoEnd
        : ent.provider == 'beta'
        ? AppStrings.premiumBetaUntil(shortDate(end))
        : (ent.willRenew
              ? AppStrings.premiumRenews(shortDate(end))
              : AppStrings.premiumEnds(shortDate(end)));
    return Container(
      key: const ValueKey('premium-active'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Brand.accentSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Brand.accentBorder),
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsFill.sealCheck, size: 28, color: Brand.accentInk),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.premiumYouHave,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Brand.accentInk,
                  ),
                ),
                Text(
                  line,
                  style: TextStyle(fontSize: 13, color: Brand.accentInk),
                ),
                if (onCancelWeb != null)
                  TextButton(
                    key: const ValueKey('premium-cancel-web'),
                    onPressed: onCancelWeb,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: Brand.accentInk,
                    ),
                    child: const Text(AppStrings.premiumCancelWeb),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What is never for sale, said plainly under the plans.
class _NeverSold extends StatelessWidget {
  const _NeverSold();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(PhosphorIconsRegular.shieldCheck, size: 18, color: Brand.inkSoft),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            AppStrings.premiumNeverSold,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: Brand.inkSoft,
            ),
          ),
        ),
      ],
    );
  }
}

/// "26 Dec 2026".
String shortDate(DateTime d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = d.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}
