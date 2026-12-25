import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/config/subscription_catalog.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';

/// Muestra los planes una sola vez, al volver a la Home después del primer
/// diagnóstico ([plansAfterDiagnosisProvider]), que sigue completo y gratis.
///
/// No aparece si el usuario ya paga, si antes abrió otro paywall, con
/// `plans_after_diagnosis` apagado o si la tienda no devolvió los precios
/// (interrumpir con planes que no se pueden comprar no sirve). Si se fue a
/// otra pantalla, espera a que vuelva a la Home.
class PlansAfterDiagnosisWatcher extends ConsumerStatefulWidget {
  const PlansAfterDiagnosisWatcher({
    super.key,
    required this.isHome,
    required this.child,
    this.settleDelay = const Duration(milliseconds: 600),
  });

  final bool isHome;
  final Widget child;

  /// Lo que se ve la Home antes de abrir la hoja.
  final Duration settleDelay;

  @override
  ConsumerState<PlansAfterDiagnosisWatcher> createState() =>
      _PlansAfterDiagnosisWatcherState();
}

class _PlansAfterDiagnosisWatcherState
    extends ConsumerState<PlansAfterDiagnosisWatcher> {
  Timer? _timer;
  bool _checking = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _ready =>
      mounted &&
      widget.isHome &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      ref.read(plansAfterDiagnosisProvider) &&
      !ref.read(subscriptionProvider).isLoading;

  Future<bool> _shouldOffer() async {
    if (ref.read(subscriptionProvider).tier != SubscriptionTier.free) {
      return false;
    }
    try {
      if (!await ref.read(plansAfterDiagnosisEnabledProvider.future)) {
        return false;
      }
      if (!mounted) return false;
      final offer = await ref
          .read(paywallOfferProvider.future)
          .timeout(const Duration(seconds: 5));
      return const [
        SubscriptionTier.premium,
        SubscriptionTier.gold,
      ].every((tier) => offer.priceOf(tier, BillingPeriod.monthly) != null);
    } catch (_) {
      return false;
    }
  }

  Future<void> _offer() async {
    _timer = null;
    if (!_ready || _checking) return;
    _checking = true;
    final offer = await _shouldOffer();
    _checking = false;
    if (!mounted) return;
    if (!offer) {
      ref.read(plansAfterDiagnosisProvider.notifier).state = false;
      return;
    }
    // Pasó tiempo: si abrió otra cosa, queda pendiente para cuando vuelva.
    if (!_ready) {
      setState(() {});
      return;
    }
    await SubscriptionPaywallSheet.show(
      context,
      ref,
      reason: PaywallReason.afterDiagnosis,
      source: PaywallSource.afterDiagnosis,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(plansAfterDiagnosisProvider);
    ref.watch(subscriptionProvider.select((s) => s.isLoading));
    // Registra la dependencia: se rearma al cerrarse lo que esté encima.
    ModalRoute.of(context);
    if (_ready && !_checking) {
      _timer ??= Timer(widget.settleDelay, _offer);
    } else {
      _timer?.cancel();
      _timer = null;
    }
    return widget.child;
  }
}
