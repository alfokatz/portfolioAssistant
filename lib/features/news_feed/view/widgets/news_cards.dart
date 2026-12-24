import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_chat_link.dart';

/// "Leer en Reuters"; en un comunicado de la SEC, "Leer en la SEC".
String newsReadLabel(NewsArticle a) =>
    a.isFiling
        ? 'news_feed_read_sec'.tr()
        : 'news_feed_read_on'.tr(namedArgs: {'source': a.source});

/// "Comunicado oficial · 8-K": distingue una nota de la SEC de la prensa.
/// Sobrio: tinte `chip`, ícono de documento y tinta, sin color nuevo.
class FilingChip extends StatelessWidget {
  const FilingChip({super.key, this.form});
  final String? form;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final label =
        form == null
            ? 'news_filing_chip'.tr()
            : 'news_filing_chip_form'.tr(namedArgs: {'form': form!});
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.chip,
        borderRadius: BorderRadius.circular(AppDimens.radiusSm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.description_outlined,
                size: 14,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: AppDimens.sp4),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La línea de Porty de la pestaña Noticias: su cara chica y una frase
/// corta que cambia con la pestaña (con fundido; sin movimiento si el
/// sistema lo pide).
class NewsPortyLine extends StatelessWidget {
  const NewsPortyLine({
    super.key,
    required this.messageKey,
    required this.text,
    this.mood = PortyAvatarState.idle,
    this.alignTop = false,
  });

  final Object messageKey;
  final String text;
  final PortyAvatarState mood;

  /// Para un texto de varias líneas (el resumen de una nota): Porty arriba,
  /// a la altura de la primera línea.
  final bool alignTop;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Row(
      crossAxisAlignment:
          alignTop ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        PortyChatLink(
          child: ExcludeSemantics(
            child: PortyAvatar(size: 32, state: mood, animated: true),
          ),
        ),
        const SizedBox(width: AppDimens.sp12),
        Expanded(
          child: AnimatedSwitcher(
            duration:
                reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOutCubic,
            layoutBuilder:
                (current, previous) => Stack(
                  alignment:
                      alignTop ? Alignment.topLeft : Alignment.centerLeft,
                  children: [...previous, if (current != null) current],
                ),
            child: Semantics(
              key: ValueKey(messageKey),
              liveRegion: true,
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  height: 1.4,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Un botón en píldora (36 px a la vista, 44 de zona táctil): relleno tinta
/// o de contorno.
class NewsPill extends StatelessWidget {
  const NewsPill({
    super.key,
    required this.label,
    required this.onTap,
    this.filled = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    Widget pill({required bool wide}) => DecoratedBox(
      decoration: ShapeDecoration(
        color: filled ? colors.textPrimary : colors.surfaceCard,
        shape: StadiumBorder(
          side: filled ? BorderSide.none : BorderSide(color: colors.border),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: wide ? 11 : 9),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: tt.labelLarge?.copyWith(
            color: filled ? colors.surfaceCard : colors.textPrimary,
            fontWeight: filled ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: SizedBox(
          height: AppDimens.touchTarget,
          // Con el ancho fijado por el padre (apilados en `_PillRow`), a todo
          // el ancho; si no, a la medida del texto.
          child: LayoutBuilder(
            builder:
                (context, box) =>
                    box.hasTightWidth
                        ? pill(wide: true)
                        : Center(widthFactor: 1, child: pill(wide: false)),
          ),
        ),
      ),
    );
  }
}
