import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/env/app_env.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/features/assistant/data/porty_rollout_flag.dart';
import 'package:portfolio_assistant/features/etoro/data/etoro_connection_repository.dart';
import 'package:portfolio_assistant/features/practice_trading/data/practice_repository.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';

final _practiceFlag = PortyRolloutFlag('practice_trading');

/// Operar en práctica existe solo en builds de develop Y para los usuarios
/// de `app_config.practice_trading`. En prod ni se consulta. Falla cerrado.
final practiceTradingEnabledProvider = FutureProvider<bool>((ref) async {
  if (AppEnv.isProd) return false;
  try {
    final userId = ref.read(supabaseAuthServiceProvider).currentUser?.id;
    return await _practiceFlag.enabledFor(userId);
  } catch (_) {
    return false;
  }
});

/// La cuenta de Porty de la que es todo lo de abajo: al cambiar de usuario no
/// queda nada del anterior en pantalla ni preguntando por sus órdenes.
final practiceUserIdProvider = Provider<String?>(
  (ref) => ref.watch(authSessionProvider).valueOrNull?.user.id,
);

class PracticeState {
  const PracticeState({
    this.status = PracticeConnectionStatus.notConnected,
    this.portfolio,
    this.orders = const [],
    this.loaded = false,
    this.loadFailed = false,
    this.busy = false,
    this.error,
  });

  final PracticeConnectionStatus status;

  /// `null` hasta que carga (o si no se pudo: ver [loadFailed]).
  final PracticePortfolio? portfolio;
  final List<PracticeOrder> orders;
  final bool loaded;
  final bool loadFailed;

  /// Conectando o desconectando.
  final bool busy;

  /// Código del último error de conexión (ver `PracticeMessages`).
  final String? error;

  bool get isConnected => status == PracticeConnectionStatus.connected;

  PracticeState copyWith({
    PracticeConnectionStatus? status,
    PracticePortfolio? portfolio,
    List<PracticeOrder>? orders,
    bool? loaded,
    bool? loadFailed,
    bool? busy,
    String? error,
    bool clearError = false,
  }) => PracticeState(
    status: status ?? this.status,
    portfolio: portfolio ?? this.portfolio,
    orders: orders ?? this.orders,
    loaded: loaded ?? this.loaded,
    loadFailed: loadFailed ?? this.loadFailed,
    busy: busy ?? this.busy,
    error: clearError ? null : (error ?? this.error),
  );
}

class PracticeNotifier extends StateNotifier<PracticeState> {
  PracticeNotifier({
    required PracticeRepository repository,
    required EtoroAuthLauncher launcher,
  }) : _repository = repository,
       _launcher = launcher,
       super(const PracticeState());

  final PracticeRepository _repository;
  final EtoroAuthLauncher _launcher;

  Future<void> load() async {
    try {
      final status = await _repository.loadConnection();
      if (!mounted) return;
      if (status != PracticeConnectionStatus.connected) {
        state = PracticeState(status: status, loaded: true, error: state.error);
        return;
      }
      state = state.copyWith(status: status);
      final (portfolio, orders) =
          await (_repository.portfolio(), _repository.recentOrders()).wait;
      if (!mounted) return;
      state = state.copyWith(
        portfolio: portfolio,
        orders: orders,
        loaded: true,
        loadFailed: false,
      );
    } catch (_) {
      // ¿Hay que reconectar? Lo dejó escrito el servidor.
      final status = await _repository.loadConnection().catchError(
        (_) => state.status,
      );
      if (!mounted) return;
      state = state.copyWith(status: status, loaded: true, loadFailed: true);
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
        state = const PracticeState(busy: true);
        await load();
      } else if (status != 'cancelled') {
        state = state.copyWith(error: reason ?? 'failed');
      }
    } on PracticeException catch (e) {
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
      if (mounted) state = const PracticeState(loaded: true);
    } on PracticeException catch (e) {
      if (mounted) state = state.copyWith(busy: false, error: e.type);
    }
  }
}

final practiceProvider = StateNotifierProvider<PracticeNotifier, PracticeState>(
  (ref) {
    ref.watch(practiceUserIdProvider);
    return PracticeNotifier(
      repository: ref.watch(practiceRepositoryProvider),
      launcher: ref.watch(etoroAuthLauncherProvider),
    );
  },
);
