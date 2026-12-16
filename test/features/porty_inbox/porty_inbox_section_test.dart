// La bandeja de Porty en la Home: sin nada no ocupa lugar; con insights,
// la frase de Porty, una fila por cada uno y deslizar para ocultar. Sin
// traducciones cargadas, los textos son claves.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insight.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/view/porty_inbox_section.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription()
    : super(
        const SubscriptionState(
          tier: SubscriptionTier.free,
          queriesUsed: 0,
          queriesLimit: 20,
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _concentration = PortyInsight(
  kind: PortyInsightKind.concentration,
  subject: 'NVDA',
  tone: PortyInsightTone.neutral,
  score: 70,
  ticker: 'NVDA',
  numbers: {'weight': 45},
);

const _alert = PortyInsight(
  kind: PortyInsightKind.alertNear,
  subject: 'a1',
  tone: PortyInsightTone.neutral,
  score: 60,
  ticker: 'NVDA',
  numbers: {'price': 178.4, 'target': 180, 'distance': 0.9},
);

const _goal = PortyInsight(
  kind: PortyInsightKind.goalBehind,
  subject: 'g1',
  tone: PortyInsightTone.attention,
  score: 80,
  goalLabel: 'Viaje',
  numbers: {'required': 320, 'planned': 250},
);

void main() {
  setUpAll(() => PortyAvatar.ambientMotion = false);
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  Future<ProviderContainer> pump(
    WidgetTester tester,
    List<PortyInsight> insights, {
    Brightness brightness = Brightness.light,
    Widget child = const PortyInboxSection(),
  }) async {
    tester.view.physicalSize = const Size(375, 667) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final themes = ProviderContainer();
    final theme = themes.read(
      brightness == Brightness.light
          ? themeDataLightProvider
          : themeDataDarkProvider,
    );
    themes.dispose();
    final container = ProviderContainer(
      overrides: [
        subscriptionProvider.overrideWith((ref) => _Subscription()),
        portyAllInsightsProvider.overrideWith((ref) {
          final hidden = ref.watch(portyInboxHiddenProvider);
          return [
            for (final i in insights)
              if (!hidden.containsKey(i.id)) i,
          ];
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  group('PortyInboxSection', () {
    testWidgets('with nothing to mark it takes no space', (tester) async {
      await pump(tester, const []);
      expect(find.byType(PortySays), findsNothing);
      expect(tester.getSize(find.byType(PortyInboxSection)).height, 0);
    });

    for (final brightness in Brightness.values) {
      testWidgets('with insights: what Porty says and one row each '
          '(${brightness.name}, iPhone SE)', (tester) async {
        await pump(tester, const [_goal, _alert], brightness: brightness);
        expect(find.text('porty_inbox_title_many'), findsOneWidget);
        expect(find.text('porty_inbox_goal_behind_title'), findsOneWidget);
        expect(find.text('porty_inbox_alert_near_title'), findsOneWidget);
        // Algo pide atención: Porty preocupado.
        expect(
          tester.widget<PortySays>(find.byType(PortySays)).mood,
          PortyAvatarState.concerned,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('swiping a row hides it for a week', (tester) async {
      final container = await pump(tester, const [_goal, _alert]);
      await tester.drag(
        find.text('porty_inbox_alert_near_title'),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('porty_inbox_alert_near_title'), findsNothing);
      expect(find.text('porty_inbox_title_one'), findsOneWidget);
      expect(container.read(portyInboxHiddenProvider.notifier).activeIds, {
        'alertNear:a1',
      });
    });

    testWidgets('with the today card on screen it takes no space', (
      tester,
    ) async {
      await pump(tester, const [
        _goal,
      ], child: const PortyInboxSection(standalone: false));
      expect(find.text('porty_inbox_goal_behind_title'), findsNothing);
      expect(tester.getSize(find.byType(PortyInboxSection)).height, 0);
    });
  });

  group('PortyInboxEmbedded (al pie de "Hoy en tu cartera")', () {
    testWidgets('with nothing to mark it takes no space', (tester) async {
      await pump(tester, const [], child: const PortyInboxEmbedded());
      expect(tester.getSize(find.byType(PortyInboxEmbedded)).height, 0);
    });

    for (final brightness in Brightness.values) {
      testWidgets('one line of title and one row each, without its own '
          'Porty (${brightness.name}, iPhone SE)', (tester) async {
        await pump(
          tester,
          const [_goal, _alert],
          brightness: brightness,
          child: const PortyInboxEmbedded(),
        );
        expect(find.text('porty_inbox_also_many'), findsOneWidget);
        expect(find.text('porty_inbox_goal_behind_title'), findsOneWidget);
        expect(find.text('porty_inbox_alert_near_title'), findsOneWidget);
        expect(find.byType(PortySays), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('swiping a row hides it here too', (tester) async {
      await pump(tester, const [
        _goal,
        _alert,
      ], child: const PortyInboxEmbedded());
      await tester.drag(
        find.text('porty_inbox_alert_near_title'),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('porty_inbox_alert_near_title'), findsNothing);
      expect(find.text('porty_inbox_also_one'), findsOneWidget);
    });
  });

  group('lo que se repite va en Insights', () {
    testWidgets('the Home leaves out concentration, drift and deep losses', (
      tester,
    ) async {
      await pump(tester, const [_goal, _concentration]);
      expect(find.text('porty_inbox_title_one'), findsOneWidget);
      expect(find.text('porty_inbox_goal_behind_title'), findsOneWidget);
      expect(find.text('porty_inbox_concentration_title'), findsNothing);
    });

    for (final brightness in Brightness.values) {
      testWidgets('Insights shows only those (${brightness.name})', (
        tester,
      ) async {
        await pump(
          tester,
          const [_goal, _concentration],
          brightness: brightness,
          child: const PortyInboxSection(scope: PortyInboxScope.standing),
        );
        expect(find.text('porty_inbox_standing_title_one'), findsOneWidget);
        expect(find.text('porty_inbox_concentration_title'), findsOneWidget);
        expect(find.text('porty_inbox_goal_behind_title'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
