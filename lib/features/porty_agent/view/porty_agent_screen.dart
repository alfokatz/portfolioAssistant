import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/view/widgets/porty_watch_section.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/settings/ui/widgets/settings_picker_sheet.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_status_message.dart';

/// "Lo que Porty agenda": los pedidos que le hiciste en el chat ("avisame
/// cada lunes cómo cerró mi semana"), con pausar, cambiar la hora y borrar.
/// Cada aviso es información de tu cartera, nunca una orden.
class PortyAgentScreen extends ConsumerStatefulWidget {
  const PortyAgentScreen({super.key});

  @override
  ConsumerState<PortyAgentScreen> createState() => _PortyAgentScreenState();
}

class _PortyAgentScreenState extends ConsumerState<PortyAgentScreen> {
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(portyAgentProvider.notifier).load();
    });
  }

  void _fail(Object e) {
    if (!mounted) return;
    final alerts = ref.read(alertProvider.notifier);
    if (e is PortyAgentLimitReached) {
      _openPaywall();
    } else {
      alerts.showError(message: 'porty_agenda_error'.tr());
    }
  }

  Future<void> _openPaywall() => SubscriptionPaywallSheet.show(
    context,
    ref,
    reason: PaywallReason.plans,
    source: PaywallSource.followupLimit,
  );

  Future<void> _toggle(PortySchedule s, bool on) async {
    final notifier = ref.read(portyAgentProvider.notifier);
    try {
      await (on ? notifier.resume(s.id) : notifier.pause(s.id));
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _open(PortySchedule s) async {
    final action = await showModalBottomSheet<_RowAction>(
      context: context,
      builder:
          (ctx) => SettingsPickerSheet(
            title: s.title,
            children: [
              if (s.note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppDimens.sp20,
                    0,
                    AppDimens.sp20,
                    AppDimens.sp8,
                  ),
                  child: Text(
                    s.note,
                    textAlign: TextAlign.center,
                    style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                      color: ctx.customColors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ),
              if (s.cadence != PortyScheduleCadence.onEvent)
                SettingsPickerOption(
                  icon: Icons.schedule_rounded,
                  label: 'porty_agenda_change_time'.tr(),
                  isSelected: false,
                  onTap: () => Navigator.of(ctx).pop(_RowAction.time),
                ),
              SettingsPickerOption(
                icon: Icons.delete_outline_rounded,
                label: 'porty_agenda_delete'.tr(),
                isSelected: false,
                onTap: () => Navigator.of(ctx).pop(_RowAction.delete),
              ),
            ],
          ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _RowAction.time:
        await _pickTime(s);
      case _RowAction.delete:
        await _delete(s);
    }
  }

  Future<void> _pickTime(PortySchedule s) async {
    final parts = s.localTime.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts[0]) ?? 9,
        minute: int.tryParse(parts[1]) ?? 0,
      ),
      helpText: 'porty_agenda_change_time'.tr(),
    );
    if (picked == null || !mounted) return;
    final value =
        '${picked.hour.toString().padLeft(2, '0')}:'
        '${picked.minute.toString().padLeft(2, '0')}';
    try {
      await ref.read(portyAgentProvider.notifier).setLocalTime(s.id, value);
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _delete(PortySchedule s) async {
    final ok = await ConfirmSheet.show(
      context,
      title: 'porty_agenda_delete_title'.tr(),
      body: 'porty_agenda_delete_body'.tr(namedArgs: {'title': s.title}),
      confirmLabel: 'porty_agenda_delete_confirm'.tr(),
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(portyAgentProvider.notifier).delete(s.id);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(portyAgentProvider);
    final notifier = ref.read(portyAgentProvider.notifier);
    final tier = ref.watch(subscriptionProvider.select((s) => s.tier));
    final watching =
        ref.watch(portyHeartbeatEnabledProvider).valueOrNull ?? false;
    return Scaffold(
      appBar: AppBar(),
      body: LoadingSwitcher(
        loading: !state.loaded,
        placeholder:
            (_) => Center(
              child: PortyLoader(messages: LoaderPhrases.portyAgent.lines()),
            ),
        child: (context) {
          if (state.loadFailed && state.schedules.isEmpty) {
            if (watching) {
              return _InlineNote(
                title: 'porty_agenda_error_title'.tr(),
                body: 'porty_agenda_error_body'.tr(),
                actionLabel: 'porty_agenda_retry'.tr(),
                onAction: notifier.load,
              );
            }
            return PortyStatusMessage(
              title: 'porty_agenda_error_title'.tr(),
              body: 'porty_agenda_error_body'.tr(),
              actionLabel: 'porty_agenda_retry'.tr(),
              onAction: notifier.load,
            );
          }
          if (state.schedules.isEmpty) {
            if (watching) {
              return _InlineNote(
                title: 'porty_agenda_empty_title'.tr(),
                body: 'porty_agenda_empty_body'.tr(),
              );
            }
            return PortyStatusMessage(
              title: 'porty_agenda_empty_title'.tr(),
              body: 'porty_agenda_empty_body'.tr(),
              mood: PortyAvatarState.idle,
            );
          }
          return _AgendaList(
            schedules: state.schedules,
            busy: state.busy,
            activeCount: state.activeCount,
            limit: PlanMatrix.of(tier).agentScheduleLimit,
            canUpgrade: PlanMatrix.nextTier(tier) != null,
            onToggle: _toggle,
            onOpen: _open,
            onUpgrade: _openPaywall,
            showWatch: watching,
          );
        },
      ),
    );
  }
}

enum _RowAction { time, delete }

class _AgendaList extends StatelessWidget {
  const _AgendaList({
    required this.schedules,
    required this.busy,
    required this.activeCount,
    required this.limit,
    required this.canUpgrade,
    required this.onToggle,
    required this.onOpen,
    required this.onUpgrade,
    this.showWatch = false,
  });

  final bool showWatch;
  final List<PortySchedule> schedules;
  final Set<String> busy;
  final int activeCount;
  final int limit;
  final bool canUpgrade;
  final Future<void> Function(PortySchedule, bool) onToggle;
  final ValueChanged<PortySchedule> onOpen;
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final full = activeCount >= limit;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        0,
        AppDimens.pageHorizontal,
        AppDimens.sp32,
      ),
      children: [
        PortySays(
          messageKey: 'porty_agenda_says',
          message: Text('porty_agenda_says'.tr()),
          footnote: Text(
            'porty_agenda_footnote'.tr(),
            style: tt.bodySmall?.copyWith(
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sectionGap),
        Text(
          'porty_agenda_count'.tr(
            namedArgs: {'count': '$activeCount', 'limit': '$limit'},
          ),
          style: tt.bodySmall?.copyWith(
            color: colors.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: AppDimens.sp4),
        for (final (i, s) in schedules.indexed) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
          _ScheduleRow(
            schedule: s,
            busy: busy.contains(s.id),
            onToggle: (on) => onToggle(s, on),
            onTap: () => onOpen(s),
          ),
        ],
        if (full && canUpgrade) ...[
          const SizedBox(height: AppDimens.sp16),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onUpgrade,
              style: TextButton.styleFrom(
                foregroundColor: colors.accentBlue,
                minimumSize: const Size(0, AppDimens.touchTarget),
                padding: EdgeInsets.zero,
              ),
              child: Text('porty_agenda_limit_upgrade'.tr()),
            ),
          ),
        ],
        if (showWatch) ...[
          const SizedBox(height: AppDimens.sectionGap),
          const PortyWatchSection(),
        ],
      ],
    );
  }
}

/// Agenda vacía o con error cuando abajo va "Lo que vigilo": un aviso corto
/// en vez de la pantalla entera.
class _InlineNote extends StatelessWidget {
  const _InlineNote({
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        0,
        AppDimens.pageHorizontal,
        AppDimens.sp32,
      ),
      children: [
        Text(title, style: tt.titleMedium?.copyWith(color: colors.textPrimary)),
        const SizedBox(height: AppDimens.sp4),
        Text(
          body,
          style: tt.bodyMedium?.copyWith(
            color: colors.textSecondary,
            height: 1.4,
          ),
        ),
        if (actionLabel != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: colors.accentBlue,
                minimumSize: const Size(0, AppDimens.touchTarget),
                padding: EdgeInsets.zero,
              ),
              child: Text(actionLabel!),
            ),
          ),
        const SizedBox(height: AppDimens.sectionGap),
        const PortyWatchSection(),
      ],
    );
  }
}

class _ScheduleRow extends StatelessWidget {
  const _ScheduleRow({
    required this.schedule,
    required this.busy,
    required this.onToggle,
    required this.onTap,
  });

  final PortySchedule schedule;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final status = PortyScheduleCopy.status(schedule);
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
                      schedule.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyLarge?.copyWith(
                        color:
                            schedule.isActive
                                ? colors.textPrimary
                                : colors.textSecondary,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      PortyScheduleCopy.when(context, schedule),
                      style: tt.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (status != null)
                      Text(
                        status,
                        style: tt.bodySmall?.copyWith(
                          color:
                              schedule.isFailed
                                  ? colors.loss
                                  : colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              Semantics(
                label: 'porty_agenda_toggle'.tr(
                  namedArgs: {'title': schedule.title},
                ),
                child: Switch.adaptive(
                  value: schedule.isActive,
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

/// Cómo se dice cuándo corre un pedido y en qué estado está.
abstract final class PortyScheduleCopy {
  /// "Cada lunes a las 09:00".
  static String when(BuildContext context, PortySchedule s) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final args = <String, String>{
      'time': s.localTime,
      'ticker': s.tickers.isEmpty ? '' : s.tickers.first,
    };
    switch (s.cadence) {
      case PortyScheduleCadence.once:
        final d = s.runOn;
        return 'porty_agenda_when_once'.tr(
          namedArgs: {
            ...args,
            'date': d == null ? '' : DateFormat.MMMMd(locale).format(d),
          },
        );
      case PortyScheduleCadence.daily:
        return 'porty_agenda_when_daily'.tr(namedArgs: args);
      case PortyScheduleCadence.weekly:
        // weekday 0 = domingo; el 6/12/2026 fue domingo.
        final day = DateTime(2026, 12, 6 + (s.weekday ?? 0));
        return 'porty_agenda_when_weekly'.tr(
          namedArgs: {...args, 'weekday': DateFormat.EEEE(locale).format(day)},
        );
      case PortyScheduleCadence.monthly:
        return 'porty_agenda_when_monthly'.tr(
          namedArgs: {...args, 'day': '${s.monthday ?? 1}'},
        );
      case PortyScheduleCadence.onEvent:
        return 'porty_agenda_when_earnings'.tr(namedArgs: args);
    }
  }

  /// La línea de estado, o `null` si está activo.
  static String? status(PortySchedule s) {
    if (s.isFailed) return 'porty_agenda_status_failed'.tr();
    if (s.isPaused) {
      return s.pausedByPlan
          ? 'porty_agenda_status_plan'.tr()
          : 'porty_agenda_status_paused'.tr();
    }
    return null;
  }
}
