// La hoja "Crear alerta" con Porty: dice lo que va a vigilar mientras la
// armás, con tema real (claro y oscuro) y los textos en español.
// Correr: flutter test test/features/notifications/create_price_alert_sheet_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/notifications/view/create_price_alert_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

import '../../helpers/load_spanish_translations.dart';

Future<void> _pump(WidgetTester tester, {required bool dark}) async {
  tester.view.physicalSize = const Size(375, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final themes = ProviderContainer();
  addTearDown(themes.dispose);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: themes.read(
          dark ? themeDataDarkProvider : themeDataLightProvider,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: CreatePriceAlertSheet(symbol: 'MA', currentPrice: 640.16),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    loadSpanishTranslations();
    // La cara de Porty no se anima sola: pumpAndSettle termina.
    PortyAvatar.ambientMotion = false;
  });

  for (final dark in [false, true]) {
    testWidgets('Porty dice lo que va a vigilar y sigue al campo '
        '(dark: $dark)', (tester) async {
      await _pump(tester, dark: dark);

      expect(find.byType(PortySays), findsOneWidget);
      // Arranca con la sugerencia de +5 % y el precio de ahora abajo.
      expect(find.textContaining('Te aviso si MA sube a \$'), findsOneWidget);
      expect(find.text('Ahora MA está en \$640.16.'), findsOneWidget);

      // Cambiar el modo cambia la frase.
      await tester.tap(find.text('Baja a'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Te aviso si MA baja a \$'), findsOneWidget);

      // Lo que escribís es lo que Porty dice.
      await tester.enterText(find.byKey(const Key('price_alert_input')), '600');
      await tester.pumpAndSettle();
      expect(find.text('Te aviso si MA baja a \$600.00.'), findsOneWidget);

      // Sin número, pregunta.
      await tester.enterText(find.byKey(const Key('price_alert_input')), '');
      await tester.pumpAndSettle();
      expect(
        find.text('¿A qué precio querés que te avise de MA?'),
        findsOneWidget,
      );

      // Por porcentaje: "baja 5 % desde hoy" por default.
      await tester.tap(find.text('Se mueve'));
      await tester.pumpAndSettle();
      expect(find.text('Te aviso si MA baja 5% desde hoy.'), findsOneWidget);

      expect(find.text('Avisame cada vez que cruce'), findsOneWidget);
      expect(find.text('Crear alerta'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
