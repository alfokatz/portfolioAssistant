import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/use_cases/get_current_price_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_price_on_date_use_case.dart';
import 'package:portfolio_assistant/presentation/flows/position/providers/add_position_provider.dart';
import 'package:portfolio_assistant/presentation/flows/position/states/add_position_state.dart';

import '../../../helpers/fake_fx_rates.dart';

class _Quotes implements QuoteRepository {
  var current = 717.23;

  @override
  Future<Either<HttpError, double>> getCurrentPrice(String t) async =>
      Right(current);
  @override
  Future<Either<HttpError, List<PriceCandle>>> getHistoricalDaily(
    String t,
  ) async => Right([PriceCandle(date: DateTime(2024, 3, 22), close: 479.18)]);
  @override
  Future<List<PriceCandle>> getIntradayCandles(String t) async => [];
}

AddPositionProvider _provider(
  _Quotes quotes, {
  AddPositionArgs args = const AddPositionArgs(),
}) => AddPositionProvider(
  args: args,
  getPriceOnDateUseCase: GetPriceOnDateUseCase(quoteRepository: quotes),
  getCurrentPriceUseCase: GetCurrentPriceUseCase(quoteRepository: quotes),
  fx: FakeFxRates(),
);

void main() {
  test('with today\'s date, the purchase price is the current one', () async {
    final p = _provider(_Quotes())..setTickerText('VOO');
    await p.fetchCurrentPrice();
    expect(p.state.priceText, '717.23');
  });

  test('changing the ticker updates the autofilled price', () async {
    final quotes = _Quotes();
    final p = _provider(quotes)..setTickerText('VOO');
    await p.fetchCurrentPrice();
    quotes.current = 250.5;
    p.setTickerText('AAPL');
    await p.fetchCurrentPrice();
    expect(p.state.priceText, '250.50');
  });

  test('a price typed by the user is never overwritten', () async {
    final p = _provider(_Quotes())..setTickerText('VOO');
    p.setPriceText('700');
    await p.fetchCurrentPrice();
    expect(p.state.priceText, '700');
  });

  test('with another date, the price is that day\'s close', () async {
    final p = _provider(_Quotes())..setTickerText('VOO');
    await p.setPurchaseDate(DateTime(2024, 3, 22));
    expect(p.state.priceText, '479.18');
  });

  test('a prefilled price (from Porty) is kept', () async {
    final p = _provider(
      _Quotes(),
      args: const AddPositionArgs(prefilledTicker: 'VOO', prefilledPrice: 600),
    );
    await p.fetchCurrentPrice();
    expect(p.state.priceText, '600.0');
  });

  group('bought in another currency', () {
    test(
      'the price is filled and typed in pesos and saved in dollars',
      () async {
        final p = _provider(_Quotes()..current = 7)..setTickerText('GGAL.BA');
        await p.fetchCurrentPrice();
        expect(p.state.entry.code, 'ARS');
        expect(p.state.priceText, '7000.00');
        p.setPriceText('5000');
        p.setQuantityText('100000');
        p.setMode(BuyInputMode.usd);
        expect(p.purchasePrice(), 5);
        expect(p.shares(), 20);
      },
    );

    test('it uses the rate of the purchase date', () async {
      final p = _provider(_Quotes())..setTickerText('GGAL.BA');
      await p.setPurchaseDate(DateTime(2024, 3, 22));
      expect(p.state.priceText, '239590.00'); // 479,18 × 500
      expect(p.purchasePrice(), closeTo(479.18, 1e-9));
    });

    test('switching to dollars converts what was typed', () async {
      final p = _provider(_Quotes())..setTickerText('GGAL.BA');
      await p.fetchCurrentPrice();
      p.setPriceText('500');
      p.setPriceInNative(false);
      expect(p.state.priceText, '0.5000');
      expect(p.purchasePrice(), 0.5);
    });

    test('an amount in money switches currency with the price', () async {
      final p = _provider(_Quotes())..setTickerText('GGAL.BA');
      await p.fetchCurrentPrice();
      p.setMode(BuyInputMode.usd);
      p.setPriceText('5000');
      p.setQuantityText('100000');
      p.setPriceInNative(false);
      expect(p.state.quantityText, '100.00');
      expect(p.shares(), 20);
    });

    test('without a rate it says so and only takes dollars', () async {
      final p = AddPositionProvider(
        args: const AddPositionArgs(),
        getPriceOnDateUseCase: GetPriceOnDateUseCase(
          quoteRepository: _Quotes(),
        ),
        getCurrentPriceUseCase: GetCurrentPriceUseCase(
          quoteRepository: _Quotes(),
        ),
        fx: FakeFxRates(now: const {}, past: const {}),
      )..setTickerText('GGAL.BA');
      await p.fetchCurrentPrice();
      expect(p.state.entry.lacksRate, isTrue);
      expect(p.state.entry.code, 'USD');
    });

    test('back to a US ticker, only dollars', () async {
      final p = _provider(_Quotes())..setTickerText('GGAL.BA');
      await p.fetchCurrentPrice();
      p.setTickerText('AAPL');
      await p.fetchCurrentPrice();
      expect(p.state.entry.hasChoice, isFalse);
      expect(p.state.priceText, '717.23');
    });
  });

  test('el decimal vale con coma o con punto, en acciones y en USD', () {
    for (final typed in ['2,5', '2.5']) {
      final p =
          _provider(_Quotes())
            ..setTickerText('VOO')
            ..setPriceText('100,50')
            ..setQuantityText(typed);
      expect(p.purchasePrice(), 100.5);
      expect(p.shares(), 2.5, reason: typed);
      p.setMode(BuyInputMode.usd);
      expect(p.shares(), closeTo(2.5 / 100.5, 1e-9), reason: typed);
    }
  });

  test('vacío, cero, negativo o texto no son un número', () {
    for (final typed in ['', ',', '0', '0,0', '-2', 'abc']) {
      final p =
          _provider(_Quotes())
            ..setPriceText('100')
            ..setQuantityText(typed);
      expect(p.shares(), isNull, reason: typed);
    }
  });
}
