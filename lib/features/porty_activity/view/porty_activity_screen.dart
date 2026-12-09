import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_status_message.dart';

/// Ajustes → "Lo que hizo Porty": lo que Porty hizo por el usuario después
/// de que lo confirmó en el chat, por día, con "Deshacer" mientras se pueda.
/// Registrado en Porty: nunca se mandó una orden a un bróker.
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

  Future<void> _undo(PortyActionRecord record) async {
    final result = await ref
        .read(portyActivityProvider.notifier)
        .undo(record, source: PortyUndoSource.activity);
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(portyActivityProvider);
    final notifier = ref.read(portyActivityProvider.notifier);
    return Scaffold(
      appBar: AppBar(),
      body: LoadingSwitcher(
        loading: !state.loaded,
        placeholder:
            (_) =>
                Center(child: PortyLoader(message: 'loader_one_moment'.tr())),
        child: (context) {
          if (state.loadFailed && state.records.isEmpty) {
            return PortyStatusMessage(
              title: 'porty_activity_error_title'.tr(),
              body: 'porty_activity_error_body'.tr(),
              actionLabel: 'porty_activity_retry'.tr(),
              onAction: notifier.load,
            );
          }
          if (state.records.isEmpty) {
            return PortyStatusMessage(
              title: 'porty_activity_empty_title'.tr(),
              body: 'porty_activity_empty_body'.tr(),
            );
          }
          return _ActivityList(
            records: state.records,
            undoing: state.undoing,
            now: _now(),
            canUndo: notifier.canUndoRecord,
            onUndo: _undo,
          );
        },
      ),
    );
  }
}

class _ActivityList extends StatelessWidget {
  const _ActivityList({
    required this.records,
    required this.undoing,
    required this.now,
    required this.canUndo,
    required this.onUndo,
  });

  final List<PortyActionRecord> records;
  final Set<String> undoing;
  final DateTime now;
  final bool Function(PortyActionRecord) canUndo;
  final ValueChanged<PortyActionRecord> onUndo;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final groups = <DateTime, List<PortyActionRecord>>{};
    for (final r in records) {
      final d = r.createdAt.toLocal();
      groups.putIfAbsent(DateTime(d.year, d.month, d.day), () => []).add(r);
    }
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
        for (final entry in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimens.sp4),
            child: Semantics(
              header: true,
              child: Text(
                _dayLabel(context, entry.key, now),
                style: tt.titleSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          for (final (i, r) in entry.value.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
            _ActionRow(
              record: r,
              now: now,
              canUndo: canUndo(r),
              busy: undoing.contains(r.id),
              onUndo: () => onUndo(r),
            ),
          ],
          const SizedBox(height: AppDimens.sp20),
        ],
      ],
    );
  }

  static String _dayLabel(BuildContext context, DateTime day, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'porty_activity_today'.tr();
    if (diff == 1) return 'porty_activity_yesterday'.tr();
    return DateFormat.MMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(day);
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.record,
    required this.now,
    required this.canUndo,
    required this.busy,
    required this.onUndo,
  });

  final PortyActionRecord record;
  final DateTime now;
  final bool canUndo;
  final bool busy;
  final VoidCallback onUndo;

  /// Lo que se dice debajo del texto de la acción: hora y estado.
  String _status(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final time = DateFormat.Hm(locale).format(record.createdAt.toLocal());
    final note = switch (record.status) {
      PortyActionStatus.undone => 'porty_activity_undone'.tr(),
      PortyActionStatus.undoFailed => 'porty_undo_changed'.tr(),
      PortyActionStatus.done when record.neverUndoable =>
        'porty_undo_not_possible'.tr(),
      PortyActionStatus.done when !record.canUndo(now) =>
        'porty_activity_undo_expired'.tr(),
      PortyActionStatus.done => null,
    };
    return note == null ? time : '$time · $note';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final label = record.labelKey.tr(namedArgs: record.namedArgs);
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
                    label,
                    style: tt.bodyLarge?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _status(context),
                    style: tt.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            if (canUndo)
              TextButton(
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
              ),
          ],
        ),
      ),
    );
  }
}
