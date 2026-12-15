import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/motion_aware_size.dart';

/// Piezas de las tarjetas de datos (rayos X, dividendos, simulación): filas
/// editoriales con divisores, sin cards adentro y sin colores de bueno o
/// malo. Los montos van con cifras tabulares.

/// Un título de sección y sus filas separadas por un divisor fino.
class FactSection extends StatelessWidget {
  const FactSection({super.key, this.title, required this.children});

  /// Sin título, solo las filas.
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Semantics(
            header: true,
            child: Text(
              title!,
              style: tt.titleSmall?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp4),
        ],
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Divider(height: 1, color: colors.border),
          children[i],
        ],
      ],
    );
  }
}

/// Una fila: texto a la izquierda (con una línea chica debajo) y el valor a
/// la derecha.
class FactRow extends StatelessWidget {
  const FactRow({
    super.key,
    required this.label,
    this.caption,
    this.value,
    this.valueCaption,
  });

  final String label;
  final String? caption;
  final String? value;
  final String? valueCaption;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    const tabular = [FontFeature.tabularFigures()];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: tt.bodyMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (caption != null)
                  Text(
                    caption!,
                    style: tt.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      height: 1.4,
                      fontFeatures: tabular,
                    ),
                  ),
              ],
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: AppDimens.sp12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value!,
                  style: tt.bodyMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: tabular,
                  ),
                ),
                if (valueCaption != null)
                  Text(
                    valueCaption!,
                    style: tt.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: tabular,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// El pie obligatorio de una tarjeta (rótulo de fecha, fuente y "no es una
/// recomendación"): texto chico, siempre visible.
class FactNote extends StatelessWidget {
  const FactNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Text(
      text,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: colors.textSecondary,
        height: 1.45,
      ),
    );
  }
}

/// Porty arriba de una tarjeta de datos: su cara chica y la conclusión en
/// una frase armada con los números de la tarjeta (nunca la escribe el
/// modelo). Cuando cambia la frase ([messageKey]), entra con un fundido.
class FactPortyLine extends StatelessWidget {
  const FactPortyLine({
    super.key,
    required this.text,
    required this.messageKey,
    this.mood = PortyAvatarState.idle,
  });

  final String text;
  final Object messageKey;
  final PortyAvatarState mood;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: PortyAvatar(size: 30, state: mood)),
        const SizedBox(width: AppDimens.sp12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: AnimatedSwitcher(
              duration:
                  reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeOutCubic,
              layoutBuilder:
                  (current, previous) => Stack(
                    alignment: Alignment.topLeft,
                    children: [...previous, if (current != null) current],
                  ),
              child: Semantics(
                key: ValueKey(messageKey),
                liveRegion: true,
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                    letterSpacing: -0.1,
                    color: colors.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Una barra horizontal fina que muestra cuánto pesa algo. [fraction] va de
/// 0 a 1 (relativo al más grande de la lista, para que se lea la
/// diferencia). [secondary], si viene, es la parte "de otro origen" de la
/// misma barra (por ejemplo, lo que llega por los fondos) y se pinta más
/// clara a continuación. Tinta sobre el riel: sin colores de bueno o malo.
class FactBar extends StatelessWidget {
  const FactBar({super.key, required this.fraction, this.secondary = 0});

  final double fraction;
  final double secondary;

  static const height = 6.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final main = fraction.clamp(0.0, 1.0);
    final extra = secondary.clamp(0.0, 1.0 - main);
    final radius = BorderRadius.circular(height / 2);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              return Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: colors.track)),
                  if (extra > 0)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: w * (main + extra),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.chartLine.withValues(alpha: 0.35),
                          borderRadius: radius,
                        ),
                      ),
                    ),
                  if (main > 0)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: w * main,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.chartLine,
                          borderRadius: radius,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Una fila con barra: el nombre y el valor arriba, la barra en el medio y
/// una línea chica abajo (el detalle que antes iba como caption).
class FactBarRow extends StatelessWidget {
  const FactBarRow({
    super.key,
    required this.label,
    required this.value,
    required this.fraction,
    this.secondary = 0,
    this.caption,
    this.valueCaption,
  });

  final String label;
  final String value;
  final double fraction;
  final double secondary;
  final String? caption;
  final String? valueCaption;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    const tabular = [FontFeature.tabularFigures()];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: tt.bodyMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (valueCaption != null) ...[
                Text(
                  valueCaption!,
                  style: tt.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    fontFeatures: tabular,
                  ),
                ),
                const SizedBox(width: AppDimens.sp8),
              ],
              Text(
                value,
                style: tt.bodyMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.sp6),
          FactBar(fraction: fraction, secondary: secondary),
          if (caption != null) ...[
            const SizedBox(height: AppDimens.sp6),
            Text(
              caption!,
              style: tt.bodySmall?.copyWith(
                color: colors.textSecondary,
                height: 1.4,
                fontFeatures: tabular,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Muestra las primeras [visible] filas y un "Ver N más" que despliega el
/// resto (y "Ver menos" para volver). Con pocas filas no muestra nada extra.
class FactExpandableList extends StatefulWidget {
  const FactExpandableList({
    super.key,
    required this.children,
    this.visible = 5,
    this.divided = true,
  });

  final List<Widget> children;
  final int visible;

  /// Divisor fino entre filas.
  final bool divided;

  @override
  State<FactExpandableList> createState() => _FactExpandableListState();
}

class _FactExpandableListState extends State<FactExpandableList> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final all = widget.children;
    // Si sobra una sola, se muestra entera: un "Ver 1 más" no ahorra nada.
    final cut = all.length > widget.visible + 1 && !_open;
    final shown = cut ? all.take(widget.visible).toList() : all;
    final hidden = all.length - widget.visible;
    return MotionAwareSize(
      duration: const Duration(milliseconds: 220),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0 && widget.divided)
              Divider(height: 1, color: colors.border),
            shown[i],
          ],
          if (all.length > widget.visible + 1)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('fact_show_more'),
                onPressed: () {
                  PortyHapticsService.maybeOf(context)?.selectionTap();
                  setState(() => _open = !_open);
                },
                style: TextButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimens.sp4,
                  ),
                  minimumSize: const Size(0, AppDimens.touchTarget),
                ),
                iconAlignment: IconAlignment.end,
                icon: Icon(
                  _open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 20,
                ),
                label: Text(
                  _open
                      ? 'facts_show_less'.tr()
                      : 'facts_show_more'.tr(namedArgs: {'n': '$hidden'}),
                  style: Theme.of(
                    context,
                  ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
