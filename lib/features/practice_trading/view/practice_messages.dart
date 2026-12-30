import 'package:easy_localization/easy_localization.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';

/// Los códigos de `practice-trade` en lenguaje simple (nunca el crudo).
abstract final class PracticeMessages {
  /// Los topes del servidor (`tradeConfig` en practice-trade/orders.ts): acá
  /// solo para avisar antes; el que decide es él.
  static const minAmountUsd = 10.0;
  static const maxAmountUsd = 1000.0;

  static String error(String type) =>
      switch (type) {
        'network' => 'practice_error_network',
        'practice_not_connected' => 'practice_error_not_connected',
        'practice_reconnect_required' => 'practice_error_reconnect',
        'practice_not_configured' ||
        'practice_disabled' => 'practice_error_not_available',
        'order_in_flight' => 'practice_error_in_flight',
        'order_expired' || 'price_moved' => 'practice_error_expired',
        'instrument_not_allowed' => 'practice_error_not_allowed',
        'ticker_not_found' ||
        'ticker_ambiguous' => 'practice_error_ticker_not_found',
        'position_not_found' => 'practice_error_position_not_found',
        'market_closed' => 'practice_error_market_closed',
        'amount_out_of_range' => 'practice_error_amount',
        'insufficient_cash' => 'practice_error_cash',
        'daily_limit' => 'practice_error_daily_limit',
        'quote_unavailable' => 'practice_error_quote',
        'rate_limited' ||
        'practice_rate_limited' => 'practice_error_rate_limited',
        'practice_unavailable' => 'practice_error_etoro_down',
        // Vinculación.
        'missing_scope' || 'unexpected_scope' => 'practice_error_scope',
        'expired' || 'practice_link_expired' => 'etoro_error_expired',
        _ => 'practice_error_generic',
      }.tr();

  /// Solo tiene sentido volver a pedir el precio si algo puede haber
  /// cambiado.
  static bool canRetry(String type) => switch (type) {
    'network' ||
    'order_in_flight' ||
    'quote_unavailable' ||
    'rate_limited' ||
    'practice_rate_limited' ||
    'practice_unavailable' ||
    'practice_failed' => true,
    _ => false,
  };

  static String rejected(String? reason) =>
      switch (reason) {
        'forbidden' || 'not_authorized' => 'practice_rejected_permission',
        'rate_limited' => 'practice_rejected_rate_limited',
        'cancelled_by_broker' => 'practice_rejected_cancelled',
        _ => 'practice_rejected_generic',
      }.tr();

  static String status(PracticeOrderStatus status) =>
      switch (status) {
        PracticeOrderStatus.filled => 'practice_status_filled',
        PracticeOrderStatus.rejected => 'practice_status_rejected',
        PracticeOrderStatus.unresolved => 'practice_status_unresolved',
        PracticeOrderStatus.cancelled => 'practice_status_cancelled',
        PracticeOrderStatus.expired => 'practice_status_expired',
        _ => 'practice_status_in_flight',
      }.tr();
}
