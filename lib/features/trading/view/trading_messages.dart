import 'package:easy_localization/easy_localization.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';

/// Los códigos de `trading` en lenguaje simple (nunca el crudo).
abstract final class TradingMessages {
  /// Los topes del servidor (`tradeConfig` en trading/orders.ts): acá
  /// solo para avisar antes; el que decide es él.
  static const minAmountUsd = 10.0;
  static const maxAmountUsd = 1000.0;

  /// El texto [key], o su versión de dinero virtual (`<key>_demo`).
  static String account(
    String key, {
    required bool demo,
    Map<String, String>? args,
  }) => (demo ? '${key}_demo' : key).tr(namedArgs: args);

  static String error(String type) =>
      switch (type) {
        'network' => 'trading_error_network',
        'trading_not_connected' => 'trading_error_not_connected',
        'trading_reconnect_required' => 'trading_error_reconnect',
        'trading_not_configured' ||
        'trading_disabled' => 'trading_error_not_available',
        'order_in_flight' => 'trading_error_in_flight',
        'order_expired' || 'price_moved' => 'trading_error_expired',
        'instrument_not_allowed' => 'trading_error_not_allowed',
        'ticker_not_found' ||
        'ticker_ambiguous' => 'trading_error_ticker_not_found',
        'position_not_found' => 'trading_error_position_not_found',
        'market_closed' => 'trading_error_market_closed',
        'amount_out_of_range' => 'trading_error_amount',
        'insufficient_cash' => 'trading_error_cash',
        'daily_limit' => 'trading_error_daily_limit',
        'quote_unavailable' => 'trading_error_quote',
        'rate_limited' ||
        'trading_rate_limited' => 'trading_error_rate_limited',
        'trading_unavailable' => 'trading_error_etoro_down',
        // Vinculación.
        'lock_required' => 'trading_error_lock_required',
        'missing_scope' || 'unexpected_scope' => 'trading_error_scope',
        'expired' || 'trading_link_expired' => 'etoro_error_expired',
        _ => 'trading_error_generic',
      }.tr();

  /// Solo tiene sentido volver a pedir el precio si algo puede haber
  /// cambiado.
  static bool canRetry(String type) => switch (type) {
    'network' ||
    'order_in_flight' ||
    'quote_unavailable' ||
    'rate_limited' ||
    'trading_rate_limited' ||
    'trading_unavailable' ||
    'trading_failed' => true,
    _ => false,
  };

  /// Se arregla conectando la cuenta.
  static bool needsConnection(String? type) =>
      type == 'trading_not_connected' || type == 'trading_reconnect_required';

  static String rejected(String? reason) =>
      switch (reason) {
        'forbidden' || 'not_authorized' => 'trading_rejected_permission',
        'rate_limited' => 'trading_rejected_rate_limited',
        'cancelled_by_broker' => 'trading_rejected_cancelled',
        _ => 'trading_rejected_generic',
      }.tr();

  static String status(TradingOrderStatus status) =>
      switch (status) {
        TradingOrderStatus.filled => 'trading_status_filled',
        TradingOrderStatus.rejected => 'trading_status_rejected',
        TradingOrderStatus.unresolved => 'trading_status_unresolved',
        TradingOrderStatus.cancelled => 'trading_status_cancelled',
        TradingOrderStatus.expired => 'trading_status_expired',
        _ => 'trading_status_in_flight',
      }.tr();
}
