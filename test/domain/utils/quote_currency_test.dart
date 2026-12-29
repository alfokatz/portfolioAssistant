import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/utils/quote_currency.dart';

void main() {
  test('US tickers, share classes and dollar crypto pairs are USD', () {
    for (final t in [
      'AAPL',
      'spy',
      'BRK-B',
      'BRK.B',
      'BF-A',
      'BTC-USD',
      'ETH-USDT',
      'SOL-USDC',
    ]) {
      expect(QuoteCurrency.isUsd(t), isTrue, reason: t);
    }
  });

  test('other markets, other-currency pairs, FX and indexes are not USD', () {
    for (final t in [
      'GGAL.BA',
      'SHOP.TO',
      'VOD.L',
      '7203.T',
      'BTC-EUR',
      'EURUSD=X',
      '^GSPC',
      '',
    ]) {
      expect(QuoteCurrency.isUsd(t), isFalse, reason: t);
    }
  });
}
