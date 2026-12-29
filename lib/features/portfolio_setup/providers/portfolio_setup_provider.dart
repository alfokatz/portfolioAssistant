import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/binance/domain/binance_connection.dart';
import 'package:portfolio_assistant/features/binance/providers/binance_provider.dart';
import 'package:portfolio_assistant/features/etoro/providers/etoro_connection_provider.dart';
import 'package:portfolio_assistant/features/portfolio_setup/domain/portfolio_way.dart';
import 'package:portfolio_assistant/features/snaptrade/domain/snaptrade_connection.dart';
import 'package:portfolio_assistant/features/snaptrade/providers/snaptrade_provider.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// La forma que eligió para traer la cartera y todavía no terminó (por
/// usuario, en el teléfono): la Home le ofrece seguir por ahí. Se olvida
/// apenas la cartera tiene algo.
class PortfolioSetupNotifier extends StateNotifier<PortfolioWay?> {
  PortfolioSetupNotifier(this._prefs, String? userId)
    : _key = 'portfolio_setup_way${userId == null ? '' : ':$userId'}',
      super(null) {
    try {
      state = PortfolioWay.tryParse(_prefs?.getString(_key));
    } catch (_) {}
  }

  final SharedPreferences? _prefs;
  final String _key;

  Future<void> choose(PortfolioWay way) async {
    state = way;
    try {
      await _prefs?.setString(_key, way.name);
    } catch (_) {}
  }

  Future<void> clear() async {
    if (state == null) return;
    state = null;
    try {
      await _prefs?.remove(_key);
    } catch (_) {}
  }
}

final portfolioSetupProvider =
    StateNotifierProvider<PortfolioSetupNotifier, PortfolioWay?>((ref) {
      SharedPreferences? prefs;
      String? userId;
      try {
        prefs = ref.watch(sharedPreferencesProvider);
      } catch (_) {
        // Sin preferencias (tests de otras pantallas): en memoria.
      }
      try {
        userId = ref.read(supabaseClientProvider).auth.currentUser?.id;
      } catch (_) {}
      final notifier = PortfolioSetupNotifier(prefs, userId);
      ref.listen<int>(portfolioSetupCountProvider, (_, count) {
        if (count > 0) notifier.clear();
      });
      return notifier;
    });

/// Cuántas posiciones tiene la cartera ahora.
final portfolioSetupCountProvider = Provider<int>(
  (ref) =>
      ref.watch(homeProvider.select((s) => s.summary?.valuations.length ?? 0)),
);

/// La Home es la guía para traer la cartera: cargó bien, no tiene nada (ni
/// ventas) y no hay un bróker conectado que la vaya a llenar.
final portfolioSetupNeededProvider = Provider<bool>((ref) {
  final empty = ref.watch(
    homeProvider.select(
      (s) =>
          s.summary != null &&
          s.summary!.valuations.isEmpty &&
          s.closedPositionsCount == 0 &&
          s.quoteError == null,
    ),
  );
  if (!empty) return false;
  final etoro = ref.watch(
    etoroConnectionProvider.select(
      (s) =>
          s.connection.isConnected ||
          s.connection.needsReconnect ||
          s.isSyncing ||
          s.activity == EtoroActivity.connecting,
    ),
  );
  if (etoro) return false;
  final binance = ref.watch(
    binanceProvider.select(
      (s) =>
          s.connection.status == BinanceStatus.connected ||
          s.connection.status == BinanceStatus.reconnectRequired,
    ),
  );
  if (binance) return false;
  return !ref.watch(
    snaptradeProvider.select(
      (s) =>
          s.connection.status == SnaptradeStatus.connected ||
          s.connection.status == SnaptradeStatus.reconnectRequired,
    ),
  );
});
