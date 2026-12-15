// Cubre las vistas de las tarjetas de la tanda 3a: rayos X (B4), dividendos
// estimados (B5) y simulación (B3). Textos reales en español, tema real,
// claro y oscuro, ancho de iPhone SE (375).
// Correr: flutter test test/features/portfolio_diagnosis/portfolio_data_views_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/allocation/domain/allocation_plan.dart';
import 'package:portfolio_assistant/features/dividends/domain/dividend_estimate.dart';
import 'package:portfolio_assistant/features/dividends/view/widgets/dividend_estimate_view.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_xray.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/view/widgets/portfolio_xray_view.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/domain/holding_change_simulation.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/view/widgets/simulation_result_view.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

import '../../helpers/load_spanish_translations.dart';

PositionValuation _pos(String t, double value, {double qty = 10}) =>
    PortfolioCalculator.valuate(
      position: Position(
        id: t,
        ticker: t,
        quantity: qty,
        purchasePrice: value / qty,
        purchaseDate: DateTime(2025, 1, 2),
      ),
      currentPrice: value / qty,
    );

final _now = DateTime(2026, 12, 9);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool dark = false,
}) async {
  tester.view.physicalSize = const Size(375, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = ProviderContainer();
  addTearDown(c.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: c.read(dark ? themeDataDarkProvider : themeDataLightProvider),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: child,
        ),
      ),
    ),
  );
}

/// Ningún texto usa el color de ganancia o pérdida (sin bueno/malo).
void _expectNoVerdictColors(WidgetTester tester) {
  final colors =
      Theme.of(
        tester.element(find.byType(Scaffold)),
      ).extension<CustomColors>()!;
  for (final t in tester.widgetList<Text>(find.byType(Text))) {
    final color = t.style?.color;
    expect(color, isNot(colors.profit));
    expect(color, isNot(colors.loss));
  }
}

PortfolioXray get _xray => PortfolioXrayBuilder.build(
  XrayInputs(
    valuations: [_pos('AAPL', 30), _pos('VOO', 200), _pos('KO', 770)],
    funds: const {
      'VOO': FundLook(
        holdings: {'AAPL': 6.8, 'MSFT': 6.0},
        sectors: {'Tecnología': 40},
        expenseRatioPct: 0.03,
        stockPct: 100,
      ),
    },
    now: _now,
  ),
);

void main() {
  setUpAll(loadSpanishTranslations);

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('xray view ($mode): numbers, via, both notes', (tester) async {
      await _pump(
        tester,
        PortfolioXrayView(xray: _xray, chips: const Text('CHIPS')),
        dark: dark,
      );
      expect(find.text('Lo que tenés adentro de tus fondos'), findsOneWidget);
      // AAPL: 3 % directo + 6.8 % de VOO (20 %) = 4.4 %.
      expect(find.text('4.4%'), findsOneWidget);
      expect(find.textContaining('Directo 3.0%'), findsOneWidget);
      expect(find.textContaining('VOO 6.8% del fondo'), findsOneWidget);
      expect(
        find.textContaining('Calculado sobre los 10 principales'),
        findsOneWidget,
      );
      expect(find.textContaining('consultado el'), findsOneWidget);
      // Porty dice la conclusión de la pestaña con los números de la tarjeta.
      expect(
        find.textContaining('donde más tenés es KO: 77.0%'),
        findsOneWidget,
      );
      // Las barras de empresas distinguen lo directo de lo que llega por
      // los fondos.
      expect(find.text('Por tus fondos'), findsOneWidget);
      expect(find.byType(FactBar), findsWidgets);

      // Costos: su propia pestaña, con su total, cada fondo y su pie.
      await tester.tap(find.text('Costos'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Costo estimado: comisión anual'),
        findsOneWidget,
      );
      expect(find.text('Comisión 0.03% al año'), findsOneWidget);
      expect(find.textContaining('Tus fondos te cuestan unos'), findsOneWidget);

      // Sectores.
      await tester.tap(find.text('Sectores'));
      await tester.pumpAndSettle();
      expect(find.textContaining('es el sector que más pesa'), findsOneWidget);
      expect(
        find.textContaining('Calculado sobre los 10 principales'),
        findsOneWidget,
      );
      expect(find.text('CHIPS'), findsOneWidget);
      _expectNoVerdictColors(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'dividend view ($mode): total, none row, other currency, note',
      (tester) async {
        final estimate = DividendEstimateBuilder.build(
          DividendInputs(
            valuations: [
              _pos('KO', 1800, qty: 30),
              _pos('NVDA', 500, qty: 5),
              _pos('GGAL.BA', 500000, qty: 100),
            ],
            byTicker: {
              'KO': {
                'status': 'ok',
                'currency': 'USD',
                'dividend_per_share_ttm': 1.94,
                'ex_dividend_date': '2026-12-14',
              },
              'NVDA': {'status': 'ok', 'currency': 'USD'},
              'GGAL.BA': {
                'status': 'ok',
                'currency': 'ARS',
                'dividend_per_share_ttm': 153.0,
              },
            },
            today: _now,
          ),
        );
        await _pump(
          tester,
          DividendEstimateView(estimate: estimate),
          dark: dark,
        );
        expect(find.text('Dividendos estimados'), findsOneWidget);
        expect(find.text('\$58.20 en 12 meses'), findsOneWidget);
        // Porty dice el total y de dónde sale.
        expect(
          find.text(
            'Estimo unos \$58.20 de dividendos en 12 meses, todos de KO.',
          ),
          findsOneWidget,
        );
        expect(find.text('100% del total'), findsOneWidget);
        // Los que no pagaron, juntos; se despliegan para ver cada uno.
        expect(find.text('Sin dividendos registrados (1)'), findsOneWidget);
        await tester.tap(find.byKey(const Key('div_none_group')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Sin dividendos registrados en los últimos 12 meses',
          ),
          findsOneWidget,
        );
        // La fecha ex-dividendo dice cuánto falta.
        expect(find.textContaining('en 5 días'), findsOneWidget);
        expect(find.text('15,300.00 ARS'), findsOneWidget);
        expect(find.textContaining('En ARS, fuera del total'), findsOneWidget);
        expect(find.text('Próximas fechas ex-dividendo'), findsOneWidget);
        expect(
          find.textContaining('Quien tiene la acción antes'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Dividendos estimados (brutos)'),
          findsOneWidget,
        );
        expect(find.text('Fuente: Yahoo Finance.'), findsOneWidget);
        expect(find.textContaining('ingreso pasivo'), findsNothing);
        _expectNoVerdictColors(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('simulation view ($mode): weights, note, no buy action', (
      tester,
    ) async {
      final result =
          HoldingChangeSimulator.run(
            SimInputs(
              valuations: [
                _pos('NVDA', 600),
                _pos('VOO', 300),
                _pos('KO', 100),
              ],
              ticker: 'VOO',
              side: SimSide.add,
              amountUsd: 500,
              priceUsd: 520.1,
              priceAsOf: DateTime(2026, 12, 8),
              priceDelayed: true,
              plan: const AllocationPlan(
                targets: {'VOO': 40, 'NVDA': 40, 'KO': 20},
              ),
            ),
          ).result!;
      await _pump(tester, SimulationResultView(result: result), dark: dark);
      expect(find.text('Si sumás VOO'), findsOneWidget);
      expect(find.text('Sumás \$500.00'), findsOneWidget);
      expect(find.text('Antes 30.0%'), findsOneWidget);
      expect(find.text('Después 53.3%'), findsOneWidget);
      expect(find.text('+23.3 pts'), findsOneWidget);
      expect(find.text('Respecto de tu plan'), findsOneWidget);
      expect(
        find.textContaining('Simulación ilustrativa con el precio de'),
        findsOneWidget,
      );
      expect(find.text('Precio con demora.'), findsOneWidget);
      expect(find.textContaining('Registrar'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      _expectNoVerdictColors(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('simulation selling everything shows zero, no top after', (
    tester,
  ) async {
    final result =
        HoldingChangeSimulator.run(
          SimInputs(
            valuations: [_pos('NVDA', 600)],
            ticker: 'NVDA',
            side: SimSide.sell,
            fraction: 1,
            priceUsd: 60,
            priceAsOf: _now,
          ),
        ).result!;
    await _pump(tester, SimulationResultView(result: result));
    expect(find.text('Después: sin posiciones'), findsOneWidget);
    expect(find.text('Después 0.0%'), findsOneWidget);
  });

  testWidgets('empty xray renders nothing', (tester) async {
    await _pump(
      tester,
      PortfolioXrayView(
        xray: PortfolioXray.empty(XrayEmptyReason.noFunds, asOf: _now),
      ),
    );
    expect(find.byType(Text), findsNothing);
  });
}
