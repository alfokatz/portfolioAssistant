import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_tokens.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_screen_context.dart';
import 'package:portfolio_assistant/features/assistant/view/porty_chat_sheet.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/notifications/providers/price_alerts_provider.dart';
import 'package:portfolio_assistant/features/notifications/view/create_price_alert_sheet.dart';
import 'package:portfolio_assistant/features/watchlist/data/watchlist_repository.dart';
import 'package:portfolio_assistant/features/watchlist/domain/watchlist_item.dart';
import 'package:portfolio_assistant/features/watchlist/providers/watchlist_provider.dart';
import 'package:portfolio_assistant/features/watchlist/view/watchlist_widgets.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_section_card.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_ticker_header.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/ticker_price_card.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_question_pill.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

/// El detalle de una acción que el usuario sigue sin tenerla, con la forma
/// del detalle de una posición: quién es, cómo le va hoy, Porty contando
/// cómo le fue desde que la agregó, el gráfico, los avisos, una pregunta
/// lista y, al final, quitarla de la lista.
class WatchlistDetailScreen extends ConsumerStatefulWidget {
  const WatchlistDetailScreen({super.key, required this.ticker});

  final String ticker;

  @override
  ConsumerState<WatchlistDetailScreen> createState() =>
      _WatchlistDetailScreenState();
}

class _WatchlistDetailScreenState extends ConsumerState<WatchlistDetailScreen> {
  /// El título grande ya salió de pantalla: la barra muestra el ticker.
  bool _titleInBar = false;

  String get _ticker => widget.ticker.toUpperCase();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(priceAlertsProvider.notifier).load();
      // Se llegó sin pasar por la lista.
      if (!ref.read(watchlistProvider).loaded) {
        ref.read(watchlistProvider.notifier).load();
      }
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final inBar = n.metrics.pixels > PositionTickerHeader.height;
    if (inBar != _titleInBar) setState(() => _titleInBar = inBar);
    return false;
  }

  void _networkError() => ref
      .read(alertProvider.notifier)
      .showError(message: 'watchlist_error_network'.tr());

  Future<void> _setNotify(WatchlistItem item, bool on) async {
    try {
      await ref.read(watchlistProvider.notifier).setNotify(item, on);
    } on WatchlistFailure {
      if (mounted) _networkError();
    }
  }

  /// Vuelve a la lista y la quita; si no se pudo, la fila vuelve a aparecer.
  Future<void> _remove(WatchlistItem item) async {
    final notifier = ref.read(watchlistProvider.notifier);
    final alerts = ref.read(alertProvider.notifier);
    context.pop();
    try {
      await notifier.remove(item);
      alerts.showSuccess(
        message: 'watchlist_removed'.tr(namedArgs: {'ticker': item.symbol}),
      );
    } on WatchlistFailure {
      alerts.showError(message: 'watchlist_error_network'.tr());
    }
  }

  Future<void> _createAlert(double? price) => CreatePriceAlertSheet.show(
    context,
    ref,
    symbol: _ticker,
    currentPrice: price,
  );

  @override
  Widget build(BuildContext context) {
    // El gráfico y los logos usan la paleta del kit de Porty.
    QaColors.resolve(Theme.of(context).brightness);
    final state = ref.watch(watchlistProvider);
    final item = state.items.where((i) => i.symbol == _ticker).firstOrNull;
    final quote = state.quotes[_ticker];
    final alertCount =
        ref
            .watch(priceAlertsProvider)
            .forSymbol(_ticker)
            .where((a) => a.status == PriceAlertStatus.active)
            .length;
    final screen = PortyScreenContext(PortyScreen.watchlist, ticker: _ticker);
    final question = 'watchlist_ask_question'.tr(
      namedArgs: {'ticker': _ticker},
    );

    return Scaffold(
      appBar: AppBar(
        actions: [PortyAskButton(screen: screen)],
        title: AnimatedOpacity(
          opacity: _titleInBar ? 1 : 0,
          duration:
              MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
          child: ExcludeSemantics(
            excluding: !_titleInBar,
            child: Text(_ticker),
          ),
        ),
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: RefreshIndicator(
          color: context.customColors.accentBlue,
          backgroundColor: context.customColors.surfaceCard,
          onRefresh: ref.read(watchlistProvider.notifier).refreshQuotes,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppDimens.pageHorizontal,
              0,
              AppDimens.pageHorizontal,
              AppDimens.sp48,
            ),
            children: [
              Row(
                children: [
                  Expanded(child: PositionTickerHeader(ticker: _ticker)),
                  // El precio lo muestra el gráfico; acá, solo el día.
                  if (quote?.dayChangePct case final day?) _Today(pct: day),
                ],
              ),
              if (item != null) ...[
                const SizedBox(height: AppDimens.sp20),
                _SinceAdded(item: item, quote: quote),
              ],
              const SizedBox(height: AppDimens.sp24),
              TickerPriceCard(ticker: _ticker),
              const SizedBox(height: AppDimens.sp16),
              PositionSectionCard(
                title: 'watchlist_detail_alerts'.tr(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _AlertRow(
                      count: alertCount,
                      onTap: () => _createAlert(quote?.price),
                    ),
                    if (item != null) ...[
                      Divider(
                        height: 1,
                        indent: 48,
                        color: context.customColors.border,
                      ),
                      _NotifyRow(
                        value: item.notify,
                        onChanged: (on) => _setNotify(item, on),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppDimens.sp24),
              Align(
                alignment: Alignment.centerLeft,
                child: PortyQuestionPill(
                  question: question,
                  onTap:
                      () => PortyChatSheet.show(
                        context,
                        question: question,
                        screen: screen,
                      ),
                ),
              ),
              if (item != null) ...[
                const SizedBox(height: AppDimens.sp24),
                Center(
                  child: TextButton(
                    onPressed: () => _remove(item),
                    style: TextButton.styleFrom(
                      foregroundColor: context.customColors.loss,
                      minimumSize: const Size(0, AppDimens.touchTarget),
                      textStyle: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    child: Text(
                      'watchlist_sheet_remove'.tr(
                        namedArgs: {'ticker': _ticker},
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Cuánto se movió en el día.
class _Today extends StatelessWidget {
  const _Today({required this.pct});

  final double pct;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppDimens.sp12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        WatchDayPill(pct: pct),
        const SizedBox(height: 2),
        Text(
          'watchlist_detail_today'.tr(),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: context.customColors.textSecondary,
          ),
        ),
      ],
    ),
  );
}

/// Porty cuenta cómo le fue desde que la agregó, con números reales.
class _SinceAdded extends StatelessWidget {
  const _SinceAdded({required this.item, required this.quote});

  final WatchlistItem item;
  final WatchQuote? quote;

  @override
  Widget build(BuildContext context) {
    // Mismo formato que la lista (el locale lo fija EasyLocalization).
    final date = DateFormat.yMMMd().format(item.createdAt);
    final since = quote?.sinceAddedPct(item.addedPrice);
    final known = since != null && since.isFinite;
    final flat = !known || since.abs() < 0.05;
    final key =
        !known
            ? 'watchlist_sheet_no_quote'
            : flat
            ? 'watchlist_sheet_flat'
            : since > 0
            ? 'watchlist_sheet_up'
            : 'watchlist_sheet_down';
    return PortySays(
      messageKey: 'watchlist-detail-${item.id}-$key',
      // Cara de siempre: lo que se mueve en la lista no es su plata.
      mood: PortyAvatarState.idle,
      message: Text(
        key.tr(
          namedArgs: {
            'date': date,
            if (known)
              'pct': AppNumberFormat.percent(since.abs(), signed: false),
          },
        ),
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: context.customColors.textPrimary,
          fontFeatures: const [FontFeature.tabularFigures()],
          height: 1.35,
        ),
      ),
    );
  }
}

/// Crear una alerta de precio; si ya tiene, dice cuántas.
class _AlertRow extends StatelessWidget {
  const _AlertRow({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(AppDimens.radiusLg),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp12),
      child: Row(
        children: [
          const WatchBubble(icon: Icons.notifications_active_outlined),
          const SizedBox(width: AppDimens.sp12),
          Expanded(
            child: _RowText(
              label: 'watchlist_action_alert'.tr(),
              subtitle: switch (count) {
                0 => 'watchlist_action_alert_body'.tr(),
                1 => 'watchlist_detail_alerts_one'.tr(),
                _ => 'watchlist_detail_alerts_many'.tr(
                  namedArgs: {'n': '$count'},
                ),
              },
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: context.customColors.textSecondary,
          ),
        ],
      ),
    ),
  );
}

/// Movimientos fuertes: un switch con el estado a la vista.
class _NotifyRow extends StatelessWidget {
  const _NotifyRow({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: AppDimens.sp12),
        child: Row(
          children: [
            const WatchBubble(icon: Icons.bolt_rounded),
            const SizedBox(width: AppDimens.sp12),
            Expanded(
              child: _RowText(
                label: 'watchlist_sheet_notify'.tr(),
                subtitle: 'watchlist_sheet_notify_body'.tr(),
              ),
            ),
            Switch.adaptive(
              value: value,
              onChanged: onChanged,
              activeTrackColor: colors.accentBlue,
              activeThumbColor: colors.surfaceCard,
            ),
          ],
        ),
      ),
    );
  }
}

/// Título y explicación de una fila.
class _RowText extends StatelessWidget {
  const _RowText({required this.label, required this.subtitle});

  final String label;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: tt.bodyLarge?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          subtitle,
          style: tt.bodySmall?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}
