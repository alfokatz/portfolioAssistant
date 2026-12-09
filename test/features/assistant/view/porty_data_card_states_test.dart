// Tarjetas de la tanda 3a en el chat: en español y en inglés, claro y oscuro.
// Botón de importar (O4: solo cuenta lo que pasó, sin muestra), simulación
// sin acción de compra ni colores de veredicto (O3), y el pie de feedback.
// Correr: flutter test test/features/assistant/view/porty_data_card_states_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_data_card.dart';
import 'package:portfolio_assistant/features/assistant/models/answer_feedback_choice.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/answer_feedback_bar.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/answer_feedback.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_data_card.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/domain/holding_change_simulation.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

void _load(String lang, String country) => Localization.load(
  Locale(lang, country),
  translations: Translations(
    jsonDecode(
          File('assets/translations/$lang-$country.json').readAsStringSync(),
        )
        as Map<String, dynamic>,
  ),
  ignorePluralRules: false,
);

PositionValuation _pos(String t, double value) => PortfolioCalculator.valuate(
  position: Position(
    id: t,
    ticker: t,
    quantity: 10,
    purchasePrice: value / 10,
    purchaseDate: DateTime(2025, 1, 2),
  ),
  currentPrice: value / 10,
);

SimResult get _sim =>
    HoldingChangeSimulator.run(
      SimInputs(
        valuations: [_pos('NVDA', 600), _pos('KO', 400)],
        ticker: 'VOO',
        side: SimSide.add,
        amountUsd: 500,
        priceUsd: 520.1,
        priceAsOf: DateTime(2026, 12, 8),
      ),
    ).result!;

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool dark = false,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(375, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = ProviderContainer();
  addTearDown(c.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: c.read(dark ? themeDataDarkProvider : themeDataLightProvider),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

void main() {
  for (final (lang, country, offer, simTitle) in [
    ('es', 'ES', 'Importar resumen o captura', 'Si sumás VOO'),
    ('en', 'US', 'Import statement or screenshot', 'If you add VOO'),
  ]) {
    group('$lang-$country', () {
      setUp(() => _load(lang, country));

      for (final dark in [false, true]) {
        testWidgets('import offer (dark=$dark): button, no data carried', (
          tester,
        ) async {
          ChatImportOutcome? finished;
          var started = 0;
          await _pump(
            tester,
            PortyDataCardView(
              card: const ImportOfferCard(),
              onAsk: (_) {},
              onImportStarted: () => started++,
              onImportFinished: (o) => finished = o,
            ),
            dark: dark,
            overrides: [
              chatImportLauncherProvider.overrideWithValue(
                (_) async => {'saved': 4, 'capped': false, 'rows': 'SECRET'},
              ),
            ],
          );
          expect(find.text(offer), findsOneWidget);
          await tester.tap(find.byKey(const Key('import_offer_button')));
          await tester.pump();
          expect(started, 1);
          expect(finished?.saved, 4);
          // Solo contadores: el resultado no guarda nada más.
          expect(finished.toString(), isNot(contains('SECRET')));
        });

        testWidgets('simulation card (dark=$dark): no buy action, no verdict '
            'colors, no record-purchase chip', (tester) async {
          await _pump(
            tester,
            PortyDataCardView(
              card: SimulationCard(_sim),
              onAsk: (_) {},
              heldTickers: const ['NVDA', 'KO'],
            ),
            dark: dark,
          );
          expect(find.text(simTitle), findsOneWidget);
          expect(find.textContaining('Registrar'), findsNothing);
          expect(find.textContaining('Log '), findsNothing);
          expect(find.textContaining('Record'), findsNothing);
          expect(find.textContaining('Comprar'), findsNothing);
          expect(find.textContaining('Buy'), findsNothing);
          final colors =
              Theme.of(
                tester.element(find.byType(Scaffold)),
              ).extension<CustomColors>()!;
          for (final t in tester.widgetList<Text>(find.byType(Text))) {
            expect(t.style?.color, isNot(colors.profit));
            expect(t.style?.color, isNot(colors.loss));
          }
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('feedback bar hides "send sample" when not allowed (O4)', (
        tester,
      ) async {
        for (final allow in [true, false]) {
          await _pump(
            tester,
            AnswerFeedbackBar(
              choice: const AnswerFeedbackChoice(AnswerFeedbackRating.notIt),
              onRate: (_) {},
              onReason: (_) {},
              onSendSample: () {},
              allowSample: allow,
            ),
          );
          expect(
            find.byKey(const Key('feedback_send_sample')),
            allow ? findsOneWidget : findsNothing,
          );
        }
      });
    });
  }
}
