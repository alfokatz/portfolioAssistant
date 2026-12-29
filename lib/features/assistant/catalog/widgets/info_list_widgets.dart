import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:genui/genui.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_tokens.dart';
import 'package:portfolio_assistant/features/assistant/catalog/widgets/qa_card_shell.dart';

/// La card genérica (`QaInfoList`): para lo que no tiene card propia (las
/// alertas, la cuenta, los ajustes…). El modelo pone un título y filas
/// (título, detalle, valor); los números que escribe tienen que estar en
/// los resultados de las tools del turno (lo controla
/// `AssistantAnswerReview`), así una card genérica tampoco inventa cifras.
abstract final class InfoListWidgets {
  static const icons = <String, IconData>{
    'list': Icons.list_alt_rounded,
    'alert': Icons.notifications_active_outlined,
    'account': Icons.person_outline_rounded,
    'settings': Icons.tune_rounded,
    'goal': Icons.flag_outlined,
  };

  static const tones = {'positive', 'negative', 'neutral'};

  static String tickerOf(Map<dynamic, dynamic> row) =>
      '${row['ticker'] ?? ''}'.trim().toUpperCase();

  static Widget qaInfoList(CatalogItemContext ctx) {
    final data = ctx.data as JsonMap;
    final rows = [
      for (final r in (data['rows'] as List? ?? const []))
        if (r is Map && '${r['title'] ?? ''}'.trim().isNotEmpty) r,
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    // Con logo solo si lo tienen todas: mezcladas, los textos no alinean.
    final showAvatars = rows.every((r) => tickerOf(r).isNotEmpty);
    final title = '${data['title'] ?? ''}'.trim();
    final footnote = '${data['footnote'] ?? ''}'.trim();
    return QaCardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          QaCardTitle(
            title: title.isEmpty ? 'qa_info_found'.tr() : title,
            icon: icons[data['icon']] ?? Icons.list_alt_rounded,
          ),
          const SizedBox(height: QaSpace.sectionGap),
          for (final (i, r) in rows.take(8).indexed) ...[
            if (i > 0) const SizedBox(height: QaSpace.rowGap),
            _InfoRow(row: r, showAvatar: showAvatars),
          ],
          if (footnote.isNotEmpty) ...[
            const SizedBox(height: QaSpace.sectionGap),
            Text(footnote, style: QaText.caption),
          ],
        ],
      ),
    );
  }
}

/// Una fila: el título con su valor al lado y el detalle abajo, a todo el
/// ancho. El valor nunca le saca ancho al detalle: si es largo ("28,6 % ·
/// 22,6 % · 17,9 %") baja a su propia línea.
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.row, required this.showAvatar});

  final Map<dynamic, dynamic> row;
  final bool showAvatar;

  /// Hasta cuántos caracteres va el valor al lado del título.
  static const _inlineValueChars = 14;

  @override
  Widget build(BuildContext context) {
    final title = '${row['title']}'.trim();
    final detail = '${row['detail'] ?? ''}'.trim();
    final value = '${row['value'] ?? ''}'.trim();
    final question = '${row['question'] ?? ''}'.trim();
    final inline = value.isNotEmpty && value.length <= _inlineValueChars;
    final valueText = Text(
      value,
      textAlign: inline ? TextAlign.end : TextAlign.start,
      style: QaText.valueSm.copyWith(
        color: switch (row['tone']) {
          'positive' => QaColors.profit,
          'negative' => QaColors.loss,
          _ => QaColors.textPrimary,
        },
      ),
    );
    final hasMore = detail.isNotEmpty || (value.isNotEmpty && !inline);
    final content = Row(
      crossAxisAlignment:
          hasMore ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        if (showAvatar) ...[
          QaTickerAvatar(ticker: InfoListWidgets.tickerOf(row), size: 32),
          const SizedBox(width: QaSpace.gap),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: Text(title, style: QaText.bodyStrong)),
                  if (inline) ...[
                    const SizedBox(width: QaSpace.gap),
                    // Con letra grande el valor baja de línea, no desborda.
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: valueText,
                    ),
                  ],
                ],
              ),
              if (value.isNotEmpty && !inline) ...[
                const SizedBox(height: 2),
                valueText,
              ],
              if (detail.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(detail, style: QaText.label),
              ],
            ],
          ),
        ),
        if (question.isNotEmpty) ...[
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: QaColors.textSecondary,
          ),
        ],
      ],
    );
    return question.isEmpty
        ? content
        : QaTappable(question: question, child: content);
  }
}
