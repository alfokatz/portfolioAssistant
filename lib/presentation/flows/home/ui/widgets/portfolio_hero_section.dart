import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/display_currency/domain/display_money.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/home/models/chart_time_range.dart';
import 'package:portfolio_assistant/presentation/flows/home/utils/home_chart_utils.dart';
import 'package:portfolio_assistant/presentation/shared/charts/portfolio_area_line_chart.dart';
import 'package:portfolio_assistant/presentation/shared/loading/skeleton.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/pnl_badge.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/skeleton_text.dart';

/// La card del total: valor, variación del período (diciendo de qué
/// período), gráfico y selector de rango. Arrastrando el dedo sobre el
/// gráfico se ve el valor de cada día y la variación desde el inicio del
/// período hasta ese día. Con `summary` en `null`
/// ([PortfolioHeroSection.skeleton]) es su propio skeleton: misma card y
/// alturas, valores en barras.
class PortfolioHeroSection extends StatefulWidget {
  final PortfolioSummary? summary;

  /// Los puntos del período elegido (valor y costo de cada día).
  final List<PortfolioHistoryPoint> history;
  final double periodPnlAbsolute;
  final double periodPnlPercent;
  final ChartTimeRange selectedRange;
  final ValueChanged<ChartTimeRange> onRangeSelected;

  /// En qué moneda se muestran el total, la variación y el recorrido del
  /// gráfico (dólares por defecto). Los porcentajes no cambian.
  final DisplayMoney money;

  /// La etiqueta de arriba del total ("Total", o "Total en UYU ›" con su
  /// desglose; ver `DisplayTotalLabel`). `null`: "Total".
  final Widget? totalLabel;

  /// De qué período habla la variación, si no es el del rango (en 1D:
  /// "Hoy" o "Último cierre", como el widget de inicio).
  final String? periodLabel;

  /// El ojito al lado de "Total": oculta o muestra los montos (el estado
  /// viene en [money]). `null`: sin ojito (skeleton).
  final VoidCallback? onToggleAmounts;

  const PortfolioHeroSection({
    super.key,
    required this.summary,
    required this.history,
    required this.periodPnlAbsolute,
    required this.periodPnlPercent,
    required this.selectedRange,
    required this.onRangeSelected,
    this.money = DisplayMoney.usd,
    this.totalLabel,
    this.periodLabel,
    this.onToggleAmounts,
  });

  const PortfolioHeroSection.skeleton({
    super.key,
    this.selectedRange = ChartTimeRange.m1,
  }) : summary = null,
       history = const [],
       periodPnlAbsolute = 0,
       periodPnlPercent = 0,
       onRangeSelected = _ignoreRange,
       money = DisplayMoney.usd,
       totalLabel = null,
       periodLabel = null,
       onToggleAmounts = null;

  static void _ignoreRange(ChartTimeRange _) {}

  /// Alto del área del gráfico.
  static const chartHeight = 130.0;

  @override
  State<PortfolioHeroSection> createState() => _PortfolioHeroSectionState();
}

class _PortfolioHeroSectionState extends State<PortfolioHeroSection> {
  /// El día que se está recorriendo en el gráfico, o `null`.
  int? _scrubIndex;

  void _onScrub(int? index) {
    if (index == _scrubIndex) return;
    if (index != null) PortyHapticsService.maybeOf(context)?.scrubTick();
    setState(() => _scrubIndex = index);
  }

  @override
  void didUpdateWidget(PortfolioHeroSection old) {
    super.didUpdateWidget(old);
    // Otro rango (u otros datos): el índice ya no apunta al mismo día.
    if (!identical(old.history, widget.history)) _scrubIndex = null;
  }

  @override
  Widget build(BuildContext context) {
    final money = widget.money;
    final colors = context.customColors;
    final summary = widget.summary;
    final skeleton = summary == null;
    final badgeStyle = Theme.of(context).textTheme.labelMedium;
    final history = widget.history;
    final chartValues = [for (final p in history) p.totalValue];
    final scrub =
        _scrubIndex != null && _scrubIndex! < history.length
            ? _scrubIndex
            : null;

    // Recorriendo: el valor de ese día y la variación desde el inicio del
    // período hasta él (misma cuenta que la del período: la plata nueva no
    // cuenta como ganancia). Si no, el total de hoy y la del período.
    final double value;
    final double pnl;
    final double pnlPercent;
    final String periodText;
    if (scrub != null) {
      final upTo = HomeChartUtils.periodPnlFromHistory(
        history.sublist(0, scrub + 1),
      );
      value = history[scrub].totalValue;
      pnl = upTo.absolute;
      pnlPercent = upTo.percent;
      // En 1D cada punto es un momento del día: la hora. Uno a medianoche es
      // un día entero (el cierre anterior o la compra): la fecha.
      final date = history[scrub].date.toLocal();
      final wholeDay = date.hour == 0 && date.minute == 0;
      periodText =
          widget.selectedRange == ChartTimeRange.d1 && !wholeDay
              ? DateFormat.Hm().format(date)
              : DateFormat.yMMMd().format(history[scrub].date);
    } else {
      value = summary?.totalValue ?? 0;
      pnl = widget.periodPnlAbsolute;
      pnlPercent = widget.periodPnlPercent;
      periodText = widget.periodLabel ?? widget.selectedRange.periodLabel;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDimens.pageHorizontal),
      // Sin card: el total y su gráfico van directo sobre el fondo, como
      // protagonistas de la pantalla. Con todo el Home en cajas con borde,
      // la pantalla se leía como una grilla de contornos (sobre todo en
      // oscuro) y el número competía con su propio marco.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child:
                          widget.totalLabel ??
                          Text(
                            'portfolio_total_label'.tr(),
                            style: Theme.of(
                              context,
                            ).textTheme.labelLarge?.copyWith(
                              color: colors.textSecondary,
                              letterSpacing: 0.3,
                            ),
                          ),
                    ),
                    if (widget.onToggleAmounts != null)
                      _AmountsEye(
                        hidden: money.hidden,
                        onTap: widget.onToggleAmounts!,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                // Los valores cambian en el lugar con un crossfade corto
                // (caché → datos nuevos, o al refrescar).
                SkeletonText(
                  skeleton ? null : money.money(value),
                  // Recorriendo, el valor sigue al dedo sin crossfade.
                  animate: scrub == null,
                  placeholder: '\$00,000.00',
                  style: Theme.of(context).textTheme.displayMedium?.copyWith(
                    color: colors.textPrimary,
                    fontSize: 40,
                    letterSpacing: -1.5,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    SkeletonText(
                      skeleton ? null : money.signedMoney(pnl),
                      animate: scrub == null,
                      placeholder: '+\$000.00',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: colors.pnlColor(pnl),
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (skeleton)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: SkeletonText(
                          null,
                          placeholder: '+0.0%',
                          style: badgeStyle,
                        ),
                      )
                    else ...[
                      PnlBadge(percent: pnlPercent),
                      // De qué período es la variación (o qué día se
                      // está recorriendo).
                      Text(
                        periodText,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          if (skeleton)
            const SizedBox(
              height: PortfolioHeroSection.chartHeight,
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: SkeletonBlock(radius: 12),
              ),
            )
          else
            PortfolioAreaLineChart(
              key: ValueKey(
                chartValues.isEmpty
                    ? 'empty'
                    : '${chartValues.length}_${chartValues.last}',
              ),
              values: chartValues,
              showYAxisLabels: false,
              height: PortfolioHeroSection.chartHeight,
              onScrub: chartValues.length < 2 ? null : _onScrub,
              scrubIndex: scrub,
              showStartReference: true,
              // El punto del recorrido se recorta contra el fondo.
              scrubHaloColor: colors.background,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
            child: _RangeLabels(
              selected: widget.selectedRange,
              onSelected: widget.onRangeSelected,
            ),
          ),
        ],
      ),
    );
  }
}

/// El ojito del total: tocarlo oculta (o vuelve a mostrar) los montos de
/// tu plata en toda la app. Ojo abierto = se ven; tachado = ocultos.
class _AmountsEye extends StatelessWidget {
  const _AmountsEye({required this.hidden, required this.onTap});

  final bool hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Semantics(
      button: true,
      label:
          (hidden ? 'portfolio_show_amounts' : 'portfolio_hide_amounts').tr(),
      excludeSemantics: true,
      child: InkResponse(
        key: const Key('home-amounts-eye'),
        radius: AppDimens.touchTarget / 2,
        onTap: () {
          PortyHapticsService.maybeOf(context)?.selectionTap();
          onTap();
        },
        child: SizedBox.square(
          dimension: AppDimens.touchTarget,
          child: Icon(
            hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 20,
            color: colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Los rangos del gráfico: una fila de etiquetas sin riel (una caja
/// adentro de otra se leía pesada), y el elegido sobre una píldora que se
/// desliza de uno a otro: blanca con borde fino en claro, un escalón más
/// clara que el fondo en oscuro. Elegido en tinta y negrita; el resto en
/// gris.
class _RangeLabels extends StatelessWidget {
  const _RangeLabels({required this.selected, required this.onSelected});

  final ChartTimeRange selected;
  final ValueChanged<ChartTimeRange> onSelected;

  static const _pillHeight = 34.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = Theme.of(context).textTheme.labelLarge;
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220);
    const ranges = ChartTimeRange.values;
    final index = ranges.indexOf(selected);
    return SizedBox(
      height: AppDimens.touchTarget,
      child: Stack(
        children: [
          AnimatedAlign(
            duration: duration,
            curve: Curves.easeOutCubic,
            // -1 → izquierda, 1 → derecha, repartido entre los rangos.
            alignment: Alignment(-1 + 2 * index / (ranges.length - 1), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / ranges.length,
              child: Center(
                child: Container(
                  height: _pillHeight,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color:
                        dark
                            ? Color.lerp(
                              colors.surfaceElevated,
                              colors.textPrimary,
                              0.08,
                            )
                            : colors.surfaceCard,
                    borderRadius: BorderRadius.circular(_pillHeight / 2),
                    border: Border.all(color: colors.border),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final range in ranges)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: range == selected,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(_pillHeight / 2),
                      onTap: () {
                        if (range == selected) return;
                        PortyHapticsService.maybeOf(context)?.selectionTap();
                        onSelected(range);
                      },
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          style: (base ?? const TextStyle()).copyWith(
                            color:
                                range == selected
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                            fontWeight:
                                range == selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                          ),
                          child: Text(range.label),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
