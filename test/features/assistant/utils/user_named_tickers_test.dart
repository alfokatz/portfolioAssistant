// El ticker de "¿y si sumo X?" tiene que haberlo escrito el usuario (O3.1).
// Correr: flutter test test/features/assistant/utils/user_named_tickers_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/utils/user_named_tickers.dart';

void main() {
  bool named(
    String ticker,
    List<String> texts, [
    List<SymbolSearch> searches = const [],
  ]) => UserNamedTickers.isNamed(ticker, texts, searches);

  group('UserNamedTickers', () {
    test('literal, sin importar mayúsculas, palabra completa', () {
      expect(named('VOO', ['¿y si sumo 500 de voo?']), isTrue);
      expect(named('VOO', ['¿y si sumo \$VOO?']), isTrue);
      expect(named('VOO', ['VOOX es otra cosa']), isFalse);
      expect(named('BRK.B', ['sumo BRK-B']), isTrue);
    });

    test('"ese", "el primero" o lo que nombró Porty no cuentan', () {
      expect(named('SPY', ['simulá con ese', 'el primero']), isFalse);
      expect(named('SPY', ['qué es un ETF']), isFalse);
    });

    test('los tickers de 1-2 letras solo en mayúsculas', () {
      expect(named('A', ['sumo 500 a mi cartera']), isFalse);
      expect(named('V', ['sumo V']), isTrue);
      expect(named('GE', ['qué onda ge']), isFalse);
    });

    test('un search_symbol cuya consulta escribió el usuario vale', () {
      const apple = SymbolSearch(query: 'Apple', ticker: 'AAPL');
      expect(named('AAPL', ['¿y si sumo apple?'], [apple]), isTrue);
      // La consulta la escribió el modelo, no el usuario.
      expect(
        named('AAPL', ['¿y si sumo algo de tecnología?'], [apple]),
        isFalse,
      );
    });

    test('of() devuelve solo los candidatos nombrados', () {
      expect(
        UserNamedTickers.of(
          ['sumo VOO y QQQ'],
          const [],
          candidates: ['VOO', 'QQQ', 'SPY'],
        ),
        {'VOO', 'QQQ'},
      );
    });
  });
}
