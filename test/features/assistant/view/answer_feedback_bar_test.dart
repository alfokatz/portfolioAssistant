// "Útil" / "No era eso" debajo de cada respuesta (F5a), con tema real y los
// textos en español. Elegir un motivo es lo que manda la respuesta: el aviso
// está antes del toque y después se puede deshacer.
// Correr: flutter test test/features/assistant/view/answer_feedback_bar_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/answer_feedback_choice.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/answer_feedback_bar.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/answer_feedback.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';


void main() {
  Future<void> pump(
    WidgetTester tester, {
    AnswerFeedbackChoice? choice,
    List<AnswerFeedbackRating>? rated,
    List<AnswerFeedbackReason>? reasons,
    VoidCallback? onUndo,
    bool allowSample = true,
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
            onUndoSample: onUndo ?? () {},
            allowSample: allowSample,
          ),
        ),
      ),
    );
  }

  for (final dark in [false, true]) {
    testWidgets('unanswered: two options, no notice (dark: $dark)', (
      tester,
    ) async {
      final rated = <AnswerFeedbackRating>[];
      await pump(tester, rated: rated, dark: dark);
      expect(find.text('Útil'), findsOneWidget);
      expect(find.text('No era eso'), findsOneWidget);
      expect(find.byKey(const Key('feedback_notice')), findsNothing);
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
    expect(find.byKey(const Key('feedback_notice')), findsNothing);
  });

  testWidgets('not it: says what a reason sends, before the tap', (
    tester,
  ) async {
    final reasons = <AnswerFeedbackReason>[];
    await pump(
      tester,
      choice: const AnswerFeedbackChoice(AnswerFeedbackRating.notIt),
      reasons: reasons,
    );
    final notice = find.byKey(const Key('feedback_notice'));
    expect(
      find.text(
        'Al tocar un motivo nos llegan tu pregunta y esta respuesta. Esto '
        'nos ayuda a seguir mejorando a Porty.',
      ),
      findsOneWidget,
    );
    expect(
      tester.getBottomLeft(notice).dy,
      lessThan(tester.getTopLeft(find.text('Muy larga')).dy),
    );
    final title = tester.getTopLeft(find.text('¿Qué pasó?')).dx;
    expect(tester.getTopLeft(find.text('Muy larga')).dx, title);
    expect(tester.getTopLeft(notice).dx, title);
    await tester.tap(find.byKey(const Key('feedback_reason_wrong_data')));
    expect(reasons, [AnswerFeedbackReason.wrongData]);
  });

  testWidgets('import turn: the reason counts but nothing is announced as sent',
      (tester) async {
    await pump(
      tester,
      choice: const AnswerFeedbackChoice(
        AnswerFeedbackRating.notIt,
        reason: AnswerFeedbackReason.tooLong,
      ),
      allowSample: false,
    );
    expect(find.byKey(const Key('feedback_notice')), findsNothing);
    expect(find.text('Gracias, lo tengo en cuenta.'), findsOneWidget);
    expect(find.text('Listo, la mandé al equipo.'), findsNothing);
  });

  testWidgets('once sent: confirmation and undo, no notice', (tester) async {
    var undone = 0;
    await pump(
      tester,
      choice: const AnswerFeedbackChoice(
        AnswerFeedbackRating.notIt,
        reason: AnswerFeedbackReason.notWhatIAsked,
        sampleSent: true,
      ),
      onUndo: () => undone++,
    );
    expect(find.text('Listo, la mandé al equipo.'), findsOneWidget);
    expect(find.byKey(const Key('feedback_notice')), findsNothing);
    await tester.tap(find.byKey(const Key('feedback_undo_sample')));
    expect(undone, 1);
  });
}
