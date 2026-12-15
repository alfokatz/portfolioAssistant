import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_bundle.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_format.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/news_chips.dart';

/// Numera las citas en orden de aparición dentro de una pantalla: la primera
/// fuente es la 1.
class BriefCitations {
  final _order = <String>[];

  int indexOf(String key) {
    final i = _order.indexOf(key);
    if (i >= 0) return i + 1;
    _order.add(key);
    return _order.length;
  }
}

/// El marco de una pantalla: el contenido arriba (con scroll si en un
/// teléfono chico no entra) y, si hay, la acción fija abajo.
class BriefStoryFrame extends StatelessWidget {
  const BriefStoryFrame({super.key, required this.child, this.bottom});

  final Widget child;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppDimens.pageHorizontal,
              AppDimens.sp12,
              AppDimens.pageHorizontal,
              AppDimens.sp16,
            ),
            child: child,
          ),
        ),
        if (bottom != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimens.pageHorizontal,
              0,
              AppDimens.pageHorizontal,
              AppDimens.sp8,
            ),
            child: bottom,
          ),
      ],
    );
  }
}

/// El título de una pantalla de varias filas ("Mercado y temas").
class BriefStoryTitle extends StatelessWidget {
  const BriefStoryTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Semantics(
      header: true,
      child: Text(
        text,
        style: tt.displaySmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: context.customColors.textPrimary,
        ),
      ),
    );
  }
}

/// Una frase de Porty con el dato clave en negrita y, al final, la cita del
/// medio (tocarla abre la nota).
class BriefCitedText extends StatelessWidget {
  const BriefCitedText({
    super.key,
    required this.text,
    required this.style,
    required this.source,
    required this.index,
    required this.onTap,
  });

  final String text;
  final TextStyle? style;
  final BriefSource? source;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontWeight: FontWeight.w700);
    return Text.rich(
      TextSpan(
        children: [
          ...DailyBriefFormat.boldFigures(text, bold),
          if (source != null) ...[
            const TextSpan(text: ' '),
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Semantics(
                container: true,
                child: CitationChip(
                  source: source!.source,
                  index: index,
                  onTap: onTap,
                ),
              ),
            ),
          ],
        ],
      ),
      style: style,
    );
  }
}

/// Una fila con el logo de la empresa a la izquierda y su contenido al lado:
/// la forma de las pantallas con varios elementos.
class BriefLogoRow extends StatelessWidget {
  const BriefLogoRow({
    super.key,
    required this.ticker,
    required this.child,
    this.onTap,
    this.semanticsLabel,
  });

  final String ticker;
  final Widget child;
  final VoidCallback? onTap;

  /// Para el lector de pantalla cuando la fila entera es un botón.
  final String? semanticsLabel;

  static const logoSize = 44.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: QaTickerAvatar(ticker: ticker, size: logoSize),
          ),
          const SizedBox(width: AppDimens.sp12),
          Expanded(child: child),
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(top: AppDimens.sp8),
              child: Icon(
                Icons.chevron_right_rounded,
                size: AppDimens.iconMd,
                color: colors.textSecondary,
              ),
            ),
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child:
          onTap == null
              ? row
              : Semantics(
                button: true,
                label: semanticsLabel,
                child: InkWell(onTap: onTap, child: row),
              ),
    );
  }
}
