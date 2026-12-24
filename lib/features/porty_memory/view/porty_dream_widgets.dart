import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:portfolio_assistant/features/porty_activity/view/dream_summary.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// "Ordené tu memoria: junté 3 y borré 2 viejas · Deshacer", mientras la
/// ventana de 7 días del dreaming siga abierta. Fila editorial, sin card.
class PortyDreamNotice extends StatelessWidget {
  const PortyDreamNotice({
    super.key,
    required this.run,
    required this.busy,
    required this.onUndo,
  });

  final PortyActivityItem run;
  final bool busy;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            dreamSummary(run),
            style: tt.bodyMedium?.copyWith(
              color: colors.textPrimary,
              height: 1.4,
            ),
          ),
        ),
        TextButton(
          onPressed: busy ? null : onUndo,
          style: TextButton.styleFrom(
            foregroundColor: colors.textPrimary,
            minimumSize: const Size(AppDimens.touchTarget, 44),
          ),
          child: Text(
            'porty_undo'.tr(),
            style: tt.titleSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// "Cómo te responde Porty": largo, nivel y tono editables, y la nota que
/// Porty anotó (texto no confiable: siempre texto plano). Tocar la opción ya
/// elegida la saca ("sin preferencia"). Editar lo deja fijado por el usuario:
/// el dreaming no lo vuelve a tocar.
class PortyStyleSection extends StatelessWidget {
  const PortyStyleSection({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.onReset,
  });

  final PortyAgentSettings settings;

  /// Un cambio de largo, nivel o tono (las otras dos y la nota se conservan).
  final void Function({
    PortyAnswerLength? length,
    PortyAnswerLevel? level,
    PortyAnswerTone? tone,
  })
  onChanged;

  /// "Que decida Porty": limpia las cuatro columnas.
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final notes = settings.styleNotes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'porty_style_title'.tr(),
            style: tt.titleSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp4),
        Text(
          settings.styleSource == PortyStyleSource.dream
              ? 'porty_style_subtitle_dream'.tr()
              : 'porty_style_subtitle'.tr(),
          style: tt.bodySmall?.copyWith(
            color: colors.textSecondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: AppDimens.sp12),
        _Choice<PortyAnswerLength>(
          label: 'porty_style_length'.tr(),
          selected: settings.answerLength,
          options: {
            PortyAnswerLength.short: 'porty_style_length_short'.tr(),
            PortyAnswerLength.medium: 'porty_style_length_medium'.tr(),
            PortyAnswerLength.long: 'porty_style_length_long'.tr(),
          },
          onChanged:
              (v) => onChanged(
                length: v,
                level: settings.answerLevel,
                tone: settings.answerTone,
              ),
        ),
        _Choice<PortyAnswerLevel>(
          label: 'porty_style_level'.tr(),
          selected: settings.answerLevel,
          options: {
            PortyAnswerLevel.basic: 'porty_style_level_basic'.tr(),
            PortyAnswerLevel.intermediate:
                'porty_style_level_intermediate'.tr(),
            PortyAnswerLevel.advanced: 'porty_style_level_advanced'.tr(),
          },
          onChanged:
              (v) => onChanged(
                length: settings.answerLength,
                level: v,
                tone: settings.answerTone,
              ),
        ),
        _Choice<PortyAnswerTone>(
          label: 'porty_style_tone'.tr(),
          selected: settings.answerTone,
          options: {
            PortyAnswerTone.casual: 'porty_style_tone_casual'.tr(),
            PortyAnswerTone.neutral: 'porty_style_tone_neutral'.tr(),
          },
          onChanged:
              (v) => onChanged(
                length: settings.answerLength,
                level: settings.answerLevel,
                tone: v,
              ),
        ),
        if (notes != null) ...[
          const SizedBox(height: AppDimens.sp4),
          // Texto plano: lo escribió un modelo o el usuario, nunca se
          // interpreta.
          Text(
            'porty_style_notes'.tr(namedArgs: {'notes': notes}),
            style: tt.bodySmall?.copyWith(
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
        ],
        if (settings.hasStyle)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onReset,
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              child: Text(
                'porty_style_reset'.tr(),
                style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
            ),
          ),
      ],
    );
  }
}

class _Choice<T extends Object> extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T? selected;
  final Map<T, String> options;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: tt.bodySmall?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppDimens.sp4),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<T>(
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              segments: [
                for (final e in options.entries)
                  ButtonSegment(
                    value: e.key,
                    label: Text(
                      e.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              selected: {if (selected != null) selected!},
              onSelectionChanged: (s) => onChanged(s.isEmpty ? null : s.first),
            ),
          ),
        ],
      ),
    );
  }
}
