import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/loading/button_spinner.dart';

/// "Deslizá para comprar": para lo que mueve plata, donde un toque sin querer
/// sale caro. Solo cuenta si se suelta al final del recorrido; antes, vuelve.
///
/// Con lector de pantalla no se puede deslizar: ahí es un botón común con la
/// etiqueta [semanticLabel].
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onConfirmed,
    this.loading = false,
  });

  final String label;
  final String semanticLabel;

  /// Al terminar, si sigue en pantalla, el control vuelve al inicio.
  final Future<void> Function() onConfirmed;
  final bool loading;

  static const height = 56.0;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm>
    with SingleTickerProviderStateMixin {
  static const _pad = 4.0;
  static const _thumb = SlideToConfirm.height - _pad * 2;

  /// Cuánto del recorrido hay que hacer.
  static const _threshold = 0.9;

  late final _position = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  bool _running = false;

  bool get _busy => _running || widget.loading;

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _moveTo(double target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = target;
    } else {
      _position.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _running = true);
    PortyHapticsService.maybeOf(context)?.slideConfirmed();
    _moveTo(1);
    try {
      await widget.onConfirmed();
    } finally {
      if (mounted) {
        setState(() => _running = false);
        _moveTo(0);
      }
    }
  }

  void _release() {
    if (_busy) return;
    _position.value >= _threshold ? _confirm() : _moveTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Semantics(
      container: true,
      button: true,
      enabled: !_busy,
      label: widget.semanticLabel,
      onTap: _busy ? null : _confirm,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final travel = box.maxWidth - _thumb - _pad * 2;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            // El control sigue al dedo desde que toca, sin perder el tramo que
            // tarda en decidirse quién se queda con el gesto.
            dragStartBehavior: DragStartBehavior.down,
            // Siempre se queda con el gesto: si no, deslizar acá mientras se
            // manda la orden cambiaría de pestaña.
            onHorizontalDragUpdate: (d) {
              if (!_busy) _position.value += d.delta.dx / travel;
            },
            onHorizontalDragEnd: (_) => _release(),
            onHorizontalDragCancel: () {
              if (!_busy) _moveTo(0);
            },
            child: Container(
              height: SlideToConfirm.height,
              padding: const EdgeInsets.all(_pad),
              decoration: BoxDecoration(
                color: colors.textPrimary,
                borderRadius: BorderRadius.circular(AppDimens.radiusLg),
              ),
              child: AnimatedBuilder(
                animation: _position,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: _thumb + AppDimens.sp8,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: colors.surfaceCard,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                builder:
                    (context, label) => Stack(
                      fit: StackFit.expand,
                      children: [
                        // Se apaga a medida que el control la tapa.
                        Opacity(
                          opacity: (1 - _position.value * 1.6).clamp(0, 1),
                          child: label,
                        ),
                        Positioned(
                          left: _position.value * travel,
                          top: 0,
                          bottom: 0,
                          width: _thumb,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surfaceCard,
                              borderRadius: BorderRadius.circular(
                                AppDimens.radiusLg - _pad,
                              ),
                            ),
                            child: Center(
                              child:
                                  _busy
                                      ? ButtonSpinner(color: colors.textPrimary)
                                      : Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 22,
                                        color: colors.textPrimary,
                                      ),
                            ),
                          ),
                        ),
                      ],
                    ),
              ),
            ),
          );
        },
      ),
    );
  }
}
