import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/home_widget/data/home_widget_store.dart';
import 'package:portfolio_assistant/features/home_widget/providers/widget_prompt_provider.dart';
import 'package:portfolio_assistant/features/home_widget/view/widget_add_steps.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// Desde dónde se abrió la hoja (prop `source` de los eventos).
enum WidgetPromptSource { auto, settings }

class _Session {
  /// Tocó "Agregar" (o entró directo a los pasos): cerrar ya no es
  /// "Ahora no".
  bool engaged = false;
}

/// "Tené a Porty en tu pantalla de inicio": vista previa del widget mediano
/// con los datos reales, "Agregar" y "Ahora no". En Android pide al launcher
/// que lo agregue; si no puede (y en iOS, que no tiene API) muestra los pasos
/// a mano en la misma hoja. Con un widget ya instalado abre directo en los
/// pasos, para sumar otro tamaño.
class WidgetAddSheet extends ConsumerStatefulWidget {
  const WidgetAddSheet({
    super.key,
    required this.source,
    this.startOnSteps = false,
  }) : _session = null;

  const WidgetAddSheet._(this.source, this.startOnSteps, this._session);

  final WidgetPromptSource source;
  final bool startOnSteps;
  final _Session? _session;

  /// Abre la hoja y registra `widget_prompt_shown` / `_dismissed`.
  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    required WidgetPromptSource source,
    bool installed = false,
  }) async {
    final events = ref.read(productEventsProvider);
    final session = _Session()..engaged = installed;
    events.log(ProductEvent.widgetPromptShown, {'source': source.name});
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => WidgetAddSheet._(source, installed, session),
    );
    if (!session.engaged) {
      events.log(ProductEvent.widgetPromptDismissed, {'source': source.name});
    }
  }

  @override
  ConsumerState<WidgetAddSheet> createState() => _WidgetAddSheetState();
}

class _WidgetAddSheetState extends ConsumerState<WidgetAddSheet> {
  late bool _steps = widget.startOnSteps;

  /// El launcher de Android no deja pedir el alta: se explica el porqué.
  bool _manualFallback = false;
  bool _busy = false;

  _Session get _session => widget._session ?? _Session();

  Future<void> _onAdd() async {
    if (_busy) return;
    PortyHapticsService.maybeOf(context)?.selectionTap();
    final store = ref.read(homeWidgetStoreProvider);
    final events = ref.read(productEventsProvider);
    _session.engaged = true;
    setState(() => _busy = true);
    var pinned = false;
    if (store.platform == 'android') {
      try {
        if (await store.isPinSupported()) {
          await store.requestPin();
          pinned = true;
        }
      } catch (_) {}
    }
    events.log(ProductEvent.widgetPromptAddTapped, {
      'platform': store.platform,
      'method': pinned ? 'pin' : 'steps',
    });
    if (!mounted) return;
    if (pinned) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _steps = true;
      _manualFallback = store.platform == 'android';
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final android = ref.watch(homeWidgetStoreProvider).platform == 'android';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.pageHorizontal,
          0,
          AppDimens.pageHorizontal,
          AppDimens.sp8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_steps) ...[
              const _WidgetPreview(),
              const SizedBox(height: AppDimens.sp20),
            ],
            Semantics(
              header: true,
              child: Text(
                !_steps
                    ? 'home_widget_add_title'.tr()
                    : widget.startOnSteps
                    ? 'home_widget_add_steps_more_title'.tr()
                    : 'home_widget_add_steps_title'.tr(),
                textAlign: TextAlign.center,
                style: tt.titleLarge?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  height: 1.25,
                ),
              ),
            ),
            const SizedBox(height: AppDimens.sp8),
            if (!_steps)
              Text(
                'home_widget_add_body'.tr(),
                textAlign: TextAlign.center,
                style: tt.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                  height: 1.5,
                ),
              )
            else ...[
              if (_manualFallback)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppDimens.sp8),
                  child: Text(
                    'home_widget_add_manual_note'.tr(),
                    textAlign: TextAlign.center,
                    style: tt.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ),
              const SizedBox(height: AppDimens.sp12),
              WidgetAddSteps(
                steps: android ? widgetAddStepsAndroid : widgetAddStepsIos,
                onDone: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: AppDimens.sp8),
            ],
            if (!_steps) ...[
              const SizedBox(height: AppDimens.sp24),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _busy ? null : _onAdd,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.textPrimary,
                    foregroundColor: colors.surfaceCard,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppDimens.radiusLg),
                    ),
                  ),
                  child: Text(
                    'home_widget_add_confirm'.tr(),
                    style: tt.titleSmall?.copyWith(
                      color: colors.surfaceCard,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppDimens.sp4),
              SizedBox(
                height: AppDimens.touchTarget,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textSecondary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppDimens.radiusLg),
                    ),
                  ),
                  child: Text(
                    'home_widget_add_later'.tr(),
                    style: tt.titleSmall?.copyWith(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// El widget mediano dibujado en Flutter con lo que dice el snapshot de hoy;
/// sin datos, una versión ilustrativa sin números.
class _WidgetPreview extends ConsumerWidget {
  const _WidgetPreview();

  /// Una línea cualquiera, solo para que se vea la forma.
  static const _sampleChart = [0.2, 0.15, 0.35, 0.3, 0.6, 0.5, 0.8, 0.95];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final data = ref.watch(widgetPreviewProvider).valueOrNull;
    final changeColor = switch (data?.direction) {
      'up' => colors.profit,
      'down' => colors.loss,
      _ => colors.textSecondary,
    };
    final changeLine = data?.changePct ?? '';
    final chart = data == null ? _sampleChart : data.chart;
    final warm = Color.alphaBlend(
      colors.accentWarm.withValues(alpha: 0.16),
      colors.surfaceCard,
    );
    const pad = AppDimens.sp16;

    return Semantics(
      label: 'home_widget_add_preview_a11y'.tr(),
      container: true,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: pad),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [warm, colors.surfaceCard],
            ),
            borderRadius: BorderRadius.circular(AppDimens.radiusXl),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: pad),
                child: Row(
                  children: [
                    const PortyAvatar(size: 40),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        data?.phrase ?? 'home_widget_add_preview_sample'.tr(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tt.titleSmall?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppDimens.sp12),
              Row(
                children: [
                  const SizedBox(width: pad),
                  if (changeLine.isNotEmpty) ...[
                    Text(
                      changeLine,
                      style: tt.headlineMedium?.copyWith(
                        color: changeColor,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  // Hasta el borde, como en el widget.
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child:
                          chart.length < 2
                              ? null
                              : CustomPaint(
                                painter: _PreviewChartPainter(
                                  points: chart,
                                  color: changeColor,
                                ),
                              ),
                    ),
                  ),
                ],
              ),
              if (data?.period != null || data?.question != null) ...[
                const SizedBox(height: AppDimens.sp12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: pad),
                  child: Row(
                    children: [
                      if (data?.period case final period?)
                        Text(
                          period,
                          style: tt.labelMedium?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      const SizedBox(width: AppDimens.sp8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: switch (data?.question) {
                            final question? => _PreviewAsk(question),
                            null => const SizedBox.shrink(),
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// El botón de pregunta del widget (acá no se toca).
class _PreviewAsk extends StatelessWidget {
  const _PreviewAsk(this.question);

  final String question;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          colors.textPrimary.withValues(alpha: 0.08),
          Color.alphaBlend(
            colors.accentWarm.withValues(alpha: 0.16),
            colors.surfaceCard,
          ),
        ),
        borderRadius: BorderRadius.circular(AppDimens.radiusLg),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              question,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: AppDimens.sp8),
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: colors.accentWarm,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.arrow_upward_rounded,
              size: 14,
              color: colors.onAccent,
            ),
          ),
        ],
      ),
    );
  }
}

/// La línea del día y un relleno que se apaga hacia abajo.
class _PreviewChartPainter extends CustomPainter {
  const _PreviewChartPainter({required this.points, required this.color});

  final List<double> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 2.0;
    final line = Path();
    for (final (i, v) in points.indexed) {
      final x = size.width * i / (points.length - 1);
      final y = inset + (size.height - 2 * inset) * (1 - v);
      i == 0 ? line.moveTo(x, y) : line.lineTo(x, y);
    }
    final area =
        Path.from(line)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PreviewChartPainter old) =>
      old.color != color || old.points != points;
}
