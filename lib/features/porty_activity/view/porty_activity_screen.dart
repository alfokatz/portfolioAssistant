import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/features/porty_activity/view/dream_summary.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_status_message.dart';

/// Ajustes → "Lo que hizo Porty": lo que Porty hizo por el usuario (acciones
/// que confirmó en el chat) y lo que hizo por su cuenta (corridas de fondo),
/// por semana. "Deshacer" solo en las acciones del chat y mientras se pueda.
/// Las revisiones sin nada para avisar se juntan en una línea por semana: el
/// silencio también es trabajo. Registrado en Porty: nunca se mandó una orden
/// a un bróker.
class PortyActivityScreen extends ConsumerStatefulWidget {
  const PortyActivityScreen({super.key, this.clock});

  /// Para tests.
  final DateTime Function()? clock;

  @override
  ConsumerState<PortyActivityScreen> createState() =>
      _PortyActivityScreenState();
}

class _PortyActivityScreenState extends ConsumerState<PortyActivityScreen> {
  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(portyActivityProvider.notifier).load();
    });
  }

  Future<void> _undo(PortyActivityItem item) async {
    if (item.isDream) return _undoDream(item);
    final result = await ref
        .read(portyActivityProvider.notifier)
        .undoItem(item, source: PortyUndoSource.activity);
    if (!mounted) return;
    final alerts = ref.read(alertProvider.notifier);
    switch (result) {
      case PortyUndoResult.done:
        alerts.showSuccess(message: 'porty_undo_done'.tr());
      case PortyUndoResult.changed:
        alerts.showError(message: 'porty_undo_changed'.tr());
      case PortyUndoResult.failed:
        alerts.showError(message: 'porty_undo_failed'.tr());
    }
  }

  Future<void> _undoDream(PortyActivityItem item) async {
    final error = await ref
        .read(portyActivityProvider.notifier)
        .undoDream(item);
    if (!mounted) return;
    final alerts = ref.read(alertProvider.notifier);
    switch (error) {
      case null:
        alerts.showSuccess(message: 'porty_undo_done'.tr());
      case PortyDreamUndoError.notUndoable:
        alerts.showError(message: 'porty_dream_not_undoable'.tr());
      case PortyDreamUndoError.memoryLimitReached:
        alerts.showError(message: 'porty_dream_undo_full'.tr());
      case PortyDreamUndoError.unavailable:
      case PortyDreamUndoError.requestFailed:
        alerts.showError(message: 'porty_undo_failed'.tr());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(portyActivityProvider);
    final notifier = ref.read(portyActivityProvider.notifier);
    return Scaffold(
      appBar: AppBar(),
      body: LoadingSwitcher(
        loading: !state.loaded,
        placeholder:
            (_) => Center(
              child: PortyLoader(messages: LoaderPhrases.portyActivity.lines()),
            ),
        child: (context) {
          if (state.loadFailed && state.items.isEmpty) {
            return PortyStatusMessage(
              title: 'porty_activity_error_title'.tr(),
              body: 'porty_activity_error_body'.tr(),
              actionLabel: 'porty_activity_retry'.tr(),
              onAction: notifier.load,
            );
          }
          if (state.items.isEmpty) {
            return PortyStatusMessage(
              title: 'porty_activity_empty_title'.tr(),
              body: 'porty_activity_empty_body'.tr(),
            );
          }
          return _ActivityList(
            items: state.items,
            undoing: state.undoing,
            now: _now(),
            canUndo: notifier.canUndoItem,
            onUndo: _undo,
          );
        },
      ),
    );
  }
}

/// Una fila de la lista: una acción o corrida suelta, o las revisiones
/// silenciosas de la semana juntas.
sealed class _Entry {}

class _ItemEntry extends _Entry {
  _ItemEntry(this.item);
  final PortyActivityItem item;
}

class _SilentEntry extends _Entry {
  _SilentEntry(this.runs);
  final List<PortyActivityItem> runs;

  /// Total de cosas revisadas (0 si ninguna corrida lo supo).
  int get checked => runs.fold(0, (a, r) => a + r.itemsChecked);
}

class _Week {
  _Week(this.start);
  final DateTime start;
  final entries = <_Entry>[];
}

DateTime _weekStart(DateTime at) {
  final d = at.toLocal();
  return DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));
}

/// Agrupa por semana (lunes a domingo, hora local). Dentro de cada semana
/// las corridas silenciosas van en una sola entrada, en el lugar de la más
/// reciente.
List<_Week> _groupByWeek(List<PortyActivityItem> items) {
  final weeks = <DateTime, _Week>{};
  for (final i in items) {
    final start = _weekStart(i.at);
    final week = weeks.putIfAbsent(start, () => _Week(start));
    if (i.isSilentRun) {
      final existing = week.entries.whereType<_SilentEntry>().firstOrNull;
      if (existing != null) {
        existing.runs.add(i);
      } else {
        week.entries.add(_SilentEntry([i]));
      }
    } else {
      week.entries.add(_ItemEntry(i));
    }
  }
  return weeks.values.toList()..sort((a, b) => b.start.compareTo(a.start));
}

class _ActivityList extends StatelessWidget {
  const _ActivityList({
    required this.items,
    required this.undoing,
    required this.now,
    required this.canUndo,
    required this.onUndo,
  });

  final List<PortyActivityItem> items;
  final Set<String> undoing;
  final DateTime now;
  final bool Function(PortyActivityItem) canUndo;
  final ValueChanged<PortyActivityItem> onUndo;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final weeks = _groupByWeek(items);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        0,
        AppDimens.pageHorizontal,
        AppDimens.sp32,
      ),
      children: [
        PortySays(
          messageKey: 'porty_activity_says',
          message: Text('porty_activity_says'.tr()),
          footnote: Text(
            'batch_receipt_record_note'.tr(),
            style: tt.bodySmall?.copyWith(
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sectionGap),
        for (final week in weeks) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimens.sp4),
            child: Semantics(
              header: true,
              child: Text(
                _weekLabel(context, week.start, now),
                style: tt.titleSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          for (final (i, e) in week.entries.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
            switch (e) {
              _SilentEntry() => _SilentRow(entry: e),
              _ItemEntry() => _ItemRow(
                item: e.item,
                now: now,
                canUndo: canUndo(e.item),
                busy: undoing.contains(e.item.id),
                onUndo: () => onUndo(e.item),
              ),
            },
          ],
          const SizedBox(height: AppDimens.sp20),
        ],
      ],
    );
  }

  static String _weekLabel(BuildContext context, DateTime start, DateTime now) {
    final current = _weekStart(now);
    final diff = current.difference(start).inDays;
    if (diff == 0) return 'porty_activity_this_week'.tr();
    if (diff == 7) return 'porty_activity_last_week'.tr();
    final date = DateFormat.MMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(start);
    return 'porty_activity_week_of'.tr(namedArgs: {'date': date});
  }
}

/// "Hoy", "Ayer" o "lun 7 dic", y la hora.
String _when(BuildContext context, DateTime at, DateTime now) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final d = at.toLocal();
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  final label = switch (diff) {
    0 => 'porty_activity_today'.tr(),
    1 => 'porty_activity_yesterday'.tr(),
    _ => DateFormat.MMMEd(locale).format(d),
  };
  return '$label · ${DateFormat.Hm(locale).format(d)}';
}

class _RowShell extends StatelessWidget {
  const _RowShell({required this.title, required this.subtitle, this.trailing});

  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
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
                    style: tt.bodyLarge?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: tt.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// Las revisiones sin nada para avisar de la semana, en una línea.
class _SilentRow extends StatelessWidget {
  const _SilentRow({required this.entry});

  final _SilentEntry entry;

  @override
  Widget build(BuildContext context) {
    final checked = entry.checked;
    final title =
        checked > 0
            ? 'porty_activity_silent_group'.plural(checked)
            : 'porty_activity_silent_group_unknown'.tr();
    return _RowShell(
      title: title,
      subtitle: 'porty_activity_silent_runs'.plural(entry.runs.length),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.now,
    required this.canUndo,
    required this.busy,
    required this.onUndo,
  });

  final PortyActivityItem item;
  final DateTime now;
  final bool canUndo;
  final bool busy;
  final VoidCallback onUndo;

  /// El texto de la fila; clave sin texto: uno genérico.
  String _label() {
    if (item.isChat) {
      final text = item.labelKey.tr(namedArgs: item.namedArgs);
      return text == item.labelKey
          ? 'porty_activity_action_generic'.tr()
          : text;
    }
    if (item.isDream && item.status == 'done') return dreamSummary(item);
    return PortyRunLabels.known.contains(item.labelKey)
        ? item.labelKey.tr()
        : 'porty_activity_run_generic'.tr();
  }

  /// Hora y, si corresponde, cómo quedó.
  String _status(BuildContext context) {
    final when = _when(context, item.at, now);
    final note = switch (item.status) {
      'done' when item.isDream && item.reason == 'undone' =>
        'porty_activity_undone'.tr(),
      'done' when item.isDream && !canUndo => null,
      'undone' => 'porty_activity_undone'.tr(),
      'undo_failed' => 'porty_undo_changed'.tr(),
      'done' when item.isChat && !canUndo && item.undoUntil == null =>
        'porty_undo_not_possible'.tr(),
      'done' when item.isChat && !canUndo => 'porty_activity_undo_expired'.tr(),
      _ => null,
    };
    return note == null ? when : '$when · $note';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return _RowShell(
      title: _label(),
      subtitle: _status(context),
      trailing:
          canUndo
              ? TextButton(
                onPressed: busy ? null : onUndo,
                style: TextButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  minimumSize: const Size(AppDimens.touchTarget, 44),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.undo_rounded,
                      size: AppDimens.iconMd,
                      color: colors.accentBlue,
                    ),
                    const SizedBox(width: AppDimens.sp4),
                    Text(
                      'porty_undo'.tr(),
                      style: tt.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              )
              : null,
    );
  }
}
