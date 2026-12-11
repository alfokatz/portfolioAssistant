import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agenda_contract.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_watch_provider.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/settings/ui/widgets/settings_picker_sheet.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';

/// "Lo que vigilo": el interruptor del heartbeat y la lista de lo que Porty
/// mira por su cuenta. Free ve el valor y el paywall; Premium (semanal) y
/// Gold (diario) lo prenden. Solo se muestra con el flag `porty_heartbeat`.
class PortyWatchSection extends ConsumerStatefulWidget {
  const PortyWatchSection({super.key});

  @override
  ConsumerState<PortyWatchSection> createState() => _PortyWatchSectionState();
}

class _PortyWatchSectionState extends ConsumerState<PortyWatchSection> {
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(portyAgentSettingsProvider.notifier).load();
      ref.read(portyWatchProvider.notifier).load();
    });
  }

  Future<void> _openPaywall() => SubscriptionPaywallSheet.show(
    context,
    ref,
    reason: PaywallReason.plans,
    source: PaywallSource.heartbeat,
    lockedFeature: PlanFeature.portyHeartbeat,
  );

  void _fail(Object e) {
    if (!mounted) return;
    if (e is PortyHeartbeatLocked) {
      _openPaywall();
    } else {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_agenda_error'.tr());
    }
  }

  Future<void> _toggleHeartbeat(bool on) async {
    try {
      await ref.read(portyWatchProvider.notifier).setHeartbeat(on);
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _toggleItem(PortyWatchItem item, bool on) async {
    try {
      await ref.read(portyWatchProvider.notifier).setEnabled(item.id, on);
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _open(PortyWatchItem item) async {
    final title = PortyWatchCopy.title(item);
    final remove = await showModalBottomSheet<bool>(
      context: context,
      builder:
          (ctx) => SettingsPickerSheet(
            title: title,
            children: [
              SettingsPickerOption(
                icon: Icons.delete_outline_rounded,
                label: 'porty_watch_delete'.tr(),
                isSelected: false,
                onTap: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
    );
    if (remove != true || !mounted) return;
    final ok = await ConfirmSheet.show(
      context,
      title: 'porty_watch_delete_title'.tr(),
      body: 'porty_watch_delete_body'.tr(namedArgs: {'title': title}),
      confirmLabel: 'porty_watch_delete_confirm'.tr(),
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(portyWatchProvider.notifier).remove(item.id);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final tier = ref.watch(subscriptionProvider.select((s) => s.tier));
    final cadence = PlanMatrix.of(tier).heartbeatCadence;
    final on = ref.watch(
      portyAgentSettingsProvider.select((s) => s.settings.heartbeatEnabled),
    );
    final watch = ref.watch(portyWatchProvider);
    final notifier = ref.read(portyWatchProvider.notifier);
    final body = tt.bodyMedium?.copyWith(
      color: colors.textSecondary,
      height: 1.4,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'porty_watch_title'.tr(),
          style: tt.titleMedium?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppDimens.sp8),
        if (cadence == HeartbeatCadence.none) ...[
          Text('porty_watch_free_body'.tr(), style: body),
          if (PlanMatrix.nextTier(tier) != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _openPaywall,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accentBlue,
                  minimumSize: const Size(0, AppDimens.touchTarget),
                  padding: EdgeInsets.zero,
                ),
                child: Text('porty_watch_free_action'.tr()),
              ),
            ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'porty_watch_switch'.tr(),
                      style: tt.bodyLarge?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      cadence == HeartbeatCadence.daily
                          ? 'porty_watch_switch_daily'.tr()
                          : 'porty_watch_switch_weekly'.tr(),
                      style: tt.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppDimens.sp8),
              Semantics(
                label: 'porty_watch_switch'.tr(),
                child: Switch.adaptive(
                  value: on,
                  onChanged: _toggleHeartbeat,
                  activeTrackColor: colors.accentBlue,
                  activeThumbColor: colors.surfaceCard,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.sp12),
          if (!watch.loaded)
            const SizedBox(height: AppDimens.sp16)
          else if (watch.loadFailed && watch.items.isEmpty) ...[
            Text(
              'porty_watch_error_title'.tr(),
              style: tt.bodyLarge?.copyWith(color: colors.textPrimary),
            ),
            Text('porty_watch_error_body'.tr(), style: body),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: notifier.load,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accentBlue,
                  minimumSize: const Size(0, AppDimens.touchTarget),
                  padding: EdgeInsets.zero,
                ),
                child: Text('porty_agenda_retry'.tr()),
              ),
            ),
          ] else if (watch.items.isEmpty)
            Text('porty_watch_empty'.tr(), style: body)
          else ...[
            if (!on) ...[
              Text('porty_watch_off'.tr(), style: body),
              const SizedBox(height: AppDimens.sp8),
            ],
            Text(
              'porty_watch_count'.tr(
                namedArgs: {
                  'count': '${watch.items.length}',
                  'limit': '${PortyAgendaContract.maxWatchItems}',
                },
              ),
              style: tt.bodySmall?.copyWith(
                color: colors.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppDimens.sp4),
            for (final (i, item) in watch.items.indexed) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
              _WatchRow(
                item: item,
                busy: watch.busy.contains(item.id),
                onToggle: (v) => _toggleItem(item, v),
                onTap: () => _open(item),
              ),
            ],
          ],
        ],
      ],
    );
  }
}

class _WatchRow extends StatelessWidget {
  const _WatchRow({
    required this.item,
    required this.busy,
    required this.onToggle,
    required this.onTap,
  });

  final PortyWatchItem item;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final title = PortyWatchCopy.title(item);
    final reason = PortyWatchCopy.reason(item);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppDimens.sp8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyLarge?.copyWith(
                        color:
                            item.enabled
                                ? colors.textPrimary
                                : colors.textSecondary,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                    if (reason != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        reason,
                        style: tt.bodySmall?.copyWith(
                          color: colors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Semantics(
                label: 'porty_watch_toggle'.tr(namedArgs: {'title': title}),
                child: Switch.adaptive(
                  value: item.enabled,
                  onChanged: busy ? null : onToggle,
                  activeTrackColor: colors.accentBlue,
                  activeThumbColor: colors.surfaceCard,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cómo se dice lo que Porty vigila y por qué.
abstract final class PortyWatchCopy {
  static const _knownReasons = {
    'default_concentration',
    'default_goal_pace',
    'default_plan_drift',
    'default_alert_near',
    // Lo sumó Porty a pedido del usuario en el chat.
    'chat',
  };

  static String title(PortyWatchItem item) {
    final ticker = item.ticker;
    final hasTicker = ticker != null;
    final args = {
      'ticker': ticker ?? '',
      'threshold':
          '${item.threshold ?? (item.kind == PortyWatchKind.concentration ? 40 : 5)}',
    };
    final key = switch (item.kind) {
      PortyWatchKind.concentration => 'porty_watch_kind_concentration',
      PortyWatchKind.goalPace => 'porty_watch_kind_goal_pace',
      PortyWatchKind.alertNear =>
        hasTicker
            ? 'porty_watch_kind_alert_near_ticker'
            : 'porty_watch_kind_alert_near',
      PortyWatchKind.topicMove => 'porty_watch_kind_topic_move',
      PortyWatchKind.planDrift => 'porty_watch_kind_plan_drift',
      PortyWatchKind.earningsSoon =>
        hasTicker
            ? 'porty_watch_kind_earnings_soon_ticker'
            : 'porty_watch_kind_earnings_soon',
      PortyWatchKind.bigMove =>
        hasTicker
            ? 'porty_watch_kind_big_move_ticker'
            : 'porty_watch_kind_big_move',
    };
    return key.tr(namedArgs: args);
  }

  /// El "por qué lo vigilo", o `null` si la clave no se conoce.
  static String? reason(PortyWatchItem item) {
    final key = item.reasonKey;
    if (key == null || !_knownReasons.contains(key)) return null;
    return 'porty_watch_reason_$key'.tr(namedArgs: item.reasonArgs);
  }
}
