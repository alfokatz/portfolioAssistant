import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/closed_position.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/repositories/closed_position_repository.dart';
import 'package:portfolio_assistant/domain/repositories/position_repository.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/use_cases/add_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/close_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_current_price_use_case.dart';
import 'package:portfolio_assistant/domain/utils/price_on_date.dart';
import 'package:portfolio_assistant/features/statement_import/data/first_import_repository.dart';
import 'package:portfolio_assistant/features/statement_import/data/statement_import_client.dart';
import 'package:portfolio_assistant/features/statement_import/domain/holding_change.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_pricing.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_question.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_row.dart';
import 'package:portfolio_assistant/features/statement_import/providers/statement_import_provider.dart';
import 'package:portfolio_assistant/shared/utils/user_number.dart';

import '../../helpers/fake_fx_rates.dart';

class _FakeClient implements StatementImportClient {
  _FakeClient(this.respond);

  final Future<StatementReadResult> Function() respond;
  int calls = 0;

  @override
  Future<StatementReadResult> read({
    required String filename,
    required Uint8List bytes,
  }) {
    calls++;
    return respond();
  }

  final notes = <String>[];

  @override
  Future<StatementReadResult> readNote(String note) {
    notes.add(note);
    return respond();
  }
}

/// El cupo de la primera importación completa, en memoria.
class _FakeFirstImport implements FirstImportStore {
  _FakeFirstImport({this.available = true, this.offline = false});

  bool available;

  /// Sin red: todo lanza `FirstImportUnavailable`.
  bool offline;
  final claims = <({String importId, String origin, int positions})>[];
  int statusCalls = 0;

  @override
  Future<bool> isAvailable() async {
    statusCalls++;
    if (offline) throw const FirstImportUnavailable();
    return available;
  }

  @override
  Future<FirstImportClaim> claim({
    required String importId,
    required String origin,
    required int positions,
  }) async {
    if (offline) throw const FirstImportUnavailable();
    claims.add((importId: importId, origin: origin, positions: positions));
    return available ? FirstImportClaim.granted : FirstImportClaim.alreadyUsed;
  }
}

class _FakeQuotes implements QuoteRepository {
  _FakeQuotes(this.prices);

  final Map<String, double> prices;

  @override
  Future<Either<HttpError, double>> getCurrentPrice(String ticker) async {
    final p = prices[ticker];
    return p == null
        ? Left(HttpError(code: 'x', message: 'no quote'))
        : Right(p);
  }

  @override
  Future<Either<HttpError, List<PriceCandle>>> getHistoricalDaily(
    String ticker,
  ) async => const Right([]);

  @override
  Future<List<PriceCandle>> getIntradayCandles(String ticker) async => const [];
}

class _FakePositions implements PositionRepository {
  final added = <String>[];
  final addedParams = <AddPositionParams>[];
  Set<String> failing = {};

  @override
  Future<Either<HttpError, Position>> addPosition({
    required String ticker,
    required double quantity,
    required double purchasePrice,
    required DateTime purchaseDate,
  }) async {
    if (failing.contains(ticker)) {
      return Left(HttpError(code: 'x', message: 'fail'));
    }
    added.add(ticker);
    addedParams.add(
      AddPositionParams(
        ticker: ticker,
        quantity: quantity,
        purchasePrice: purchasePrice,
        purchaseDate: purchaseDate,
      ),
    );
    return Right(
      Position(
        id: ticker,
        ticker: ticker,
        quantity: quantity,
        purchasePrice: purchasePrice,
        purchaseDate: purchaseDate,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeClosed implements ClosedPositionRepository {
  final closed = <ClosePositionParams>[];

  @override
  Future<Either<HttpError, ClosedPosition>> closePosition({
    required String positionId,
    required double quantity,
    required double closePrice,
    required DateTime closeDate,
  }) async {
    closed.add(
      ClosePositionParams(
        positionId: positionId,
        quantity: quantity,
        closePrice: closePrice,
        closeDate: closeDate,
      ),
    );
    return Right(
      ClosedPosition(
        id: positionId,
        ticker: positionId,
        quantity: quantity,
        avgPurchasePrice: 1,
        closePrice: closePrice,
        closeDate: closeDate,
        closedAt: closeDate,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Lo que tiene en manuales: unidades y costo total.
HeldHolding _held(double quantity, double cost, {double? price}) =>
    HeldHolding(quantity: quantity, costBasis: cost, currentPrice: price);

StatementReadResult _result(List<Map<String, Object?>> rows) =>
    StatementReadResult.fromJson({'source': 'csv', 'rows': rows});

void main() {
  final today = DateTime(2026, 10, 16, 15);
  final file = PickedStatement(name: 'x.csv', bytes: Uint8List.fromList([1]));

  late _FakePositions positions;
  late _FakeClosed closes;
  late int refreshed;

  StatementImportNotifier build({
    required StatementReadResult Function() result,
    Map<String, double> prices = const {'AAPL': 200, 'MSFT': 400, 'VOO': 500},
    Map<String, HeldHolding> held = const {},
    int? limit,
    FirstImportStore? firstImport,
    Future<PickedStatement?> Function()? pick,
  }) {
    positions = _FakePositions();
    closes = _FakeClosed();
    refreshed = 0;
    return StatementImportNotifier(
      client: _FakeClient(() async => result()),
      pick: pick ?? () async => file,
      getCurrentPrice: GetCurrentPriceUseCase(
        quoteRepository: _FakeQuotes(prices),
      ),
      addPosition: AddPositionUseCase(repository: positions),
      closePosition: ClosePositionUseCase(repository: closes),
      held: () => held,
      positionLimit: () => limit,
      firstImport: firstImport,
      newImportId: () => 'import-id-1',
      onImported: (_) async => refreshed++,
      now: () => today,
      fx: FakeFxRates(),
    );
  }

  group('otras monedas', () {
    test('un CEDEAR comprado en pesos entra como .BA, con el costo en dólares '
        'al cambio de ese día', () async {
      final n = build(
        prices: const {'AAPL': 300, 'AAPL.BA': 20, 'GGAL.BA': 7},
        result:
            () => _result([
              {
                'ticker': 'AAPL',
                'quantity': 10,
                'purchase_price': 7000,
                'purchase_date': '2024-05-10',
                'currency': 'ARS',
              },
              // Sin moneda: el precio está en la del mercado.
              {
                'ticker': 'GGAL.BA',
                'quantity': 5,
                'purchase_price': 3000,
                'purchase_date': '2026-02-01',
              },
              {
                'ticker': 'AAPL',
                'quantity': 1,
                'purchase_price': 150,
                'purchase_date': '2024-05-10',
                'currency': 'USD',
              },
            ]),
      );
      await n.pickAndRead();
      await n.checkQuotes();
      await pumpEventQueue();
      final rows = n.state.rows;
      expect(rows.map((r) => r.ticker), ['AAPL.BA', 'GGAL.BA', 'AAPL']);
      expect(rows.map((r) => r.purchasePrice), [14, 3, 150]);
      expect(rows.map((r) => r.filePrice), [7000, 3000, null]);
      expect(rows.every((r) => r.isReady), isTrue);
    });

    test('la fecha que falta cambia el tipo de cambio; un precio corregido a '
        'mano ya no se toca', () async {
      final n = build(
        prices: const {'GGAL.BA': 7},
        result:
            () => _result([
              {
                'ticker': 'GGAL.BA',
                'quantity': 5,
                'purchase_price': 3000,
                'currency': 'ARS',
              },
            ]),
      );
      await n.pickAndRead();
      await n.checkQuotes();
      await pumpEventQueue();
      expect(n.state.rows.single.purchasePrice, 3);
      await n.updateRow(0, (r) => r.withDate(DateTime(2024)));
      await pumpEventQueue();
      expect(n.state.rows.single.purchasePrice, 6);
      await n.updateRow(0, (r) => r.withPrice(4));
      await n.updateRow(0, (r) => r.withDate(DateTime(2026, 3)));
      await pumpEventQueue();
      expect(n.state.rows.single.purchasePrice, 4);
    });

    test('si saca el .BA a mano, no se lo vuelve a poner', () async {
      final n = build(
        prices: const {'AAPL': 300, 'AAPL.BA': 20},
        result:
            () => _result([
              {
                'ticker': 'AAPL',
                'quantity': 10,
                'purchase_price': 7000,
                'purchase_date': '2024-05-10',
                'currency': 'ARS',
              },
            ]),
      );
      await n.pickAndRead();
      await n.checkQuotes();
      await pumpEventQueue();
      expect(n.state.rows.single.ticker, 'AAPL.BA');
      await n.saveRow(n.state.rows.single.withTicker('AAPL'));
      expect(n.state.rows.single.ticker, 'AAPL');
    });

    test('Londres sin moneda: peniques o libras, según el precio', () async {
      for (final paid in [450, 4.5]) {
        final n = build(
          prices: const {'BP.L': 10},
          result:
              () => _result([
                {
                  'ticker': 'BP.L',
                  'quantity': 1,
                  'purchase_price': paid,
                  'purchase_date': '2026-01-05',
                },
              ]),
        );
        await n.pickAndRead();
        await n.checkQuotes();
        await pumpEventQueue();
        expect(n.state.rows.single.purchasePrice, 9, reason: '$paid');
      }
    });

    test('un monto en pesos se divide por el precio en dólares', () async {
      final n = build(
        prices: const {'GGAL.BA': 5},
        result:
            () => _result([
              {
                'ticker': 'GGAL.BA',
                'quantity': 0,
                'amount': 100000,
                'amount_kind': 'current_value',
                'currency': 'ARS',
              },
            ]),
      );
      await n.pickAndRead();
      await n.checkQuotes();
      await pumpEventQueue();
      expect(n.state.rows.single.quantity, 20);
    });

    test('sin tipo de cambio, el precio queda por completar', () async {
      final n = build(
        prices: const {'ABC.SA': 5},
        result:
            () => _result([
              {
                'ticker': 'ABC.SA',
                'quantity': 1,
                'purchase_price': 30,
                'purchase_date': '2026-01-05',
                'currency': 'BRL',
              },
            ]),
      );
      await n.pickAndRead();
      await n.checkQuotes();
      await pumpEventQueue();
      expect(n.state.rows.single.issues, {ImportIssue.price});
    });
  });

  group('StatementReadResult.fromJson', () {
    test('lee filas, avisos y descarta lo inválido', () {
      final r = StatementReadResult.fromJson({
        'source': 'ai',
        'rows': [
          {
            'ticker': 'aapl',
            'name': 'Apple',
            'quantity': 2,
            'purchase_price': 150,
            'purchase_date': '2024-03-15',
            'currency': 'USD',
          },
          {'ticker': '', 'quantity': 1},
          {'ticker': 'MSFT', 'quantity': 'x'},
        ],
        'warnings': [
          {
            'type': 'non_usd_currency',
            'currencies': ['EUR'],
          },
          {'type': 'truncated', 'limit': 200},
          'basura',
        ],
      });
      expect(r.source, ImportSource.ai);
      expect(r.rows, hasLength(1));
      expect(r.rows.single.ticker, 'AAPL');
      expect(r.rows.single.purchaseDate, DateTime(2024, 3, 15));
      // La cotización pendiente no la vuelve incompleta: el botón espera
      // a que termine el chequeo (`checkingQuotes`).
      expect(r.rows.single.isReady, isTrue);
      expect(r.warnings.map((w) => w.type), ['non_usd_currency', 'truncated']);
      expect(r.warnings.last.count, 200);
    });
  });

  group('StatementImportNotifier', () {
    test(
      'lee el archivo, chequea los tickers y marca los desconocidos',
      () async {
        final n = build(
          result:
              () => _result([
                {
                  'ticker': 'AAPL',
                  'quantity': 1,
                  'purchase_price': 100,
                  'purchase_date': '2024-01-01',
                },
                {
                  'ticker': 'ZZZZ',
                  'quantity': 1,
                  'purchase_price': 10,
                  'purchase_date': '2024-01-01',
                },
              ]),
        );
        await n.pickAndRead();
        await n.checkQuotes();
        final s = n.state;
        expect(s.phase, ImportPhase.preview);
        expect(s.rows.map((r) => r.quote), [
          QuoteCheck.found,
          QuoteCheck.notFound,
        ]);
        expect(s.ready.map((r) => r.ticker), ['AAPL']);
        expect(s.needsAttention, 1);
        expect(s.canImport, isTrue);
      },
    );

    test('lo que escribe: con monto en dinero, la cantidad sale del precio de '
        'hoy; sin nada, queda para completar', () async {
      final n = build(
        result:
            () => _result([
              {'ticker': 'VOO', 'quantity': 10},
              {
                'ticker': 'AAPL',
                'quantity': 0,
                'amount': 1000,
                'amount_kind': 'current_value',
              },
              {'ticker': 'MSFT', 'quantity': 0, 'amount': null},
            ]),
      );
      await n.readNote('  10 VOO, 1000 dólares en Apple y algo de Microsoft ');
      await n.checkQuotes();
      final rows = {for (final r in n.state.rows) r.ticker: r};
      expect(n.state.origin, ImportOrigin.note);
      expect(rows['VOO']!.quantity, 10);
      expect(rows['VOO']!.quantityFromAmount, isFalse);
      // 1000 / 200 (AAPL hoy).
      expect(rows['AAPL']!.quantity, 5);
      expect(rows['AAPL']!.quantityFromAmount, isTrue);
      expect(rows['AAPL']!.issues.contains(ImportIssue.quantity), isFalse);
      expect(rows['MSFT']!.issues, contains(ImportIssue.quantity));
      // Corregirla a mano le saca la marca de "calculada".
      await n.updateRow(rows['AAPL']!.id, (r) => r.withQuantity(4));
      expect(
        n.state.rows.firstWhere((r) => r.ticker == 'AAPL').quantityFromAmount,
        isFalse,
      );
    });

    test('al importar, avisa por qué camino llegó la cartera', () async {
      ImportOrigin? origin;
      final n = StatementImportNotifier(
        client: _FakeClient(
          () async => _result([
            {
              'ticker': 'AAPL',
              'quantity': 1,
              'purchase_price': 100,
              'purchase_date': '2024-01-01',
            },
          ]),
        ),
        pick: () async => file,
        pickScreenshot: () async => file,
        getCurrentPrice: GetCurrentPriceUseCase(
          quoteRepository: _FakeQuotes(const {'AAPL': 200}),
        ),
        addPosition: AddPositionUseCase(repository: _FakePositions()),
        closePosition: ClosePositionUseCase(repository: _FakeClosed()),
        held: () => const {},
        positionLimit: () => null,
        onImported: (o) async => origin = o,
        now: () => today,
      );
      await n.pickScreenshotAndRead();
      await n.checkQuotes();
      await n.importReady();
      expect(origin, ImportOrigin.screenshot);
      expect(ImportOrigin.screenshot.loadMethod, 'screenshot');
    });

    test('si el usuario cancela el selector no pasa nada', () async {
      final n = build(result: () => _result([]), pick: () async => null);
      await n.pickAndRead();
      expect(n.state.phase, ImportPhase.intro);
    });

    test('un error del servidor vuelve al inicio con el tipo', () async {
      final n = build(
        result: () => throw const StatementImportException('nothing_found'),
      );
      await n.pickAndRead();
      expect(n.state.phase, ImportPhase.intro);
      expect(n.state.errorType, 'nothing_found');
    });

    test('sin fecha pregunta: no pone la de hoy ni el precio de hoy', () async {
      final n = build(
        result:
            () => _result([
              {'ticker': 'MSFT', 'quantity': 3},
            ]),
      );
      await n.read(file);
      await n.checkQuotes();
      expect(n.state.rows.single.purchaseDate, isNull);
      expect(n.state.rows.single.purchasePrice, isNull);
      expect(n.state.canImport, isFalse);
      expect(n.state.questions.single.kind, ImportQuestionKind.date);
      // "No me acuerdo: desde hoy" sí la pone, y queda dicho que es aproximada.
      await n.forgotDate([n.state.rows.single.id]);
      final row = n.state.rows.single;
      expect(row.purchaseDate, DateTime(2026, 10, 16));
      expect(row.purchasePrice, 400);
      expect(row.dateApprox, isTrue);
      expect(row.isReady, isTrue);
      expect(n.state.questions, isEmpty);
    });

    group('fechas dichas por el usuario', () {
      PriceCandle day(int y, int m, int d, double close) =>
          PriceCandle(date: DateTime.utc(y, m, d), close: close);

      final candles = {
        'VOO': [
          day(2024, 2, 22, 465.1),
          day(2024, 2, 23, 466.78),
          day(2024, 2, 26, 465.0),
          day(2025, 7, 2, 571),
          day(2026, 10, 15, 680),
        ],
        'AAPL': [
          day(2025, 3, 10, 227.48),
          day(2025, 7, 2, 212.44),
          day(2026, 10, 15, 200),
        ],
        'NVDA': [
          day(2024, 3, 1, 82.28),
          day(2024, 6, 10, 121.79),
          day(2026, 10, 15, 175),
        ],
      };
      final splits = {
        'NVDA': [StockSplit(date: DateTime.utc(2024, 6, 10), ratio: 10)],
      };

      Future<StatementImportNotifier> note(
        List<Map<String, Object?>> rows, {
        Map<String, HeldHolding> held = const {},
      }) async {
        positions = _FakePositions();
        final n = StatementImportNotifier(
          client: _FakeClient(() async => _result(rows)),
          pick: () async => file,
          getCurrentPrice: GetCurrentPriceUseCase(
            quoteRepository: _FakeQuotes(const {
              'VOO': 680,
              'AAPL': 200,
              'NVDA': 175,
            }),
          ),
          addPosition: AddPositionUseCase(repository: positions),
          closePosition: ClosePositionUseCase(repository: _FakeClosed()),
          held: () => held,
          positionLimit: () => null,
          history:
              (t) async => TickerHistory(
                candles: candles[t] ?? const [],
                splits: splits[t] ?? const [],
              ),
          now: () => today,
        );
        addTearDown(n.dispose);
        await n.readNote('…');
        await n.checkQuotes();
        return n;
      }

      const voo = {
        'ticker': 'VOO',
        'quantity': 0,
        'amount': 500,
        'amount_kind': 'invested',
        'purchase_date': '2024-02-24',
        'is_purchase': true,
      };

      test('500usd de VOO el 24/2/24: precio y cantidad de ese día', () async {
        final n = await note([voo]);
        final r = n.state.rows.single;
        // El 24 fue sábado: el cierre del viernes 23.
        expect(r.purchasePrice, 466.78);
        expect(r.quantity, closeTo(1.07117, 0.00001));
        expect(n.state.questions, isEmpty);
        await n.importReady();
        final saved = positions.addedParams.single;
        expect(saved.purchaseDate, DateTime(2024, 2, 24));
        expect(saved.purchasePrice, 466.78);
      });

      test('"un día de 2025": pregunta el día y ahí pone el precio', () async {
        final n = await note([
          voo,
          {
            'ticker': 'AAPL',
            'quantity': 3,
            'date_from': '2025-01-01',
            'date_to': '2025-12-31',
            'is_purchase': true,
          },
        ]);
        expect(n.state.ready.map((r) => r.ticker), ['VOO']);
        final q = n.state.questions.single;
        expect(q.kind, ImportQuestionKind.date);
        expect(q.row.dateHint!.isWholeYear, isTrue);
        await n.updateRow(q.row.id, (r) => r.withDate(DateTime(2025, 3, 10)));
        final r = n.state.rows.last;
        expect(r.purchasePrice, 227.48);
        expect(r.quantity, 3);
        expect(n.state.questions, isEmpty);
      });

      test('no se acuerda del día: la mitad del período, aproximada', () async {
        final n = await note([
          {
            'ticker': 'AAPL',
            'quantity': 3,
            'date_from': '2025-01-01',
            'date_to': '2025-12-31',
          },
        ]);
        await n.forgotDate([0]);
        final r = n.state.rows.single;
        expect(r.purchaseDate, DateTime(2025, 7, 2));
        expect(r.purchasePrice, 212.44);
        expect(r.dateApprox, isTrue);
      });

      test('cambiar la fecha cambia el precio y la cantidad; un precio '
          'escrito se queda', () async {
        final n = await note([voo]);
        final moved = await n.preview(
          n.state.rows.single.withDate(DateTime(2024, 2, 26)),
        );
        expect(moved.purchasePrice, 465);
        expect(moved.quantity, closeTo(500 / 465, 1e-6));
        // La vista previa de la hoja no guarda nada.
        expect(n.state.rows.single.purchasePrice, 466.78);

        await n.saveRow(n.state.rows.single.withPrice(470));
        await n.saveRow(n.state.rows.single.withDate(DateTime(2024, 2, 26)));
        final r = n.state.rows.single;
        expect(r.purchasePrice, 470);
        expect(r.closeOnDate, 465);
        expect(r.quantity, closeTo(500 / 470, 1e-6));
      });

      test('"500 de VOO": pregunta si son acciones o dólares', () async {
        final n = await note([
          {
            'ticker': 'VOO',
            'quantity': 0,
            'unclear_number': 500,
            'purchase_date': '2024-02-23',
          },
        ]);
        expect(n.state.questions.single.kind, ImportQuestionKind.unit);
        await n.updateRow(0, (r) => r.withQuantity(500));
        expect(n.state.rows.single.quantity, 500);
        expect(n.state.questions, isEmpty);
      });

      test('dudas de monto y de cantidad aproximada se preguntan', () async {
        final n = await note([
          {
            'ticker': 'VOO',
            'quantity': 0,
            'amount': 680,
            'purchase_date': '2024-02-23',
          },
          {
            'ticker': 'AAPL',
            'quantity': 10,
            'quantity_unsure': true,
            'purchase_date': '2025-03-10',
          },
        ]);
        expect(n.state.questions.map((q) => q.kind), [
          ImportQuestionKind.amountKind,
          ImportQuestionKind.quantityUnsure,
        ]);
        expect(n.state.canImport, isFalse);
        await n.updateRow(
          0,
          (r) => r.copyWith(amountKind: AmountKind.currentValue),
        );
        // Lo que vale hoy, al precio de hoy; el costo, el de la fecha.
        expect(n.state.rows.first.quantity, 1);
        expect(n.state.rows.first.purchasePrice, 466.78);
      });

      test('acciones de antes de un split: pregunta y convierte', () async {
        final n = await note([
          {
            'ticker': 'NVDA',
            'quantity': 2,
            'purchase_date': '2024-03-01',
            'is_purchase': true,
          },
        ]);
        expect(n.state.questions.single.kind, ImportQuestionKind.split);
        await n.updateRow(0, ImportPricing.applySplit);
        final r = n.state.rows.single;
        expect(r.quantity, 20);
        expect(r.purchasePrice, 82.28);
        expect(n.state.questions, isEmpty);
        // Una segunda pasada no lo vuelve a multiplicar.
        await n.checkQuotes();
        expect(n.state.rows.single.quantity, 20);
      });

      test('un precio imposible para esa fecha se pregunta', () async {
        final n = await note([
          {
            'ticker': 'AAPL',
            'quantity': 1,
            'purchase_price': 20,
            'purchase_date': '2025-03-10',
          },
        ]);
        expect(n.state.questions.single.kind, ImportQuestionKind.priceOdd);
        await n.updateRow(0, (r) => r.withPriceOfDate());
        expect(n.state.rows.single.purchasePrice, 227.48);
        expect(n.state.questions, isEmpty);
      });

      test('varias sin fecha: una pregunta para todas', () async {
        final n = await note([
          {'ticker': 'VOO', 'quantity': 1},
          {'ticker': 'AAPL', 'quantity': 1},
        ]);
        expect(n.state.questions.single.kind, ImportQuestionKind.dates);
        n.askDatesOneByOne();
        expect(n.state.questions.map((q) => q.kind), [
          ImportQuestionKind.date,
          ImportQuestionKind.date,
        ]);
        await n.setMissingDates(DateTime(2025, 7, 2));
        expect(n.state.rows.last.purchasePrice, 212.44);
        expect(n.state.questions, isEmpty);
      });

      test('01/02/2024 en un archivo: una respuesta vale para todas', () async {
        final n = await note([
          {
            'ticker': 'VOO',
            'quantity': 1,
            'purchase_price': 460,
            'purchase_date': '2024-02-22',
            'alt_date': '2024-02-23',
          },
          {
            'ticker': 'AAPL',
            'quantity': 1,
            'purchase_date': '2025-03-10',
            'alt_date': '2025-07-02',
          },
        ]);
        expect(n.state.questions.single.kind, ImportQuestionKind.dateOrder);
        await n.answerDateOrder(swap: true);
        expect(n.state.rows.map((r) => r.purchaseDate), [
          DateTime(2024, 2, 23),
          DateTime(2025, 7, 2),
        ]);
        expect(n.state.rows.last.purchasePrice, 212.44);
        expect(n.state.questions, isEmpty);
      });

      test('una compra se suma a lo que ya tenía; varias filas del mismo '
          'ticker en un archivo se comparan juntas', () async {
        final n = await note([voo], held: {'VOO': _held(2, 680)});
        final plan = n.state.planFor(n.state.rows.single);
        expect(plan.action, ImportAction.add);
        expect(plan.held, 2);

        final lots = await note(
          [
            for (final q in [1, 2])
              {
                'ticker': 'AAPL',
                'quantity': q,
                'purchase_price': 210,
                'purchase_date': '2025-03-10',
              },
          ],
          held: {'AAPL': _held(3, 200)},
        );
        expect(lots.state.rows.map((r) => lots.state.planFor(r).action), [
          ImportAction.unchanged,
          ImportAction.unchanged,
        ]);
      });
    });

    test('editar el ticker vuelve a buscar su cotización', () async {
      final n = build(
        result:
            () => _result([
              {
                'ticker': 'APPL',
                'quantity': 1,
                'purchase_price': 10,
                'purchase_date': '2024-01-01',
              },
            ]),
      );
      await n.read(file);
      await n.checkQuotes();
      expect(n.state.rows.single.quote, QuoteCheck.notFound);
      await n.saveRow(n.state.rows.single.withTicker('AAPL'));
      expect(n.state.rows.single.ticker, 'AAPL');
      expect(n.state.rows.single.quote, QuoteCheck.found);
    });

    test(
      'respeta el tope de posiciones del plan (tickers distintos)',
      () async {
        final n = build(
          held: {'VOO': _held(1, 10)},
          limit: 2,
          result:
              () => _result([
                for (final t in ['AAPL', 'MSFT', 'VOO'])
                  {
                    'ticker': t,
                    'quantity': 1,
                    'purchase_price': 10,
                    'purchase_date': '2024-01-01',
                  },
              ]),
        );
        await n.read(file);
        await n.checkQuotes();
        // VOO ya está; AAPL y MSFT serían 3 en total.
        expect(n.state.exceedsLimit, isTrue);
        expect(n.state.canImport, isFalse);
        n.toggle(n.state.rows.firstWhere((r) => r.ticker == 'MSFT').id);
        expect(n.state.exceedsLimit, isFalse);
        expect(n.state.canImport, isTrue);
      },
    );

    group('primera importación completa (Free)', () {
      // VOO ya está; AAPL y MSFT son nuevas: 3 en total con tope 2.
      StatementReadResult overTheLimit() => _result([
        for (final t in ['AAPL', 'MSFT'])
          {
            'ticker': t,
            'quantity': 1,
            'purchase_price': 10,
            'purchase_date': '2024-01-01',
          },
      ]);

      Future<StatementImportNotifier> preview(
        _FakeFirstImport store, {
        StatementReadResult Function()? result,
        int? limit = 2,
      }) async {
        final n = build(
          held: {'VOO': _held(1, 10)},
          limit: limit,
          firstImport: store,
          result: result ?? overTheLimit,
        );
        await n.read(file, origin: ImportOrigin.screenshot);
        await n.checkQuotes();
        return n;
      }

      test('con el cupo, pasar el tope no bloquea y entra entera', () async {
        final store = _FakeFirstImport();
        final n = await preview(store);
        expect(n.state.firstImportAvailable, isTrue);
        expect(n.state.overLimit, isTrue);
        expect(n.state.exceedsLimit, isFalse);
        expect(n.state.usesFirstImport, isTrue);
        expect(n.state.canImport, isTrue);

        await n.importReady();
        expect(positions.added, ['AAPL', 'MSFT']);
        expect(n.state.phase, ImportPhase.done);
        // Pide el cupo antes de escribir, con tenidas + nuevas.
        expect(store.claims, [
          (importId: 'import-id-1', origin: 'screenshot', positions: 3),
        ]);
      });

      test('already_used: vuelve el tope y no se importa nada', () async {
        final store = _FakeFirstImport();
        final n = await preview(store);
        // Otro dispositivo lo gastó entre la vista previa y el botón.
        store.available = false;
        await n.importReady();

        expect(positions.added, isEmpty);
        expect(n.state.phase, ImportPhase.preview);
        expect(n.state.firstImportAvailable, isFalse);
        expect(n.state.exceedsLimit, isTrue);
        expect(n.state.canImport, isFalse);
        expect(n.state.claimFailed, isFalse);
      });

      test(
        'sin red al pedir el cupo: falla cerrado y se puede reintentar',
        () async {
          final store = _FakeFirstImport();
          final n = await preview(store);
          store.offline = true;
          await n.importReady();

          expect(positions.added, isEmpty);
          expect(n.state.phase, ImportPhase.preview);
          expect(n.state.claimFailed, isTrue);
          expect(n.state.firstImportAvailable, isTrue);

          store.offline = false;
          await n.importReady();
          expect(positions.added, ['AAPL', 'MSFT']);
          expect(n.state.claimFailed, isFalse);
          expect(n.state.phase, ImportPhase.done);
        },
      );

      test('sin red al leer el estado: rige el tope', () async {
        final n = await preview(_FakeFirstImport(offline: true));
        expect(n.state.firstImportAvailable, isFalse);
        expect(n.state.exceedsLimit, isTrue);
        expect(n.state.canImport, isFalse);
      });

      test('cupo gastado: la segunda importación respeta el tope', () async {
        final n = await preview(_FakeFirstImport(available: false));
        expect(n.state.exceedsLimit, isTrue);
        expect(n.state.canImport, isFalse);
        n.toggle(n.state.rows.firstWhere((r) => r.ticker == 'MSFT').id);
        expect(n.state.exceedsLimit, isFalse);
        expect(n.state.canImport, isTrue);
      });

      test('una importación que no pasa el tope no gasta el cupo', () async {
        final store = _FakeFirstImport();
        final n = await preview(
          store,
          limit: 10,
          result:
              () => _result([
                {
                  'ticker': 'AAPL',
                  'quantity': 1,
                  'purchase_price': 10,
                  'purchase_date': '2024-01-01',
                },
              ]),
        );
        expect(n.state.overLimit, isFalse);
        expect(n.state.usesFirstImport, isFalse);
        await n.importReady();
        expect(positions.added, ['AAPL']);
        expect(store.claims, isEmpty);
      });

      test('doble toque mientras pide el cupo: importa una sola vez', () async {
        final store = _FakeFirstImport();
        final n = await preview(store);
        await Future.wait([n.importReady(), n.importReady()]);
        expect(positions.added, ['AAPL', 'MSFT']);
        expect(store.claims, hasLength(1));
      });

      test(
        'arriba del tope por la primera: puede actualizar lo que ya tiene',
        () async {
          final n = build(
            held: {
              'VOO': _held(1, 10),
              'AAPL': _held(1, 10),
              'MSFT': _held(1, 10),
            },
            limit: 2,
            firstImport: _FakeFirstImport(available: false),
            result:
                () => _result([
                  {
                    'ticker': 'VOO',
                    'quantity': 2,
                    'purchase_price': 10,
                    'purchase_date': '2024-01-01',
                  },
                ]),
          );
          await n.read(file, origin: ImportOrigin.screenshot);
          await n.checkQuotes();
          expect(n.state.newTickers, isEmpty);
          expect(n.state.overLimit, isFalse);
          expect(n.state.exceedsLimit, isFalse);
        },
      );

      test('un plan sin tope ni consulta el estado', () async {
        final store = _FakeFirstImport();
        final n = await preview(store, limit: null);
        expect(store.statusCalls, 0);
        expect(n.state.firstImportAvailable, isFalse);
        expect(n.state.canImport, isTrue);
      });
    });

    test('importa solo las listas e informa las que fallan', () async {
      final n = build(
        result:
            () => _result([
              {
                'ticker': 'AAPL',
                'quantity': 1,
                'purchase_price': 10,
                'purchase_date': '2024-01-01',
              },
              {
                'ticker': 'MSFT',
                'quantity': 2,
                'purchase_price': 20,
                'purchase_date': '2024-01-01',
              },
              {'ticker': 'VOO', 'quantity': 1},
            ]),
      );
      await n.read(file);
      await n.checkQuotes();
      positions.failing = {'MSFT'};
      await n.importReady();
      expect(positions.added, ['AAPL']);
      expect(n.state.phase, ImportPhase.done);
      expect(n.state.importedCount, 1);
      expect(n.state.failedTickers, ['MSFT']);
      expect(refreshed, 1);
    });
  });

  group('comparación con la cartera', () {
    Map<String, Object?> row(String t, num q, {num? price}) => {
      'ticker': t,
      'quantity': q,
      'purchase_price': price ?? 100,
      'purchase_date': '2024-01-01',
    };

    test(
      'compra la diferencia, vende lo que sobra y no toca lo igual',
      () async {
        final n = build(
          held: {
            // 10 a 100 de promedio; el archivo dice 13 a 110.
            'AAPL': _held(10, 1000, price: 200),
            'MSFT': _held(5, 1500, price: 400),
            'VOO': _held(2, 800, price: 500),
          },
          result:
              () => _result([
                row('AAPL', 13, price: 110),
                row('MSFT', 3),
                row('VOO', 2),
              ]),
        );
        await n.read(file);
        await n.checkQuotes();
        final s = n.state;
        final plans = {for (final r in s.rows) r.ticker: s.planFor(r)};
        expect(plans['AAPL']!.action, ImportAction.buyMore);
        expect(plans['AAPL']!.quantity, 3);
        // (13 × 110 − 1000) / 3: lo que pagó por las 3 de más.
        expect(plans['AAPL']!.price, closeTo(143.333333, 1e-6));
        expect(plans['MSFT']!.action, ImportAction.sell);
        expect(plans['MSFT']!.quantity, 2);
        expect(plans['MSFT']!.price, 400);
        expect(plans['VOO']!.action, ImportAction.unchanged);
        expect(s.ready.map((r) => r.ticker), ['AAPL', 'MSFT']);
        expect(s.needsAttention, 0);
        expect(s.unchangedCount, 1);
        expect(s.changedCount, 2);
        expect(s.onlyAdds, isFalse);
        expect(s.newTickers, isEmpty);

        await n.importReady();
        final today0 = DateTime(2026, 10, 16);
        final buy = positions.addedParams.single;
        expect(buy.ticker, 'AAPL');
        expect(buy.quantity, 3);
        expect(buy.purchaseDate, today0);
        final sell = closes.closed.single;
        expect(sell.positionId, 'MSFT');
        expect(sell.quantity, 2);
        expect(sell.closePrice, 400);
        expect(sell.closeDate, today0);
        expect(n.state.importedCount, 2);
      },
    );

    test(
      'lo que tiene y no está en el archivo se vende solo si lo marca',
      () async {
        final n = build(
          held: {'TSLA': _held(4, 800, price: 250)},
          result: () => _result([row('AAPL', 1)]),
        );
        await n.read(file);
        await n.checkQuotes();
        expect(n.state.missing, ['TSLA']);
        expect(n.state.onlyAdds, isTrue);
        n.toggleMissing('TSLA');
        expect(n.state.changesToApply, 2);
        await n.importReady();
        expect(positions.added, ['AAPL']);
        expect(closes.closed.single.positionId, 'TSLA');
        expect(closes.closed.single.quantity, 4);
        expect(closes.closed.single.closePrice, 250);
      },
    );

    test('con una nota o captura no ofrece vender lo que falta', () async {
      final n = build(
        held: {'TSLA': _held(4, 800, price: 250)},
        result: () => _result([row('AAPL', 1)]),
      );
      await n.readNote('1 AAPL');
      expect(n.state.missing, isEmpty);
    });

    test('lo que ya llega de un bróker arranca afuera', () async {
      final n = build(
        held: {
          'AAPL': const HeldHolding(
            quantity: 0,
            costBasis: 0,
            broker: PositionSource.etoro,
          ),
        },
        result: () => _result([row('AAPL', 3), row('MSFT', 1)]),
      );
      await n.read(file);
      await n.checkQuotes();
      final aapl = n.state.rows.firstWhere((r) => r.ticker == 'AAPL');
      expect(aapl.included, isFalse);
      expect(n.state.ready.map((r) => r.ticker), ['MSFT']);
      // No es un ticker nuevo para el tope del plan.
      n.toggle(aapl.id);
      expect(n.state.newTickers, {'MSFT'});
    });
  });

  group('HoldingDiff', () {
    ImportRow r(double q, {double? price, bool fromAmount = false}) =>
        ImportRow(
          id: 0,
          ticker: 'AAPL',
          quantity: q,
          purchasePrice: price,
          quantityFromAmount: fromAmount,
        );

    test('sin manuales es una compra nueva', () {
      expect(HoldingDiff.plan(r(3), null, 200).action, ImportAction.add);
      expect(HoldingDiff.plan(r(3), _held(0, 0), 200).action, ImportAction.add);
    });

    test('redondeos del bróker cuentan como iguales', () {
      expect(
        HoldingDiff.plan(r(10.0004), _held(10, 1000), 200).action,
        ImportAction.unchanged,
      );
      // Con la cantidad calculada desde un monto se tolera un 2 %.
      expect(
        HoldingDiff.plan(
          r(10.15, fromAmount: true),
          _held(10, 1000),
          200,
        ).action,
        ImportAction.unchanged,
      );
    });

    test('un precio deducido absurdo cae al de hoy', () {
      // El promedio del archivo es menor que el propio: daría negativo.
      final plan = HoldingDiff.plan(r(12, price: 50), _held(10, 1000), 200);
      expect(plan.action, ImportAction.buyMore);
      expect(plan.price, 200);
      // Sin promedio en el archivo, también el de hoy.
      expect(HoldingDiff.plan(r(12), _held(10, 1000), 200).price, 200);
    });

    test('fromLots suma solo lo manual y recuerda el bróker', () {
      PositionValuation lot(String t, double q, double p, PositionSource s) =>
          PositionValuation(
            position: Position(
              id: '$t$q',
              ticker: t,
              quantity: q,
              purchasePrice: p,
              purchaseDate: DateTime(2024),
              source: s,
            ),
            currentPrice: 200,
            marketValue: q * 200,
            pnlAbsolute: 0,
            pnlPercent: 0,
          );
      final held = HeldHolding.fromLots([
        lot('AAPL', 2, 100, PositionSource.manual),
        lot('AAPL', 3, 120, PositionSource.manual),
        lot('AAPL', 5, 90, PositionSource.etoro),
      ]);
      expect(held['AAPL']!.quantity, 5);
      expect(held['AAPL']!.costBasis, 560);
      expect(held['AAPL']!.currentPrice, 200);
      expect(held['AAPL']!.broker, PositionSource.etoro);
    });
  });

  test('parseUserNumber acepta coma o punto decimal', () {
    expect(parseUserNumber('1.234,5'), 1234.5);
    expect(parseUserNumber('1,234.5'), 1234.5);
    expect(parseUserNumber('12,5'), 12.5);
    expect(parseUserNumber(''), isNull);
    expect(parseUserNumber('abc'), isNull);
  });
}
