// Reconocer lo tocado en el widget solo con los datos del usuario de ahora.
// Correr: flutter test test/features/home_widget/domain
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_insight_copy.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_questions.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_snapshot.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_tap_resolver.dart';

String _ref(
  WidgetQuestionTemplate t,
  Map<String, String> args, {
  bool hidden = false,
}) => WidgetQuestionDraft(
  template: t,
  source: WidgetQuestionSource.novelty,
  subject: '',
  args: args,
).ref(hidden: hidden);

void main() {
  const resolver = WidgetTapResolver(
    tickers: ['AAA', 'BBB'],
    biggestTicker: 'BBB',
    goalLabels: ['Casa'],
    insights: [
      WidgetInsightInput(
        id: 'goalBehind:1',
        kind: WidgetInsightKind.goalBehind,
        score: 1,
        goalLabel: 'Viaje',
      ),
    ],
  );

  test('questions: own tickers, goals and profile; nothing foreign', () {
    const biggest = WidgetQuestionTemplate.biggest;
    const goal = WidgetQuestionTemplate.goalProgress;
    expect(
      resolver.question(biggest, _ref(biggest, {'ticker': 'BBB'}))?.args,
      {'ticker': 'BBB'},
    );
    expect(
      resolver.question(goal, _ref(goal, {'goal': 'Viaje'}))?.args,
      {'goal': 'Viaje'},
    );
    const profile = WidgetQuestionTemplate.profile;
    expect(
      resolver.question(profile, _ref(profile, {'risk': 'moderate'}))?.args,
      {'risk': 'moderate'},
    );
    expect(
      resolver.question(biggest, _ref(biggest, {'ticker': 'ZZZ'})),
      isNull,
    );
    // El ref de otra plantilla no vale.
    expect(resolver.question(goal, _ref(biggest, {'ticker': 'BBB'})), isNull);
  });

  test('hidden question only when the user has something to ask about', () {
    for (final t in [
      WidgetQuestionTemplate.biggest,
      WidgetQuestionTemplate.goalProgress,
    ]) {
      final ref = _ref(t, const {}, hidden: true);
      expect(resolver.question(t, ref)?.hidden, isTrue);
      expect(const WidgetTapResolver().question(t, ref), isNull);
    }
  });

  test('rows: position, insight, and none for a foreign id', () {
    final mover = resolver.item(
      WidgetFeedKind.mover,
      WidgetTapResolver.feedId('mover', 'AAA'),
    );
    expect((mover! as WidgetTapTicker).ticker, 'AAA');
    final insight = resolver.item(
      WidgetFeedKind.insight,
      WidgetTapResolver.feedId('insight', 'goalBehind:1'),
    );
    expect((insight! as WidgetTapInsight).insight.goalLabel, 'Viaje');
    expect(resolver.item(WidgetFeedKind.mover, '00000000'), isNull);
    expect(resolver.item(null, null), isNull);
  });
}
