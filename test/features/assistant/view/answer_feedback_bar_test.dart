// "Útil" / "No era eso" debajo de cada respuesta (F5a), con tema real y los
// textos en español. La muestra solo se ofrece detrás del enlace; la barra
// nunca sube nada por sí sola.
// Correr: flutter test test/features/assistant/view/answer_feedback_bar_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/answer_feedback_choice.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/answer_feedback_bar.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/answer_feedback.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';


void main() {
  Future<void> pump(
    WidgetTester tester, {
    AnswerFeedbackChoice? choice,
    List<AnswerFeedbackRating>? rated,
    List<AnswerFeedbackReason>? reasons,
    VoidCallback? onSend,
    bool dark = false,
  }) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: container.read(dark ? themeDataDarkProvider : themeDataLightProvider),
        home: Scaffold(
          body: AnswerFeedbackBar(
            choice: choice,
            onRate: (r) => rated?.add(r),
            onReason: (r) => reasons?.add(r),
            onSendSample: onSend ?? () {},
          ),
        ),
      ),
    );
  }

  for (final dark in [false, true]) {
    testWidgets('unanswered: two options, no sample link (dark: $dark)', (
      tester,
    ) async {
      final rated = <AnswerFeedbackRating>[];
      await pump(tester, rated: rated, dark: dark);
      expect(find.text('Útil'), findsOneWidget);
      expect(find.text('No era eso'), findsOneWidget);
      expect(find.text('Mandar esta respuesta para mejorar a Porty'), findsNothing);
      await tester.tap(find.byKey(const Key('feedback_useful')));
      await tester.tap(find.byKey(const Key('feedback_not_it')));
      expect(rated, [AnswerFeedbackRating.useful, AnswerFeedbackRating.notIt]);
    });
  }

  testWidgets('useful: just thanks', (tester) async {
    await pump(
      tester,
      choice: const AnswerFeedbackChoice(AnswerFeedbackRating.useful),
    );
    expect(find.text('Gracias, lo tengo en cuenta.'), findsOneWidget);
    expect(find.byKey(const Key('feedback_send_sample')), findsNothing);
  });

  testWidgets('not it: optional reasons and the link to the consent sheet',
      (tester) async {
    final reasons = <AnswerFeedbackReason>[];
    var sendTaps = 0;
    await pump(
      tester,
      choice: const AnswerFeedbackChoice(AnswerFeedbackRating.notIt),
      reasons: reasons,
      onSend: () => sendTaps++,
    );
    expect(find.text('¿Qué pasó?'), findsOneWidget);
    expect(find.text('Muy larga'), findsOneWidget);
    await tester.tap(find.byKey(const Key('feedback_reason_wrong_data')));
    expect(reasons, [AnswerFeedbackReason.wrongData]);
    // El enlace solo abre la hoja (callback); no sube nada.
    await tester.tap(find.byKey(const Key('feedback_send_sample')));
    expect(sendTaps, 1);
  });

  testWidgets('not it: the title, the reasons and the link start on the same '
      'line, and the link text is ink, not the accent', (tester) async {
    await pump(
      tester,
      choice: const AnswerFeedbackChoice(AnswerFeedbackRating.notIt),
    );
    final title = tester.getTopLeft(find.text('¿Qué pasó?')).dx;
    expect(tester.getTopLeft(find.text('Muy larga')).dx, title);
    expect(
      tester.getTopLeft(find.text('Mandar esta respuesta para mejorar a Porty')).dx,
      title,
    );
    final link = tester.widget<Text>(
      find.text('Mandar esta respuesta para mejorar a Porty'),
    );
    final colors =
        tester.element(find.byType(AnswerFeedbackBar)).customColors;
    expect(link.style?.color, colors.textPrimary);
    // Los motivos son un Wrap sin aire extra entre renglones.
    expect(tester.widget<Wrap>(find.byType(Wrap)).runSpacing, 0);
  });

  testWidgets('once sent, the link is replaced by the confirmation',
      (tester) async {
    await pump(
      tester,
      choice: const AnswerFeedbackChoice(
        AnswerFeedbackRating.notIt,
        sampleSent: true,
      ),
    );
    expect(find.byKey(const Key('feedback_send_sample')), findsNothing);
    expect(find.text('Listo, la mandé al equipo.'), findsOneWidget);
  });
}
