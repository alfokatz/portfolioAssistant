import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/domain/use_cases/get_current_price_use_case.dart';
import 'package:portfolio_assistant/features/allocation/providers/allocation_provider.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/next_step_chips.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/domain/holding_change_simulation.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/view/widgets/simulation_result_view.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/segmented_choice.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/ticker_search_sheet.dart';

/// "¿Cómo quedaría tu cartera?": la hoja nativa de `next_step_sheet_simulate`.
/// El ticker viene prellenado solo si pasó por un chip válido (O3.1); el
/// monto SIEMPRE arranca vacío (O3.2). El resultado no tiene verde/rojo y
/// después no ofrece "Registrar compra" (O3.5). Gratis: no consume consulta.
class SimulateHoldingSheet extends ConsumerStatefulWidget {
  const SimulateHoldingSheet({super.key, this.ticker});

  /// Prellenado solo si vino de un chip que ya pasó la regla del ticker.
  final String? ticker;

  static Future<void> show(BuildContext context, {String? ticker}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => SimulateHoldingSheet(ticker: ticker),
      );

  @override
  ConsumerState<SimulateHoldingSheet> createState() =>
      _SimulateHoldingSheetState();
}

class _SimulateHoldingSheetState extends ConsumerState<SimulateHoldingSheet> {
  final _amount = TextEditingController();
  String? _ticker;
  SimSide _side = SimSide.add;
  bool _loading = false;
  String? _error;
  SimResult? _result;

  @override
  void initState() {
    super.initState();
    _ticker = widget.ticker?.trim().toUpperCase();
    if (_ticker != null && _ticker!.isEmpty) _ticker = null;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickTicker() async {
    final picked = await TickerSearchSheet.show(
      context,
      title: 'sim_sheet_ticker'.tr(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _ticker = picked.toUpperCase();
      _result = null;
      _error = null;
    });
  }

  Future<void> _calculate() async {
    final ticker = _ticker;
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (ticker == null) {
      setState(() => _error = 'sim_sheet_ticker'.tr());
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = 'sim_error_amount'.tr());
      return;
    }
    final valuations =
        ref.read(homeProvider.select((s) => s.summary))?.valuations ?? const [];
    final normalized = DiagnosisMath.normalizeSymbol(ticker);
    final held = [
      for (final v in valuations)
        if (v.marketValue > 0 &&
            DiagnosisMath.normalizeSymbol(v.position.ticker) == normalized)
          v,
    ];
    if (_side == SimSide.sell && held.isEmpty) {
      setState(
        () => _error = 'sim_error_not_held'.tr(namedArgs: {'ticker': ticker}),
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    double? price;
    if (held.isNotEmpty) {
      price = held.first.currentPrice;
    } else {
      // Un ticker que no tiene necesita datos de mercado: Premium.
      final tier = ref.read(subscriptionProvider).tier;
      if (!PlanMatrix.allows(tier, PlanFeature.marketData)) {
        setState(() => _loading = false);
        await SubscriptionPaywallSheet.show(
          context,
          ref,
          reason: PaywallReason.marketDataLocked,
          source: PaywallSource.simulate,
          lockedFeature: PlanFeature.marketData,
        );
        return;
      }
      final fetched = await ref
          .read(getCurrentPriceUseCaseProvider)
          .call(params: ticker);
      price = fetched.fold<double?>((_) => null, (p) => p);
    }
    if (!mounted) return;
    if (price == null || !price.isFinite || price <= 0) {
      setState(() {
        _loading = false;
        _error = 'sim_error_price'.tr();
      });
      return;
    }
    final saved = ref.read(allocationProvider).saved;
    final outcome = HoldingChangeSimulator.run(
      SimInputs(
        valuations: valuations,
        ticker: ticker,
        side: _side,
        amountUsd: amount,
        priceUsd: price,
        priceAsOf: DateTime.now(),
        priceDelayed: true,
        plan: saved.isEmpty ? null : saved,
      ),
    );
    final error = outcome.error;
    setState(() {
      _loading = false;
      _result = outcome.result;
      _error = switch (error) {
        null => null,
        SimError.notHeld => 'sim_error_not_held'.tr(
          namedArgs: {'ticker': ticker},
        ),
        SimError.exceedsHolding => 'sim_error_exceeds'.tr(
          namedArgs: {'ticker': ticker},
        ),
        SimError.invalidAmount => 'sim_error_amount'.tr(),
      };
    });
    if (outcome.result != null) {
      ref.read(productEventsProvider).log(ProductEvent.simulateRun, {
        'side': _side.wire,
        'surface': 'sheet',
        'held': held.isNotEmpty,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final ticker = _ticker;
    final result = _result;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.pageHorizontal,
          AppDimens.sp8,
          AppDimens.pageHorizontal,
          AppDimens.sp24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'sim_sheet_title'.tr(),
                style: tt.titleLarge?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: AppDimens.sp16),
            SegmentedChoice<SimSide>(
              options: [
                (value: SimSide.add, label: 'sim_sheet_side_add'.tr()),
                (value: SimSide.sell, label: 'sim_sheet_side_sell'.tr()),
              ],
              selected: _side,
              onChanged:
                  (s) => setState(() {
                    _side = s;
                    _result = null;
                    _error = null;
                  }),
            ),
            const SizedBox(height: AppDimens.sp12),
            InkWell(
              onTap: _pickTicker,
              borderRadius: BorderRadius.circular(AppDimens.radiusLg),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'sim_sheet_ticker'.tr(),
                  suffixIcon: const Icon(Icons.search_rounded),
                ),
                child: Text(
                  ticker ?? '',
                  style: tt.titleMedium?.copyWith(color: colors.textPrimary),
                ),
              ),
            ),
            const SizedBox(height: AppDimens.sp12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              onChanged: (_) {
                if (_error != null || _result != null) {
                  setState(() {
                    _error = null;
                    _result = null;
                  });
                }
              },
              style: tt.titleMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              decoration: InputDecoration(
                labelText: 'sim_sheet_amount'.tr(),
                prefixText: '\$ ',
                errorText: _error,
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: AppDimens.sp16),
            PositionPrimaryButton(
              label: 'sim_sheet_calculate'.tr(),
              loading: _loading,
              onPressed: _calculate,
            ),
            if (result != null) ...[
              const SizedBox(height: AppDimens.sectionGap),
              SimulationResultView(
                result: result,
                // Después de simular: alerta, seguimiento y cartera; nunca
                // comprar o vender (O3.5).
                chips: NextStepChips(
                  steps: [
                    NextSteps.createAlert(result.ticker),
                    NextSteps.openPortfolio(),
                  ],
                  surface: NextStepSurface.answer,
                  onAsk: (_) {},
                  askEnabled: false,
                  policy: NextStepTickerPolicy(userNamed: [result.ticker]),
                  beforeNavigate: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
