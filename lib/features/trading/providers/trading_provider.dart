import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/env/app_env.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/features/assistant/data/porty_rollout_flag.dart';
import 'package:portfolio_assistant/features/etoro/data/etoro_connection_repository.dart';
import 'package:portfolio_assistant/features/etoro/providers/etoro_connection_provider.dart';
import 'package:portfolio_assistant/features/trading/data/trading_repository.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';

final _tradingFlag = PortyRolloutFlag('trading');

/// Comprar y vender existe solo en builds de develop Y para los usuarios de
/// `app_config.trading`. En prod ni se consulta: antes de sacar este freno
/// hacen falta la aprobación de eToro y los términos nuevos (ver
/// docs/runbooks/trading.md). Falla cerrado.
final tradingEnabledProvider = FutureProvider<bool>((ref) async {
  if (AppEnv.isProd) return false;
  try {
    final userId = ref.read(supabaseAuthServiceProvider).currentUser?.id;
    return await _tradingFlag.enabledFor(userId);
  } catch (_) {
    return false;
  }
});

/// La cuenta de Porty de la que es todo lo de abajo: al cambiar de usuario no
/// queda nada del anterior en pantalla ni preguntando por sus órdenes.
final tradingUserIdProvider = Provider<String?>(
  (ref) => ref.watch(authSessionProvider).valueOrNull?.user.id,
);

class TradingState {
  const TradingState({
    this.status = TradingConnectionStatus.notConnected,
    this.demo = false,
    this.portfolio,
    this.orders = const [],
    this.loaded = false,
    this.loadFailed = false,
    this.busy = false,
    this.error,
  });

  final TradingConnectionStatus status;

  /// Este entorno opera la cuenta demo (dinero virtual).
  final bool demo;

  /// `null` hasta que carga (o si no se pudo: ver [loadFailed]).
  final TradingPortfolio? portfolio;
  final List<TradingOrder> orders;
  final bool loaded;
  final bool loadFailed;

  /// Conectando o desconectando.
  final bool busy;

  /// Código del último error de conexión (ver `TradingMessages`).
  final String? error;

  bool get isConnected => status == TradingConnectionStatus.connected;

  TradingState copyWith({
    TradingConnectionStatus? status,
    bool? demo,
    TradingPortfolio? portfolio,
    List<TradingOrder>? orders,
    bool? loaded,
    bool? loadFailed,
    bool? busy,
    String? error,
    bool clearError = false,
  }) => TradingState(
    status: status ?? this.status,
    demo: demo ?? this.demo,
    portfolio: portfolio ?? this.portfolio,
    orders: orders ?? this.orders,
    loaded: loaded ?? this.loaded,
    loadFailed: loadFailed ?? this.loadFailed,
    busy: busy ?? this.busy,
    error: clearError ? null : (error ?? this.error),
  );
}

class TradingNotifier extends StateNotifier<TradingState> {
  TradingNotifier({
    required TradingRepository repository,
    required EtoroAuthLauncher launcher,
  }) : _repository = repository,
       _launcher = launcher,
       super(const TradingState());

  final TradingRepository _repository;
  final EtoroAuthLauncher _launcher;

  Future<void> load() async {
    try {
      final (:status, :demo) = await _repository.loadAccount();
      if (!mounted) return;
      if (status != TradingConnectionStatus.connected) {
        state = TradingState(
          status: status,
          demo: demo,
          loaded: true,
          error: state.error,
          busy: state.busy,
        );
        return;
      }
      state = state.copyWith(status: status, demo: demo);
      final (portfolio, orders) =
          await (
            _repository.portfolio(),
            _repository.recentOrders(demo: demo),
          ).wait;
      if (!mounted) return;
      state = state.copyWith(
        portfolio: portfolio,
        orders: orders,
        loaded: true,
        loadFailed: false,
      );
    } catch (_) {
      // ¿Hay que reconectar? Lo dejó escrito el servidor.
      final account = await _repository.loadAccount().catchError(
        (_) => (status: state.status, demo: state.demo),
      );
      if (!mounted) return;
      state = state.copyWith(
        status: account.status,
        demo: account.demo,
        loaded: true,
        loadFailed: true,
      );
    }
  }

  Future<void> connect() async {
    if (state.busy) return;
    state = state.copyWith(busy: true, clearError: true);
    try {
      final callback = await _launcher.authenticate(
        await _repository.startConnect(),
      );
      final result = callback?.queryParameters ?? const {'status': 'cancelled'};
      var status = result['status'];
      var reason = result['reason'];
      if (result['handle'] case final handle? when status == 'pending') {
        final done = await _repository.completeConnect(handle);
        status = done.status;
        reason = done.reason;
      }
      if (!mounted) return;
      if (status == 'ok') {
        state = TradingState(demo: state.demo, busy: true);
        await load();
      } else if (status != 'cancelled') {
        state = state.copyWith(error: reason ?? 'failed');
      }
    } on TradingException catch (e) {
      if (mounted) state = state.copyWith(error: e.type);
    } catch (_) {
      if (mounted) state = state.copyWith(error: 'failed');
    } finally {
      if (mounted) state = state.copyWith(busy: false);
    }
  }

  Future<void> disconnect() async {
    if (state.busy) return;
    state = state.copyWith(busy: true, clearError: true);
    try {
      await _repository.disconnect();
      if (mounted) state = TradingState(demo: state.demo, loaded: true);
    } on TradingException catch (e) {
      if (mounted) state = state.copyWith(busy: false, error: e.type);
    }
  }
}

final tradingProvider = StateNotifierProvider<TradingNotifier, TradingState>((
  ref,
) {
  ref.watch(tradingUserIdProvider);
  return TradingNotifier(
    repository: ref.watch(tradingRepositoryProvider),
    launcher: ref.watch(etoroAuthLauncherProvider),
  );
});

/// Trae a Inicio lo que se acaba de operar, si tiene sincronizada su cartera
/// de eToro. Si falla, se actualiza en la próxima sincronización.
final tradingPortfolioSyncProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      final etoro = ref.read(etoroConnectionProvider.notifier);
      await etoro.load();
      await etoro.sync();
    } catch (_) {
      return;
    }
  },
);
