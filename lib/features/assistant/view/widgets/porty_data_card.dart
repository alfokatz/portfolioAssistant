import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_data_card.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/next_step_chips.dart';
import 'package:portfolio_assistant/features/dividends/view/widgets/dividend_estimate_view.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/performance/view/price_performance_view.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/view/widgets/portfolio_xray_view.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/view/widgets/simulation_result_view.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_chat_card.dart';
import 'package:portfolio_assistant/features/statement_import/nav/statement_import_router.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// Cómo terminó la importación que se ofreció en el chat (O4): solo
/// contadores, nunca texto del archivo ni filas. Lo arma
/// [ChatImportOutcome.from] con lo que devuelva el flujo de `statement_import`
/// (`StatementImportResult {saved, capped, max}`).
class ChatImportOutcome {
  const ChatImportOutcome({required this.saved, this.capped = false, this.max});

  final int saved;
  final bool capped;
  final int? max;

  /// `null` si [result] no trae un `saved` numérico (cancelado o sin
  /// resultado).
  static ChatImportOutcome? from(Object? result) {
    if (result == null) return null;
    try {
      final dynamic r = result;
      final saved = r is Map ? r['saved'] : r.saved;
      if (saved is! int) return null;
      final capped = (r is Map ? r['capped'] : r.capped) == true;
      final max = r is Map ? r['max'] : r.max;
      return ChatImportOutcome(
        saved: saved,
        capped: capped,
        max: max is int ? max : null,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Abre el flujo de importación existente con `extra: {source: 'chat'}` y
/// devuelve lo que vuelva. Reemplazable en tests.
typedef ChatImportLauncher = Future<Object?> Function(BuildContext context);

final chatImportLauncherProvider = Provider<ChatImportLauncher>(
  (ref) => StatementImportRouter.openFromChat,
);

/// Una tarjeta de la tanda 3a debajo de la respuesta (fuera del catálogo):
/// marco, chips de próximos pasos y el cuerpo, que es la vista de cada
/// feature (los números y los rótulos obligatorios los dibuja ella).
class PortyDataCardView extends ConsumerWidget {
  const PortyDataCardView({
    super.key,
    required this.card,
    required this.onAsk,
    this.askEnabled = true,
    this.heldTickers = const [],
    this.onImportStarted,
    this.onImportFinished,
    this.beforeNavigate,
  });

  final PortyDataCard card;
  final ValueChanged<String> onAsk;
  final bool askEnabled;
  final Iterable<String> heldTickers;

  /// El usuario tocó el botón (evento `import_from_chat{started}`).
  final VoidCallback? onImportStarted;

  /// El usuario volvió de la importación: `null` si cerró sin importar.
  final ValueChanged<ChatImportOutcome?>? onImportFinished;
  final VoidCallback? beforeNavigate;

  Widget? _chips(
    List<NextStep> steps, {
    Iterable<String> userNamed = const [],
  }) {
    if (steps.isEmpty) return null;
    return NextStepChips(
      key: ValueKey('data_card_chips_${card.kind}'),
      steps: steps,
      surface: NextStepSurface.answer,
      onAsk: onAsk,
      askEnabled: askEnabled,
      beforeNavigate: beforeNavigate,
      policy: NextStepTickerPolicy(held: heldTickers, userNamed: userNamed),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final Widget body = switch (card) {
      XrayCard(:final xray) => PortfolioXrayView(
        xray: xray,
        chips: _chips([
          NextSteps.openPortfolio(),
          if (xray.companies.isNotEmpty)
            NextSteps.askWeight(xray.companies.first.ticker),
        ]),
      ),
      DividendCard(:final estimate) => DividendEstimateView(
        estimate: estimate,
        chips: _chips([
          NextSteps.openPortfolio(),
          if (estimate.upcoming.isNotEmpty)
            NextSteps.createAlert(estimate.upcoming.first.ticker),
        ]),
      ),
      SimulationCard(:final result) => SimulationResultView(
        result: result,
        chips: _chips(
          [
            NextSteps.createAlert(result.ticker),
            if (!heldTickers
                .map((t) => t.toUpperCase())
                .contains(result.ticker.toUpperCase()))
              NextSteps.addToWatchlist(result.ticker),
            NextSteps.openPortfolio(),
          ],
          userNamed: [result.ticker],
        ),
      ),
      PerformanceCard(:final performance) => _Performance(
        performance: performance,
        chips: _chips([
          NextSteps.openPerformance(),
          if (performance.coverage.undatedPositions > 0)
            NextSteps.openUndated(),
        ]),
      ),
      TradingOrderCard(:final draft) => TradingChatCard(
        id: draft.id,
        side: draft.side,
        ticker: draft.ticker,
        amountUsd: draft.amountUsd,
        units: draft.units,
        practice: draft.practice,
      ),
      ImportOfferCard() => _ImportOffer(
        launcher: ref.read(chatImportLauncherProvider),
        onStarted: onImportStarted,
        onFinished: onImportFinished,
      ),
    };
    return Container(
      key: ValueKey('porty_data_card_${card.kind}'),
      margin: const EdgeInsets.only(bottom: AppDimens.sp12),
      padding: const EdgeInsets.all(AppDimens.cardPadding),
      decoration: BoxDecoration(
        // Una orden es para actuar: se despega del fondo como las cards que
        // arma Porty.
        color: card is TradingOrderCard ? colors.surfaceCard : null,
        borderRadius: BorderRadius.circular(AppDimens.radiusLg),
        border: Border.all(color: colors.border),
      ),
      child: body,
    );
  }
}

/// B2: el cuerpo de "Tu rendimiento (por precio)" más los chips de abajo.
class _Performance extends StatelessWidget {
  const _Performance({required this.performance, this.chips});

  final PricePerformance performance;
  final Widget? chips;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      PricePerformanceView(
        data: performance,
        surface: PricePerformanceSurface.chat,
      ),
      if (chips != null) ...[const SizedBox(height: AppDimens.sp12), chips!],
    ],
  );
}

class _ImportOffer extends StatelessWidget {
  const _ImportOffer({required this.launcher, this.onStarted, this.onFinished});

  final ChatImportLauncher launcher;
  final VoidCallback? onStarted;
  final ValueChanged<ChatImportOutcome?>? onFinished;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Align(
      alignment: Alignment.centerLeft,
      child: FilledButton(
        key: const Key('import_offer_button'),
        style: FilledButton.styleFrom(
          backgroundColor: colors.textPrimary,
          foregroundColor: colors.surfaceCard,
          minimumSize: const Size(AppDimens.touchTarget, AppDimens.touchTarget),
        ),
        onPressed: () async {
          onStarted?.call();
          final result = await launcher(context);
          onFinished?.call(ChatImportOutcome.from(result));
        },
        child: Text('import_chat_offer_button'.tr()),
      ),
    );
  }
}
