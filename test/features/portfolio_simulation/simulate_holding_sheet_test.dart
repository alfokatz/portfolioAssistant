// Cubre la hoja de simulación (B3a, O3): monto vacío, sin verde/rojo, sin
// "Registrar compra". Correr: flutter test test/features/portfolio_simulation
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/allocation/data/allocation_repository.dart';
import 'package:portfolio_assistant/features/allocation/providers/allocation_provider.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/view/simulate_holding_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';

PositionValuation _pos(String ticker, double value) =>
    PortfolioCalculator.valuate(
      position: Position(
        id: ticker,
        ticker: ticker,
        quantity: 10,
        purchasePrice: value / 10,
        purchaseDate: DateTime(2025, 1, 2),
      ),
      currentPrice: value / 10,
    );

class _Home extends StateNotifier<HomeState> implements HomeProvider {
  _Home()
    : super(
        HomeState(
          loading: false,
          summary: PortfolioSummary(
            totalValue: 1000,
            totalCostBasis: 1000,
            totalPnlAbsolute: 0,
            totalPnlPercent: 0,
            valuations: [_pos('VOO', 700), _pos('KO', 300)],
          ),
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo implements AllocationRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> pump(WidgetTester tester, Brightness b) async {
    tester.view.physicalSize = const Size(375, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = ProviderContainer().read(
      b == Brightness.dark ? themeDataDarkProvider : themeDataLightProvider,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          homeProvider.overrideWith((ref) => _Home()),
          allocationProvider.overrideWith(
            (ref) => AllocationNotifier(_Repo() as dynamic),
          ),
        ],
        child: MaterialApp(
          theme: theme,
          home: const Scaffold(body: SimulateHoldingSheet(ticker: 'voo')),
        ),
      ),
    );
    await tester.pump();
  }

  for (final b in Brightness.values) {
    testWidgets('empty amount, ticker prefilled, no buy action (${b.name})', (
      tester,
    ) async {
      await pump(tester, b);
      expect(find.text('VOO'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
      expect(find.text('sim_sheet_calculate'), findsOneWidget);
      expect(find.textContaining('buy'), findsNothing);
    });

    testWidgets(
      'calculating a held ticker shows the note, neutral (${b.name})',
      (tester) async {
        await pump(tester, b);
        await tester.enterText(find.byType(TextField), '500');
        await tester.tap(find.text('sim_sheet_calculate'));
        await tester.pumpAndSettle();
        expect(find.text('sim_note'), findsOneWidget);
        // Sin "Registrar compra" ni acciones de compra/venta.
        expect(find.textContaining('propose'), findsNothing);
        expect(find.text('next_step_sheet_alert'), findsOneWidget);
        // Sin verde ni rojo (gain/loss) en el resultado.
        final colors =
            tester
                .widgetList<Text>(find.byType(Text))
                .map((t) => t.style?.color)
                .whereType<Color>();
        for (final c in colors) {
          expect(c, isNot(const Color(0xFF00C853)));
        }
      },
    );
  }

  testWidgets('empty amount asks for one instead of inventing it', (
    tester,
  ) async {
    await pump(tester, Brightness.light);
    await tester.tap(find.text('sim_sheet_calculate'));
    await tester.pumpAndSettle();
    expect(find.text('sim_error_amount'), findsOneWidget);
    expect(find.text('sim_note'), findsNothing);
  });
}
