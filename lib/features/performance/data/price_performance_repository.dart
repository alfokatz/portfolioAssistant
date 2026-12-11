import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/repositories/closed_position_repository.dart';
import 'package:portfolio_assistant/domain/repositories/position_repository.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/performance/domain/quote_currency.dart';
import 'package:portfolio_assistant/infraestructure/repositories/closed_position_repository_impl.dart';
import 'package:portfolio_assistant/infraestructure/repositories/position_repository_impl.dart';
import 'package:portfolio_assistant/infraestructure/repositories/quote_repository_impl.dart';

/// No se pudieron leer las posiciones: no hay nada que calcular.
class PricePerformanceUnavailable implements Exception {
  const PricePerformanceUnavailable();
}

/// Junta posiciones, vendidas, precios y la serie del S&P 500 para
/// [PricePerformanceBuilder]. No guarda nada.
class PricePerformanceRepository {
  PricePerformanceRepository({
    required PositionRepository positions,
    required ClosedPositionRepository closed,
    required QuoteRepository quotes,
    DateTime Function()? clock,
    this.sp500Ticker = '^GSPC',
  }) : _positions = positions,
       _closed = closed,
       _quotes = quotes,
       _clock = clock ?? DateTime.now;

  final PositionRepository _positions;
  final ClosedPositionRepository _closed;
  final QuoteRepository _quotes;
  final DateTime Function() _clock;

  /// Índice de precios (sin dividendos): la misma base que la cartera.
  final String sp500Ticker;

  /// [annualAllowed]: `SubscriptionPolicy.allows(tier, PlanFeature.benchmark)`.
  /// Sin plan, la serie del S&P ni se pide.
  ///
  /// Los tickers que no cotizan en dólares ([QuoteCurrency]) quedan fuera
  /// de los totales y se nombran aparte (S3 de la spec).
  Future<PricePerformance> load({required bool annualAllowed}) async {
    final positionsResult = await _positions.getPositions();
    if (positionsResult.isLeft()) throw const PricePerformanceUnavailable();
    final closedResult = await _closed.getClosedPositions();
    final closed = closedResult.fold(
      (_) => const <ClosedLot>[],
      (list) => [for (final c in list) ClosedLot.fromClosedPosition(c)],
    );

    final positions = positionsResult.getOrElse(() => const []);
    final tickers = {for (final p in positions) p.ticker.toUpperCase()};
    final prices = <String, double>{};
    await Future.wait([
      for (final t in tickers)
        () async {
          final r = await _quotes.getCurrentPrice(t);
          r.fold((_) {}, (price) {
            if (price > 0) prices[t] = price;
          });
        }(),
    ]);

    return PricePerformanceBuilder.build(
      PricePerformanceInputs(
        lots: positions,
        priceUsd: prices,
        nonUsdTickers: QuoteCurrency.nonUsd([
          ...tickers,
          for (final c in closed) c.ticker,
        ]),
        closed: closed,
        annualAllowed: annualAllowed,
        sp500Loader: _loadSp500,
        now: _clock(),
      ),
    );
  }

  Future<List<PriceCandle>?> _loadSp500() async {
    final r = await _quotes.getHistoricalDaily(sp500Ticker);
    return r.fold((_) => null, (candles) => candles);
  }
}

final pricePerformanceRepositoryProvider = Provider<PricePerformanceRepository>(
  (ref) => PricePerformanceRepository(
    positions: ref.watch(positionRepositoryProvider),
    closed: ref.watch(closedPositionRepositoryProvider),
    quotes: ref.watch(quoteRepositoryProvider),
  ),
);
