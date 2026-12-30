import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:portfolio_assistant/config/env/app_env.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/data_sources/quote_remote_data_source.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/repositories/fx_rates.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/domain/utils/price_on_date.dart';
import 'package:portfolio_assistant/domain/utils/usd_conversion.dart';
import 'package:portfolio_assistant/domain/utils/quote_currency.dart';
import 'package:yahoo_finance_data_reader/yahoo_finance_data_reader.dart';

class _CachedQuote {
  final double price;
  final DateTime fetchedAt;

  _CachedQuote({required this.price, required this.fetchedAt});
}

/// Precios de Yahoo, SIEMPRE en dólares: lo que cotiza en otra moneda se
/// convierte acá, en la puerta, con el tipo de cambio de cada día
/// ([UsdConversion]). Así el total, los pesos, el gráfico, el informe y el
/// chat suman la misma moneda sin saber de monedas. Sin tipo de cambio no hay
/// precio: mejor "sin cotización" que pesos contados como dólares.
///
/// Los índices (`^GSPC`) y los tipos de cambio (`EUR=X`) van tal cual.
class YahooQuoteRemoteDataSource 
    implements QuoteRemoteDataSource, FxRates, StockSplits {
  final YahooFinanceDailyReader _reader;
  final Dio _dio;
  final Map<String, _CachedQuote> _priceCache = {};
  final Map<String, List<PriceCandle>> _historyCache = {};
  final Duration _cacheTtl;

  YahooQuoteRemoteDataSource({
    YahooFinanceDailyReader? reader,
    Duration? cacheTtl,
    Dio? dio,
  }) : _reader = reader ?? YahooFinanceDailyReader(),
       _dio = dio ?? _createIntradayDio(),
       _cacheTtl = cacheTtl ?? Duration(minutes: AppEnv.yahooCacheTtlMinutes);

  String _symbol(String ticker) =>
      PortfolioCalculator.toYahooFinanceSymbol(ticker);

  bool _isFresh(DateTime fetchedAt) =>
      DateTime.now().difference(fetchedAt) < _cacheTtl;

  @override
  Future<double> getCurrentPrice(String ticker) async {
    final symbol = _symbol(ticker);
    final cached = _priceCache[symbol];
    if (cached != null && _isFresh(cached.fetchedAt)) {
      return cached.price;
    }

    final candles = await getHistoricalDaily(symbol);
    if (candles.isEmpty) {
      throw Exception('No price data for $symbol');
    }
    final price = candles.last.close;
    _priceCache[symbol] = _CachedQuote(price: price, fetchedAt: DateTime.now());
    return price;
  }

  @override
  Future<List<PriceCandle>> getHistoricalDaily(String ticker) async {
    final symbol = _symbol(ticker);
    final cached = _historyCache[symbol];
    if (cached != null && cached.isNotEmpty) {
      final firstCheck = _priceCache[symbol];
      if (firstCheck != null && _isFresh(firstCheck.fetchedAt)) {
        return cached;
      }
    }

    // La Home pide el total, el gráfico y la comparación con el S&P a la
    // vez: el mismo ticker en vuelo se baja una sola vez.
    final pending = _historyInFlight[symbol];
    if (pending != null) return pending;
    final request = _fetchHistory(symbol);
    _historyInFlight[symbol] = request;
    try {
      return await request;
    } finally {
      _historyInFlight.remove(symbol);
    }
  }

  final Map<String, Future<List<PriceCandle>>> _historyInFlight = {};

  /// Moneda (como la escribe Yahoo) de cada símbolo ya bajado.
  final Map<String, String> _currencies = {};

  Future<List<PriceCandle>> _fetchHistory(String symbol) async {
    final candles = await _usdHistory(symbol);
    _historyCache[symbol] = candles;
    if (candles.isNotEmpty) {
      _priceCache[symbol] = _CachedQuote(
        price: candles.last.close,
        fetchedAt: DateTime.now(),
      );
    }
    return candles;
  }

  Future<List<PriceCandle>> _usdHistory(String symbol) async {
    if (symbol == UsdConversion.mepSymbol) return _mepHistory();
    final candles = await _nativeHistory(symbol);
    if (UsdConversion.isNotMoney(symbol)) return candles;
    final money = _moneyOf(symbol);
    if (money.currency == 'USD') return candles;
    return UsdConversion.toUsd(
      candles,
      await _rates(money.currency),
      divisor: money.divisor,
    );
  }

  /// La moneda que informó Yahoo. Si no la informó, solo se supone dólar
  /// cuando el ticker es de EE. UU.
  ({String currency, double divisor}) _moneyOf(String symbol) {
    final reported = _currencies[symbol];
    if (reported != null) return UsdConversion.major(reported);
    if (QuoteCurrency.isUsd(symbol)) return (currency: 'USD', divisor: 1);
    throw Exception('Unknown currency for $symbol');
  }

  /// Unidades de [currency] por dólar, por día. Usa la misma caché que los
  /// precios.
  Future<List<PriceCandle>> _rates(String currency) async {
    final rates = await getHistoricalDaily(UsdConversion.rateSymbol(currency));
    if (rates.isEmpty) throw Exception('No exchange rate for $currency');
    return rates;
  }

  Future<List<PriceCandle>> _mepHistory() async {
    Future<List<PriceCandle>> leg(String symbol) async {
      try {
        return await _nativeHistory(symbol);
      } catch (_) {
        // Con que esté uno de los pares alcanza.
        return const [];
      }
    }

    final official = leg(UsdConversion.officialArsSymbol);
    final pairs = await Future.wait([
      for (final (pesos, dollars) in UsdConversion.mepPairs)
        () async {
          final legs = await Future.wait([leg(pesos), leg(dollars)]);
          return (legs[0], legs[1]);
        }(),
    ]);
    return UsdConversion.mep(pairs, await official);
  }

  /// Splits de cada símbolo ya bajado (vienen con las velas).
  final Map<String, List<StockSplit>> _splits = {};

  @override
  Future<List<StockSplit>> splitsOf(String ticker) async {
    final symbol = _symbol(ticker);
    try {
      if (!_splits.containsKey(symbol)) await getHistoricalDaily(symbol);
    } catch (_) {
      // Sin datos no hay splits que contar.
    }
    return _splits[symbol] ?? const [];
  }

  /// `events.splits` de la respuesta de Yahoo. Lo que no se entiende se
  /// ignora.
  @visibleForTesting
  static List<StockSplit> parseSplits(Map<String, dynamic> json) {
    final events = json['events'];
    final splits = events is Map ? events['splits'] : null;
    if (splits is! Map) return const [];
    return [
      for (final s in splits.values)
        if (s case {
          'date': final num date,
          'numerator': final num up,
          'denominator': final num down,
        } when up > 0 && down > 0)
          StockSplit(
            date: DateTime.fromMillisecondsSinceEpoch(
              date.toInt() * 1000,
              isUtc: true,
            ),
            ratio: up / down,
          ),
    ];
  }

  /// Velas en la moneda en la que cotiza.
  Future<List<PriceCandle>> _nativeHistory(String symbol) async {
    final json = await _reader.getDailyData(symbol);
    final meta = json['meta'];
    final currency = meta is Map ? meta['currency'] : null;
    if (currency is String && currency.trim().isNotEmpty) {
      _currencies[symbol] = currency.trim();
    }
    _splits[symbol] = parseSplits(json);
    return YahooFinanceResponse.fromJson(json).candlesData
        .map((c) => PriceCandle(date: c.date, close: c.close))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  @override
  Future<String?> currencyOf(String ticker) async {
    final symbol = _symbol(ticker);
    if (UsdConversion.isNotMoney(symbol)) return null;
    // Sin sufijo de bolsa es de EE. UU.: no hace falta preguntar.
    if (QuoteCurrency.isUsd(symbol)) return 'USD';
    try {
      if (!_currencies.containsKey(symbol)) await getHistoricalDaily(symbol);
      return _moneyOf(symbol).currency;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<double?> unitsPerUsd(String currency, {DateTime? on}) async {
    if (currency.trim().toUpperCase() == 'USD') return 1;
    try {
      final rates = await _rates(currency.trim());
      final rate = UsdConversion.rateOn(rates, on ?? DateTime.now());
      return rate != null && rate > 0 ? rate : null;
    } catch (_) {
      return null;
    }
  }

  static const _intradayChartUrl =
      'https://query1.finance.yahoo.com/v8/finance/chart';

  static Dio _createIntradayDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
        // Sin User-Agent de navegador Yahoo responde 429.
        headers: {'User-Agent': 'Mozilla/5.0'},
      ),
    );
  }

  /// OJO: depende de un endpoint NO oficial ni documentado de Yahoo (el que
  /// usa su propio sitio para los gráficos) — el paquete
  /// `yahoo_finance_data_reader` solo trae velas diarias. Por eso tiene su
  /// propio manejo de errores, separado del resto de este data source:
  /// cualquier cosa inesperada (error HTTP, timeout, o un JSON con otra
  /// forma) se trata como "sin datos" y devuelve `[]` en vez de tirar, así
  /// el gráfico cae al mismo fallback que un ticker sin histórico.
  @override
  Future<List<PriceCandle>> getIntradayCandles(String ticker) async {
    final symbol = _symbol(ticker);
    if (symbol == UsdConversion.mepSymbol) return const [];
    try {
      final response = await _dio.get<dynamic>(
        '$_intradayChartUrl/$symbol',
        queryParameters: {'range': '1d', 'interval': '5m'},
      );
      final candles = parseIntradayChart(response.data);
      if (candles.isEmpty || UsdConversion.isNotMoney(symbol)) return candles;
      final reported = parseChartCurrency(response.data);
      if (reported != null) _currencies[symbol] = reported;
      final money = _moneyOf(symbol);
      if (money.currency == 'USD') return candles;
      return UsdConversion.toUsd(
        candles,
        await _rates(money.currency),
        divisor: money.divisor,
      );
    } catch (e) {
      debugPrint('Yahoo intraday failed for $ticker: $e');
      return const [];
    }
  }

  /// `chart.result[0].meta.currency`, o `null` si no viene.
  @visibleForTesting
  static String? parseChartCurrency(Object? body) {
    try {
      final result = ((body as Map)['chart'] as Map)['result'] as List;
      final currency = ((result.first as Map)['meta'] as Map)['currency'];
      return currency is String && currency.trim().isNotEmpty
          ? currency.trim()
          : null;
    } catch (_) {
      return null;
    }
  }

  /// Parsea `chart.result[0]` (`timestamp[]` en segundos UTC +
  /// `indicators.quote[0].close[]`, con `null` en los intervalos sin
  /// operaciones). Cualquier forma distinta a la esperada devuelve `[]`.
  @visibleForTesting
  static List<PriceCandle> parseIntradayChart(Object? body) {
    try {
      final result = ((body as Map)['chart'] as Map)['result'] as List;
      final first = result.first as Map;
      final timestamps = first['timestamp'] as List;
      final closes =
          (((first['indicators'] as Map)['quote'] as List).first
                  as Map)['close']
              as List;
      final count =
          timestamps.length < closes.length ? timestamps.length : closes.length;
      final candles = <PriceCandle>[];
      for (var i = 0; i < count; i++) {
        final ts = timestamps[i];
        final close = closes[i];
        if (ts is! num || close is! num) continue;
        candles.add(
          PriceCandle(
            date:
                DateTime.fromMillisecondsSinceEpoch(
                  ts.toInt() * 1000,
                  isUtc: true,
                ).toLocal(),
            close: close.toDouble(),
          ),
        );
      }
      return candles;
    } catch (_) {
      return const [];
    }
  }
}

final quoteRemoteDataSourceProvider = Provider<QuoteRemoteDataSource>(
  (ref) => YahooQuoteRemoteDataSource(),
);

/// La misma fuente (y caché) que los precios.
final fxRatesProvider = Provider<FxRates>((ref) {
  final source = ref.watch(quoteRemoteDataSourceProvider);
  return source is FxRates ? source as FxRates : const NoFxRates();
});

/// Los splits, de la misma respuesta que los precios.
final stockSplitsProvider = Provider<StockSplits?>((ref) {
  final source = ref.watch(quoteRemoteDataSourceProvider);
  return source is StockSplits ? source as StockSplits : null;
});
