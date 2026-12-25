import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/goals/view/goal_money.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/domain/subscription/subscription_policy.dart';
import 'package:portfolio_assistant/features/allocation/providers/allocation_provider.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/notifications/providers/price_alerts_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insight.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insights_builder.dart';
import 'package:portfolio_assistant/features/porty_inbox/nav/porty_message_router.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_messages_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_topics_provider.dart';
import 'package:portfolio_assistant/features/assistant/view/porty_chat_sheet.dart';

/// "Hoy te marco 2 cosas": lo que Porty ve en la cartera, el plan, las metas
/// y las alertas, en la Home y sin que el usuario pregunte. Cada fila abre el
/// chat con su pregunta (y su pantalla como contexto); deslizarla la oculta
/// una semana. Sin nada para marcar, no ocupa lugar.
///
/// Con "Hoy en tu cartera" en pantalla, las filas van adentro de esa tarjeta
/// ([PortyInboxEmbedded], un solo bloque de Porty en la Home) y esta sección
/// queda con [standalone] en false: sigue montada para cargar lo que la
/// bandeja necesita, pero no ocupa lugar.
///
/// Con [PortyInboxScope.standing] es la versión de la pestaña Insights: lo
/// que sigue igual día tras día (concentración, desvío del plan, pérdida
/// grande), que en la Home se repetía todos los días.
class PortyInboxSection extends ConsumerStatefulWidget {
  const PortyInboxSection({
    super.key,
    this.standalone = true,
    this.scope = PortyInboxScope.today,
    this.bottomSpacing = AppDimens.sectionGap,
  });

  /// False mientras las filas se muestran dentro de "Hoy en tu cartera".
  final bool standalone;

  /// Qué parte de lo marcado muestra.
  final PortyInboxScope scope;

  /// Espacio debajo de la sección.
  final double bottomSpacing;

  @override
  ConsumerState<PortyInboxSection> createState() => _PortyInboxSectionState();
}

class _PortyInboxSectionState extends ConsumerState<PortyInboxSection> {
  @override
  void initState() {
    super.initState();
    // La de Insights vive al lado de la de la Home, que ya carga todo.
    if (widget.scope != PortyInboxScope.today) return;
    // Lo que no carga la Home por su cuenta. Cada uno, si se puede: sin
    // sesión o sin el plan, la bandeja sale con lo que haya.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tier = ref.read(subscriptionProvider).tier;
      void tryLoad(void Function() load) {
        try {
          load();
        } catch (_) {}
      }

      if (SubscriptionPolicy.allows(tier, PlanFeature.allocationPlan)) {
        tryLoad(() => ref.read(allocationProvider.notifier).load());
      }
      tryLoad(() {
        if (!ref.read(goalsProvider).loaded) {
          ref.read(goalsProvider.notifier).load();
        }
      });
      tryLoad(() {
        if (!ref.read(priceAlertsProvider).loaded) {
          ref.read(priceAlertsProvider.notifier).load();
        }
      });
      tryLoad(() => ref.read(portyTopicsProvider.notifier).ensureLoaded());
      tryLoad(() {
        if (!ref.read(portyMessagesProvider).loaded) {
          ref.read(portyMessagesProvider.notifier).load();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.standalone) return const SizedBox.shrink();
    final items = _InboxItems.of(ref, widget.scope);
    if (items.total == 0) return const SizedBox.shrink();
    final standing = widget.scope == PortyInboxScope.standing;
    final colors = context.customColors;
    final mood =
        items.insights.any((i) => i.tone == PortyInsightTone.attention)
            ? PortyAvatarState.concerned
            : items.messages.isEmpty &&
                items.insights.every((i) => i.tone == PortyInsightTone.good)
            ? PortyAvatarState.answered
            : PortyAvatarState.idle;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        0,
        AppDimens.pageHorizontal,
        widget.bottomSpacing,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PortySays(
            message: Text(
              items.total == 1
                  ? (standing
                          ? 'porty_inbox_standing_title_one'
                          : 'porty_inbox_title_one')
                      .tr()
                  : (standing
                          ? 'porty_inbox_standing_title_many'
                          : 'porty_inbox_title_many')
                      .tr(namedArgs: {'count': '${items.total}'}),
            ),
            messageKey: items.total,
            mood: mood,
          ),
          const SizedBox(height: AppDimens.sp16),
          Container(
            decoration: BoxDecoration(
              color: colors.surfaceCard,
              borderRadius: BorderRadius.circular(AppDimens.radiusLg),
              border: Border.all(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: _InboxRows(items: items, palette: _RowPalette.card(colors)),
          ),
        ],
      ),
    );
  }
}

/// Las filas de la bandeja al pie de "Hoy en tu cartera" (superficie
/// `inverse`), con su título en una línea: Porty ya está arriba en la
/// tarjeta. Sin nada para marcar, no ocupa lugar.
class PortyInboxEmbedded extends ConsumerWidget {
  const PortyInboxEmbedded({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = _InboxItems.of(ref, PortyInboxScope.today);
    if (items.total == 0) return const SizedBox.shrink();
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppDimens.sp8),
        Divider(height: 1, thickness: 1, color: colors.inverseLine),
        const SizedBox(height: AppDimens.sp16),
        Semantics(
          header: true,
          child: Text(
            items.total == 1
                ? 'porty_inbox_also_one'.tr()
                : 'porty_inbox_also_many'.tr(
                  namedArgs: {'count': '${items.total}'},
                ),
            style: tt.labelMedium?.copyWith(
              color: colors.onInverseMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp4),
        _InboxRows(items: items, palette: _RowPalette.inverse(colors)),
      ],
    );
  }
}

/// Qué parte de lo marcado muestra la bandeja.
enum PortyInboxScope {
  /// La Home: lo que Porty te dejó, metas, alertas y temas de charla.
  today,

  /// Insights: concentración, desvío del plan y pérdidas grandes.
  standing,
}

/// Lo que muestra la bandeja: en la Home, primero lo que Porty te dejó y
/// después lo que calcula la app; en Insights, solo lo que sigue igual día
/// tras día. Como mucho PortyInsightsBuilder.max en cada una.
class _InboxItems {
  const _InboxItems(this.messages, this.insights);

  final List<PortyMessage> messages;
  final List<PortyInsight> insights;

  int get total => messages.length + insights.length;

  static _InboxItems of(WidgetRef ref, PortyInboxScope scope) {
    if (scope == PortyInboxScope.standing) {
      return _InboxItems(const [], [
        ...ref
            .watch(portyStandingInsightsProvider)
            .take(PortyInsightsBuilder.max),
      ]);
    }
    final messages =
        ref
            .watch(portyUnreadMessagesProvider)
            .take(PortyInsightsBuilder.max)
            .toList();
    final insights =
        ref
            .watch(portyTodayInsightsProvider)
            .take(PortyInsightsBuilder.max - messages.length)
            .toList();
    return _InboxItems(messages, insights);
  }
}

/// Los colores de las filas según dónde van: la card de la sección o la
/// superficie oscura de "Hoy en tu cartera".
class _RowPalette {
  const _RowPalette({
    required this.title,
    required this.detail,
    required this.iconFill,
    required this.neutralIcon,
    required this.divider,
    required this.swipeFill,
    required this.horizontalPadding,
  });

  factory _RowPalette.card(CustomColors c) => _RowPalette(
    title: c.textPrimary,
    detail: c.textSecondary,
    iconFill: c.chip,
    neutralIcon: c.onChip,
    divider: c.border,
    swipeFill: c.inset,
    horizontalPadding: AppDimens.sp16,
  );

  /// Dentro de la tarjeta ya hay margen: las filas van al ras de su texto.
  factory _RowPalette.inverse(CustomColors c) => _RowPalette(
    title: c.onInverse,
    detail: c.onInverseMuted,
    iconFill: c.inverseLine,
    neutralIcon: c.onInverseMuted,
    divider: c.inverseLine,
    swipeFill: c.inverseLine,
    horizontalPadding: 0,
  );

  final Color title;
  final Color detail;
  final Color iconFill;
  final Color neutralIcon;
  final Color divider;
  final Color swipeFill;
  final double horizontalPadding;
}

class _InboxRows extends ConsumerWidget {
  const _InboxRows({required this.items, required this.palette});

  final _InboxItems items;
  final _RowPalette palette;

  void _open(BuildContext context, PortyInsight insight) {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    PortyChatSheet.show(
      context,
      question: PortyInsightCopy.question(insight),
      screen: insight.screen,
    );
  }

  void _openMessage(BuildContext context, PortyMessage message) {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    context.pushNamed(
      PortyMessageRouter.routeName,
      pathParameters: PortyMessageRouter.params(message.id),
    );
  }

  Future<void> _dismissMessage(WidgetRef ref, PortyMessage message) async {
    try {
      await ref.read(portyMessagesProvider.notifier).dismiss(message.id);
    } catch (_) {
      // Vuelve a la lista sola; sin red, que lo intente de nuevo.
    }
  }

  Widget _divider() => Divider(
    height: 1,
    thickness: 1,
    indent: palette.horizontalPadding + _iconBox + AppDimens.sp12,
    endIndent: palette.horizontalPadding,
    color: palette.divider,
  );

  Widget _hideBackground(
    BuildContext context, {
    String labelKey = 'porty_inbox_hide',
  }) => Container(
    color: palette.swipeFill,
    alignment: Alignment.centerRight,
    padding: const EdgeInsets.symmetric(horizontal: AppDimens.sp20),
    child: Text(
      labelKey.tr(),
      style: Theme.of(
        context,
      ).textTheme.labelLarge?.copyWith(color: palette.detail),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    return Column(
      children: [
        for (final (i, message) in items.messages.indexed) ...[
          if (i > 0) _divider(),
          Dismissible(
            key: ValueKey('message:${message.id}'),
            direction: DismissDirection.endToStart,
            onDismissed: (_) => _dismissMessage(ref, message),
            background: _hideBackground(
              context,
              labelKey: 'porty_inbox_message_hide',
            ),
            child: _InboxRow(
              icon: Icons.mail_outline_rounded,
              iconColor: colors.accentWarm,
              title: message.title,
              detail: message.body,
              palette: palette,
              onTap: () => _openMessage(context, message),
            ),
          ),
        ],
        for (final (i, insight) in items.insights.indexed) ...[
          if (i > 0 || items.messages.isNotEmpty) _divider(),
          Dismissible(
            key: ValueKey(insight.id),
            direction: DismissDirection.endToStart,
            onDismissed:
                (_) => ref
                    .read(portyInboxHiddenProvider.notifier)
                    .hide(insight.id),
            background: _hideBackground(context),
            child: _InsightRow(
              insight: insight,
              palette: palette,
              onTap: () => _open(context, insight),
            ),
          ),
        ],
      ],
    );
  }
}

const _iconBox = 32.0;

class _InsightRow extends StatelessWidget {
  const _InsightRow({
    required this.insight,
    required this.palette,
    required this.onTap,
  });

  final PortyInsight insight;
  final _RowPalette palette;
  final VoidCallback onTap;

  static IconData iconOf(PortyInsightKind kind) => switch (kind) {
    PortyInsightKind.allocationDrift => Icons.donut_large_rounded,
    PortyInsightKind.goalOverdue => Icons.event_busy_rounded,
    PortyInsightKind.goalBehind => Icons.flag_outlined,
    PortyInsightKind.goalAlmost => Icons.emoji_events_outlined,
    PortyInsightKind.concentration => Icons.pie_chart_outline_rounded,
    PortyInsightKind.alertNear => Icons.notifications_active_outlined,
    PortyInsightKind.deepLoss => Icons.trending_down_rounded,
    PortyInsightKind.topicMoved => Icons.history_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    // El ícono en el círculo silencioso de las filas; lo que pide atención
    // con el terracota de Porty y lo bueno en verde, nunca de fondo.
    final iconColor = switch (insight.tone) {
      PortyInsightTone.attention => colors.accentWarm,
      PortyInsightTone.good => colors.profit,
      PortyInsightTone.neutral => palette.neutralIcon,
    };
    return _InboxRow(
      icon: iconOf(insight.kind),
      iconColor: iconColor,
      title: PortyInsightCopy.title(insight),
      detail: PortyInsightCopy.detail(insight),
      palette: palette,
      onTap: onTap,
    );
  }
}

/// Una fila de la bandeja: ícono en círculo, título, detalle y flecha.
class _InboxRow extends StatelessWidget {
  const _InboxRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.detail,
    required this.palette,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String detail;
  final _RowPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimens.touchTarget + AppDimens.sp12,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: palette.horizontalPadding,
                vertical: AppDimens.sp12,
              ),
              child: Row(
                children: [
                  Container(
                    width: _iconBox,
                    height: _iconBox,
                    decoration: BoxDecoration(
                      color: palette.iconFill,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: AppDimens.iconSm, color: iconColor),
                  ),
                  const SizedBox(width: AppDimens.sp12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodyMedium?.copyWith(
                            color: palette.title,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(
                            color: palette.detail,
                            height: 1.4,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppDimens.sp8),
                  ExcludeSemantics(
                    child: Icon(
                      Icons.north_east_rounded,
                      size: AppDimens.iconSm,
                      color: palette.detail,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Los textos de cada insight, con los números en el formato de la app.
abstract final class PortyInsightCopy {
  static String _pct(double? v, {int decimals = 0}) =>
      AppNumberFormat.percent(v ?? 0, decimals: decimals, signed: false);
  static String _money(double? v) => AppNumberFormat.money(v ?? 0);

  /// Montos de una meta, en su moneda.
  static String _goalMoney(PortyInsight i, double? v) =>
      i.goalCurrency == null || i.goalCurrency!.isUsd
          ? _money(v)
          : goalMoney(i.goalCurrency!, (v ?? 0).round());

  static Map<String, String> _args(PortyInsight i) {
    final n = i.numbers;
    return {
      'ticker': i.ticker ?? '',
      'goal': i.goalLabel ?? '',
      'current': _pct(n['current']),
      'target_pct': _pct(n['target']),
      'pct': _pct(n['pct']),
      'weight': _pct(n['weight']),
      'required': _goalMoney(i, n['required']),
      'planned': _goalMoney(i, n['planned']),
      'left': _goalMoney(i, n['left']),
      'price': _money(n['price']),
      'target_price': _money(n['target']),
      'distance': _pct(n['distance'], decimals: 1),
      'pnl': AppNumberFormat.percent(n['pnl'] ?? 0, decimals: 0),
      'change': AppNumberFormat.percent(n['change'] ?? 0),
      'move': AppNumberFormat.percent((n['change'] ?? 0).abs(), signed: false),
      'days': '${(n['days'] ?? 0).round()}',
      'price_then': _money(n['price_then']),
    };
  }

  static String _key(PortyInsight i) => switch (i.kind) {
    PortyInsightKind.allocationDrift => 'drift',
    PortyInsightKind.goalOverdue => 'goal_overdue',
    PortyInsightKind.goalBehind => 'goal_behind',
    PortyInsightKind.goalAlmost => 'goal_almost',
    PortyInsightKind.concentration => 'concentration',
    PortyInsightKind.alertNear => 'alert_near',
    PortyInsightKind.deepLoss => 'deep_loss',
    PortyInsightKind.topicMoved => 'topic_moved',
  };

  /// Un tema de charla dice que lo consultó (no que lo tiene) y si subió o
  /// bajó con palabras: al lado de las posiciones, "TSLA -13%" se leía como
  /// una acción de la cartera.
  static String title(PortyInsight i) =>
      i.kind == PortyInsightKind.topicMoved
          ? ((i.numbers['change'] ?? 0) < 0
                  ? 'porty_inbox_topic_moved_down_title'
                  : 'porty_inbox_topic_moved_up_title')
              .tr(namedArgs: _args(i))
          : 'porty_inbox_${_key(i)}_title'.tr(namedArgs: _args(i));

  static String detail(PortyInsight i) =>
      'porty_inbox_${_key(i)}_detail'.tr(namedArgs: _args(i));

  /// La pregunta que sale al chat al tocarlo.
  static String question(PortyInsight i) =>
      'porty_inbox_${_key(i)}_question'.tr(namedArgs: _args(i));
}
