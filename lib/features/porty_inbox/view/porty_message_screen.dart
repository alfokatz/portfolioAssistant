import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/view/porty_chat_sheet.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/next_step_chips.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_messages_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_status_message.dart';

/// Un mensaje de Porty: lo que dice, de dónde sale cada número, los
/// próximos pasos, "¿Te sirvió?" y "Preguntale a Porty" (que abre el chat
/// con la pregunta del mensaje: eso sí es una consulta normal).
class PortyMessageScreen extends ConsumerStatefulWidget {
  const PortyMessageScreen({super.key, required this.messageId});

  final String messageId;

  @override
  ConsumerState<PortyMessageScreen> createState() => _PortyMessageScreenState();
}

enum _Phase { loading, ready, missing, failed }

class _PortyMessageScreenState extends ConsumerState<PortyMessageScreen> {
  _Phase _phase = _Phase.loading;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (mounted) setState(() => _phase = _Phase.loading);
    try {
      final notifier = ref.read(portyMessagesProvider.notifier);
      final message = await notifier.find(widget.messageId);
      if (!mounted) return;
      if (message == null) {
        setState(() => _phase = _Phase.missing);
        return;
      }
      setState(() => _phase = _Phase.ready);
      await notifier.markRead(message.id);
    } catch (_) {
      if (mounted) setState(() => _phase = _Phase.failed);
    }
  }

  PortyMessage? get _message {
    for (final m in ref.watch(portyMessagesProvider).messages) {
      if (m.id == widget.messageId) return m;
    }
    return null;
  }

  Future<void> _rate(bool useful) async {
    try {
      await ref
          .read(portyMessagesProvider.notifier)
          .rate(widget.messageId, useful: useful);
    } catch (_) {
      if (mounted) {
        ref
            .read(alertProvider.notifier)
            .showError(message: 'porty_message_error'.tr());
      }
    }
  }

  Future<void> _dismiss() async {
    try {
      await ref.read(portyMessagesProvider.notifier).dismiss(widget.messageId);
      if (mounted) Navigator.of(context).maybePop();
    } catch (_) {
      if (mounted) {
        ref
            .read(alertProvider.notifier)
            .showError(message: 'porty_message_error'.tr());
      }
    }
  }

  void _ask(String question) =>
      PortyChatSheet.show(context, question: question);

  @override
  Widget build(BuildContext context) {
    final message = _message;
    return Scaffold(
      appBar: AppBar(),
      body: LoadingSwitcher(
        loading: _phase == _Phase.loading,
        placeholder:
            (_) =>
                Center(child: PortyLoader(message: 'loader_one_moment'.tr())),
        child: (context) {
          if (_phase == _Phase.failed) {
            return PortyStatusMessage(
              title: 'porty_message_failed_title'.tr(),
              body: 'porty_message_failed_body'.tr(),
              actionLabel: 'porty_agenda_retry'.tr(),
              onAction: _load,
            );
          }
          if (message == null) {
            return PortyStatusMessage(
              title: 'porty_message_missing_title'.tr(),
              body: 'porty_message_missing_body'.tr(),
              mood: PortyAvatarState.idle,
            );
          }
          return _MessageBody(
            message: message,
            onAsk: _ask,
            onRate: _rate,
            onDismiss: _dismiss,
          );
        },
      ),
    );
  }
}

class _MessageBody extends StatelessWidget {
  const _MessageBody({
    required this.message,
    required this.onAsk,
    required this.onRate,
    required this.onDismiss,
  });

  final PortyMessage message;
  final ValueChanged<String> onAsk;
  final ValueChanged<bool> onRate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final question = message.question;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        AppDimens.sp8,
        AppDimens.pageHorizontal,
        AppDimens.sp32,
      ),
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: PortyAvatar(
                size: 32,
                state: PortyAvatarState.idle,
                animated: false,
              ),
            ),
            const SizedBox(width: AppDimens.sp8),
            Expanded(
              child: Text(
                DateFormat.MMMMd(
                  locale,
                ).add_Hm().format(message.createdAt.toLocal()),
                style: tt.bodySmall?.copyWith(
                  color: colors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppDimens.sp16),
        Semantics(
          header: true,
          child: Text(
            message.title,
            style: tt.headlineSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              height: 1.25,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp12),
        Text(
          message.body,
          style: tt.bodyLarge?.copyWith(
            color: colors.textPrimary,
            height: 1.5,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (message.chips.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp20),
          NextStepChips(
            steps: message.chips,
            surface: NextStepSurface.inbox,
            onAsk: onAsk,
          ),
        ],
        if (message.facts.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sectionGap),
          _Facts(facts: message.facts),
        ],
        if (question != null) ...[
          const SizedBox(height: AppDimens.sectionGap),
          PositionPrimaryButton(
            label: 'porty_message_ask'.tr(),
            onPressed: () => onAsk(question),
          ),
        ],
        const SizedBox(height: AppDimens.sectionGap),
        _Feedback(feedback: message.feedback, onRate: onRate),
        const SizedBox(height: AppDimens.sp16),
        Text(
          'porty_message_footnote'.tr(),
          style: tt.bodySmall?.copyWith(
            color: colors.textSecondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: AppDimens.sp8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: onDismiss,
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(0, AppDimens.touchTarget),
              padding: EdgeInsets.zero,
            ),
            child: Text('porty_message_dismiss'.tr()),
          ),
        ),
      ],
    );
  }
}

/// "De dónde sale": cada dato con su fuente y su fecha.
class _Facts extends StatelessWidget {
  const _Facts({required this.facts});

  final List<PortyFact> facts;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'porty_message_facts_title'.tr(),
            style: tt.titleSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp4),
        for (final (i, f) in facts.indexed) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.label,
                        style: tt.bodyMedium?.copyWith(
                          color: colors.textPrimary,
                          height: 1.35,
                        ),
                      ),
                      if (_source(f, locale) case final src?)
                        Text(
                          src,
                          style: tt.bodySmall?.copyWith(
                            color: colors.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppDimens.sp12),
                Text(
                  PortyFactFormat.value(f),
                  style: tt.bodyMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static String? _source(PortyFact f, String locale) {
    final parts = [
      if (f.source != null && f.source!.isNotEmpty) f.source!,
      if (f.asOf != null) DateFormat.MMMMd(locale).format(f.asOf!.toLocal()),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// Cómo se escribe el valor de un dato según su unidad.
abstract final class PortyFactFormat {
  static String value(PortyFact f) {
    final v = f.value;
    if (v is! num) return '$v';
    final d = v.toDouble();
    return switch (f.unit) {
      'usd' => AppNumberFormat.money(d),
      'pct' => AppNumberFormat.percent(d),
      'shares' => AppNumberFormat.shares(d),
      _ => AppNumberFormat.shares(d, maxDecimals: 2),
    };
  }
}

class _Feedback extends StatelessWidget {
  const _Feedback({required this.feedback, required this.onRate});

  final String? feedback;
  final ValueChanged<bool> onRate;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    if (feedback != null) {
      return Text(
        'porty_message_thanks'.tr(),
        style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            'porty_message_useful_question'.tr(),
            style: tt.bodyMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        TextButton(
          onPressed: () => onRate(true),
          style: TextButton.styleFrom(
            foregroundColor: colors.textPrimary,
            minimumSize: const Size(
              AppDimens.touchTarget,
              AppDimens.touchTarget,
            ),
          ),
          child: Text('porty_message_useful_yes'.tr()),
        ),
        TextButton(
          onPressed: () => onRate(false),
          style: TextButton.styleFrom(
            foregroundColor: colors.textPrimary,
            minimumSize: const Size(
              AppDimens.touchTarget,
              AppDimens.touchTarget,
            ),
          ),
          child: Text('porty_message_useful_no'.tr()),
        ),
      ],
    );
  }
}
