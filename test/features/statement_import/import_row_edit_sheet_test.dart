// Corregir una fila importada: Porty dice qué no pudo leer. Correr:
// flutter test test/features/statement_import/import_row_edit_sheet_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_row.dart';
import 'package:portfolio_assistant/features/statement_import/view/import_row_edit_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

void main() {
  setUpAll(() => PortyAvatar.ambientMotion = false);

  Future<void> pump(WidgetTester tester, ImportRow row) async {
    final probe = ProviderContainer();
    await tester.pumpWidget(
      MaterialApp(
        theme: probe.read(themeDataLightProvider),
        home: Scaffold(body: ImportRowEditSheet(row: row)),
      ),
    );
    await tester.pump();
  }

  testWidgets('ticker sin cotización: lo dice primero', (tester) async {
    await pump(
      tester,
      const ImportRow(
        id: 1,
        ticker: 'XYZ',
        quantity: 2,
        quote: QuoteCheck.notFound,
      ),
    );
    expect(find.text('import_edit_porty_ticker'), findsOneWidget);
  });

  testWidgets('sin precio de compra: pide el precio', (tester) async {
    await pump(
      tester,
      ImportRow(
        id: 1,
        ticker: 'AAPL',
        quantity: 2,
        purchaseDate: DateTime(2024, 2, 23),
        quote: QuoteCheck.found,
      ),
    );
    expect(find.text('import_edit_porty_price'), findsOneWidget);
  });

  testWidgets('con todo leído: pide revisar', (tester) async {
    await pump(
      tester,
      ImportRow(
        id: 1,
        ticker: 'AAPL',
        name: 'Apple',
        quantity: 2,
        purchasePrice: 150,
        purchaseDate: DateTime(2025, 3, 1),
        quote: QuoteCheck.found,
      ),
    );
    expect(find.text('import_edit_porty_review'), findsOneWidget);
    expect(find.text('AAPL · Apple'), findsOneWidget);
  });

  testWidgets('cambiar la fecha trae el precio de ese día y recalcula las '
      'acciones', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    addTearDown(tester.view.reset);
    ImportRow? saved;
    final asked = <DateTime?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ProviderContainer().read(themeDataLightProvider),
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed:
                      () => ImportRowEditSheet.show(
                        context,
                        row: ImportRow(
                          id: 1,
                          ticker: 'VOO',
                          quantity: 1.0711683,
                          amount: 500,
                          amountKind: AmountKind.invested,
                          quantityFromAmount: true,
                          purchasePrice: 466.78,
                          closeOnDate: 466.78,
                          priceFromDate: true,
                          purchaseDate: DateTime(2024, 2, 23),
                          quote: QuoteCheck.found,
                        ),
                        quote: (r) async {
                          asked.add(r.purchaseDate);
                          return r.copyWith(
                            purchasePrice: 400.0,
                            closeOnDate: 400.0,
                            quantity: 1.25,
                          );
                        },
                        onSave: (r) => saved = r,
                      ),
                  child: const Text('abrir'),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('500'), findsOneWidget);
    expect(find.text('466.78'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.calendar_today_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(asked.single, DateTime(2024, 2, 5));
    expect(find.text('400'), findsOneWidget);
    expect(find.text('466.78'), findsNothing);

    await tester.tap(find.text('import_edit_save'));
    await tester.pumpAndSettle();
    expect(saved!.purchaseDate, DateTime(2024, 2, 5));
    expect(saved!.purchasePrice, 400);
    expect(saved!.amount, 500);
    expect(saved!.priceFromDate, isTrue);
  });
}
