import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_eval_sample.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/eval_samples_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_status_message.dart';

/// Ajustes → Lo que Porty sabe de vos → "Respuestas que mandaste": las
/// respuestas que el usuario eligió mandar al equipo. Se ven y se borran de
/// a una o todas (S12).
class SentSamplesScreen extends ConsumerStatefulWidget {
  const SentSamplesScreen({super.key});

  @override
  ConsumerState<SentSamplesScreen> createState() => _SentSamplesScreenState();
}

class _SentSamplesScreenState extends ConsumerState<SentSamplesScreen> {
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(evalSamplesProvider.notifier).load();
    });
  }

  Future<void> _delete(PortyEvalSample sample) async {
    try {
      await ref.read(evalSamplesProvider.notifier).remove(sample.id);
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'sent_samples_error'.tr());
    }
  }

  Future<void> _deleteAll() async {
    final confirmed = await ConfirmSheet.show(
      context,
      title: 'sent_samples_clear_title'.tr(),
      body: 'sent_samples_clear_body'.tr(),
      confirmLabel: 'sent_samples_clear_confirm'.tr(),
    );
    if (!confirmed) return;
    try {
      await ref.read(evalSamplesProvider.notifier).clear();
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'sent_samples_error'.tr());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(evalSamplesProvider);
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Scaffold(
      appBar: AppBar(),
      body: LoadingSwitcher(
        loading: !state.loaded,
        placeholder:
            (_) => Center(
              child: PortyLoader(messages: LoaderPhrases.sentSamples.lines()),
            ),
        child: (context) {
          if (state.loadFailed && state.samples.isEmpty) {
            return PortyStatusMessage(
              title: 'sent_samples_load_error_title'.tr(),
              body: 'sent_samples_load_error_body'.tr(),
              actionLabel: 'porty_activity_retry'.tr(),
              onAction: ref.read(evalSamplesProvider.notifier).load,
            );
          }
          if (state.samples.isEmpty) {
            return PortyStatusMessage(
              title: 'sent_samples_empty_title'.tr(),
              body: 'sent_samples_empty_body'.tr(),
            );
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
                messageKey: 'sent_samples_says',
                message: Text('sent_samples_says'.tr()),
                footnote: Text(
                  'sent_samples_note'.tr(),
                  style: tt.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: AppDimens.sectionGap),
              for (final (i, s) in state.samples.indexed) ...[
                if (i > 0)
                  Divider(height: 1, thickness: 1, color: colors.border),
                _SampleRow(sample: s, locale: locale, onDelete: _delete),
              ],
              const SizedBox(height: AppDimens.sp20),
              Center(
                child: TextButton(
                  onPressed: _deleteAll,
                  child: Text(
                    'sent_samples_clear'.tr(),
                    style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SampleRow extends StatelessWidget {
  const _SampleRow({
    required this.sample,
    required this.locale,
    required this.onDelete,
  });

  final PortyEvalSample sample;
  final String locale;
  final ValueChanged<PortyEvalSample> onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final date = DateFormat.MMMd(locale);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.sp8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: AppDimens.sp8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sample.question,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyLarge?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp4),
                  Text(
                    sample.answer,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp4),
                  Text(
                    'sent_samples_dates'.tr(
                      namedArgs: {
                        'sent': date.format(sample.createdAt.toLocal()),
                        'expires': date.format(sample.expiresAt.toLocal()),
                      },
                    ),
                    style: tt.bodySmall?.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'sent_samples_delete'.tr(),
            onPressed: () => onDelete(sample),
            icon: Icon(
              Icons.close_rounded,
              size: AppDimens.iconMd,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
