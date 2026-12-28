import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/nav/portfolio_diagnosis_router.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/providers/portfolio_diagnosis_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';

/// El momento en que la cartera pasa de vacía a tener posiciones (por
/// cualquier camino: a mano, archivo, eToro, el chat). Registra
/// `portfolio_loaded` y, si todavía no vio su primer diagnóstico, lo abre
/// apenas está en la Home sin nada encima (no en medio de una charla con
/// Porty ni arriba de la pantalla de resultado de una importación).
///
/// Quien carga de a una (a mano o por el chat) no se interrumpe, tenga las
/// que tenga: se espera a que pase [quietTime] sin sumar nada y recién ahí se
/// da la cartera por cargada. Cada compra nueva vuelve a empezar la cuenta.
/// Mientras tanto la Home lo ofrece en `DiagnosisEntryCard`. Un archivo o un
/// bróker traen la cartera entera: se abre enseguida.
///
/// Vive en el shell: es el único que sabe qué pestaña está activa.
class FirstPortfolioWatcher extends ConsumerStatefulWidget {
  const FirstPortfolioWatcher({
    super.key,
    required this.isHome,
    required this.child,
    this.quietTime = const Duration(seconds: 150),
  });

  /// Cuánto se espera sin cargas nuevas (pedido del usuario: 2 a 3 minutos).
  final Duration quietTime;

  /// La pestaña activa es la Home.
  final bool isHome;
  final Widget child;

  @override
  ConsumerState<FirstPortfolioWatcher> createState() =>
      _FirstPortfolioWatcherState();
}

class _FirstPortfolioWatcherState extends ConsumerState<FirstPortfolioWatcher> {
  bool _pending = false;
  Timer? _quiet;

  /// Al volver a la Home con la espera vencida (tardó en el formulario o en
  /// el chat) se da un momento: si acaba de sumar algo, la cuenta empieza de
  /// nuevo en vez de abrirse el diagnóstico.
  Timer? _settle;
  static const _settleTime = Duration(seconds: 3);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // En segundo plano los timers se congelan: al volver se rehace la cuenta
    // con la hora real.
    _lifecycle = AppLifecycleListener(onResume: _resumeWait);
    _resumeWait();
  }

  @override
  void dispose() {
    _quiet?.cancel();
    _settle?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Sigue una espera ya empezada (en esta apertura o en otra).
  void _resumeWait() {
    final since = ref.read(diagnosisWaitProvider);
    if (since == null || _pending) return;
    final left = widget.quietTime - DateTime.now().difference(since);
    _waitFor(
      left.isNegative
          ? Duration.zero
          : left > widget.quietTime
          ? widget.quietTime
          : left,
    );
  }

  void _waitFor(Duration time) {
    _quiet?.cancel();
    _quiet = Timer(time, () {
      if (mounted) setState(() => _pending = true);
    });
  }

  /// Sumó algo a mano: la cuenta empieza de nuevo.
  void _loadedByHand() {
    _pending = false;
    _settle?.cancel();
    _settle = null;
    ref.read(diagnosisWaitProvider.notifier).loadedAt(DateTime.now());
    _waitFor(widget.quietTime);
  }

  /// Cuántas posiciones tenía "de verdad": ya cargó bien (no es la caché, la
  /// primera carga ni una carga fallida que dejó ceros). `null` si no se sabe.
  static int? _confirmedCount(HomeState? s) =>
      s == null ||
              s.summary == null ||
              s.loading ||
              s.fromCache ||
              s.quoteError != null
          ? null
          : s.summary!.valuations.length;

  static bool _byHand(String? method) =>
      method == null ||
      method == PortfolioLoadMethod.manual ||
      method == PortfolioLoadMethod.chat;

  /// Posiciones y compras: sumar a un ticker que ya tenía también es cargar.
  static int _size(HomeState s) =>
      (s.summary?.valuations.length ?? 0) + (s.summary?.lots.length ?? 0);

  void _onHome(HomeState? previous, HomeState next) {
    final count = next.summary?.valuations.length ?? 0;
    final before = _confirmedCount(previous);
    if (before == null || count == 0) return;
    final seen = ref.read(diagnosisSeenProvider);
    if (before > 0) {
      final waiting = ref.read(diagnosisWaitProvider) != null;
      if (waiting && !seen && _size(next) > _size(previous!)) _loadedByHand();
      return;
    }
    final method = ref.read(portfolioLoadMethodProvider);
    ref.read(portfolioLoadMethodProvider.notifier).state = null;
    ref.read(productEventsProvider).log(ProductEvent.portfolioLoaded, {
      'method': method ?? PortfolioLoadMethod.manual,
      'count': count,
    });
    if (seen) return;
    if (_byHand(method)) {
      _loadedByHand();
    } else {
      setState(() => _pending = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<HomeState>(homeProvider, _onHome);
    ref.listen<bool>(diagnosisSeenProvider, (_, seen) {
      if (!seen) return;
      // Lo abrió él desde la tarjeta: no hay nada que esperar.
      _quiet?.cancel();
      _settle?.cancel();
      _settle = null;
      _pending = false;
      ref.read(diagnosisWaitProvider.notifier).clear();
    });
    // Al reabrir la app, la cartera puede no haber cargado todavía.
    final loaded = ref.watch(
      homeProvider.select((s) => (_confirmedCount(s) ?? 0) > 0),
    );
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    final ready = _pending && loaded && widget.isHome && onTop;
    if (!ready) {
      _settle?.cancel();
      _settle = null;
    } else if (ref.read(diagnosisWaitProvider) == null) {
      _pending = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _open());
    } else {
      _settle ??= Timer(_settleTime, _open);
    }
    return widget.child;
  }

  void _open() {
    _settle = null;
    if (!mounted) return;
    _pending = false;
    ref.read(diagnosisWaitProvider.notifier).clear();
    if (ref.read(diagnosisSeenProvider)) return;
    context.pushNamed(PortfolioDiagnosisRouter.routeName);
  }
}
