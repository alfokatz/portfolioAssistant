import 'package:flutter/material.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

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
