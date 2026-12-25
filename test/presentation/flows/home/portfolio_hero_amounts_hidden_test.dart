// El ojito del total en la Home: oculta los montos de tu plata (total y
// variación en plata, también al recorrer el gráfico); el % sigue a la vista.
// La preferencia se guarda en el teléfono.
// Correr: flutter test test/presentation/flows/home/portfolio_hero_amounts_hidden_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/features/display_currency/domain/display_currency.dart';
import 'package:portfolio_assistant/features/display_currency/domain/display_money.dart';
import 'package:portfolio_assistant/features/display_currency/providers/display_currency_provider.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/flows/home/models/chart_time_range.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/portfolio_hero_section.dart';
import 'package:portfolio_assistant/presentation/shared/charts/portfolio_area_line_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _summary = PortfolioSummary(
  totalValue: 1200,
  totalCostBasis: 1100,
  totalPnlAbsolute: 100,
  totalPnlPercent: 9.1,
  valuations: [],
);

final _daily = [
  for (var i = 0; i < 11; i++)
    PortfolioHistoryPoint(
      date: DateTime(2026, 9, 1 + i),
      totalValue: 1000 + 20.0 * i,
      totalCostBasis: 1000,
    ),
];

/// El encabezado leyendo el modo oculto del provider real, como la Home.
class _Hero extends ConsumerWidget {
  const _Hero();

  @override
  Widget build(BuildContext context, WidgetRef ref) => PortfolioHeroSection(
    summary: _summary,
    history: _daily,
    periodPnlAbsolute: 100,
    periodPnlPercent: 10,
    selectedRange: ChartTimeRange.m1,
    onRangeSelected: (_) {},
    money: ref.watch(displayMoneyProvider),
    onToggleAmounts: () => ref.read(amountsHiddenProvider.notifier).toggle(),
  );
}

Future<SharedPreferences> _pump(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(sp)],
      child: MaterialApp(
        theme: ProviderContainer().read(themeDataLightProvider),
        home: const Scaffold(body: SingleChildScrollView(child: _Hero())),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  return sp;
}

void main() {
  testWidgets('tocar el ojito oculta el total y la variación en plata; el % '
      'queda; tocarlo de nuevo los muestra', (tester) async {
    final sp = await _pump(tester);
    expect(find.text('\$1,200.00'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-amounts-eye')));
    // Termina el crossfade de SkeletonText.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('\$1,200.00'), findsNothing);
    expect(find.text('+\$100.00'), findsNothing);
    expect(find.text(DisplayMoney.masked), findsNWidgets(2));
    expect(find.text('+10.0%'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    expect(sp.getBool(settingsAmountsHiddenKey), isTrue);

    await tester.tap(find.byKey(const Key('home-amounts-eye')));
    // Termina el crossfade de SkeletonText.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('\$1,200.00'), findsOneWidget);
    expect(sp.getBool(settingsAmountsHiddenKey), isFalse);
  });

  testWidgets('oculto al abrir si así quedó; recorrer el gráfico no muestra '
      'el valor del día', (tester) async {
    await _pump(tester, prefs: {settingsAmountsHiddenKey: true});
    expect(find.text(DisplayMoney.masked), findsNWidgets(2));
    final chart = tester.getRect(find.byType(PortfolioAreaLineChart));
    final gesture = await tester.startGesture(chart.center);
    await tester.pump();
    expect(find.textContaining('\$1,'), findsNothing);
    expect(find.text(DisplayMoney.masked), findsNWidgets(2));
    await gesture.up();
  });

  test('DisplayMoney oculto: igual moneda y cambio, montos tapados', () {
    const uyu = DisplayMoney(DisplayCurrency.uyu, 40);
    final hidden = uyu.withHidden(true);
    expect(hidden.money(10), DisplayMoney.masked);
    expect(hidden.signedMoney(-10), DisplayMoney.masked);
    expect(hidden == uyu, isFalse);
    expect(hidden.withHidden(false), uyu);
    expect(uyu.withHidden(false), same(uyu));
  });
}
