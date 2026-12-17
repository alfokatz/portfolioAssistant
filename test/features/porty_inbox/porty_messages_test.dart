// Mensajes de Porty en la bandeja: el notifier (leer, sacar, "¿Te sirvió?"),
// la fila en la Home (van antes que los insights, tope de 3) y el detalle
// con "de dónde sale". Repositorio falso a mano, tema real claro y oscuro,
// 375 de ancho y textos en español.
// Correr con: flutter test test/features/porty_inbox/porty_messages_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/savings_plan_calculator.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/features/goals/data/goals_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/notifications/providers/price_alerts_provider.dart';
import 'package:portfolio_assistant/features/watchlist/providers/watchlist_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insight.dart';
import 'package:portfolio_assistant/features/porty_inbox/nav/porty_message_router.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_messages_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/view/porty_inbox_section.dart';
import 'package:portfolio_assistant/features/porty_inbox/view/porty_message_screen.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../../helpers/load_spanish_translations.dart';
import '../porty_agent/fakes/porty_agent_fakes.dart';

class _Goals extends GoalsNotifier {
  _Goals(List<UserGoal> goals) : super(GoalsRepository(client: () => null)) {
    state = GoalsState(goals: goals, loaded: true);
  }
}

/// Los chips leen la lista de seguimiento y las alertas (para validar el
/// ticker); acá no se prueban: vacíos y sin Supabase.
class _NoWatchlist extends StateNotifier<WatchlistState>
    implements WatchlistNotifier {
  _NoWatchlist() : super(const WatchlistState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAlerts extends StateNotifier<PriceAlertsState>
    implements PriceAlertsNotifier {
  _NoAlerts() : super(const PriceAlertsState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UserGoal _userGoal(String label) => UserGoal(
  id: 'g1',
  label: label,
  type: GoalType.purchase,
  targetAmount: 20000,
  targetDate: DateTime(2030, 1, 1),
  snapshot: GoalPlanSnapshot(
    inputs: SavingsPlanInputs(
      targetAmount: 20000,
      months: 36,
      currentAmount: 0,
      risk: RiskTolerance.moderate,
      startDate: DateTime(2026, 6, 1),
    ),
  ),
  status: GoalStatus.active,
  createdAt: DateTime(2026, 6, 1),
);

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

PortyMessage _message(
  String id, {
  String title = 'Cómo cerró tu semana',
  String? question = '¿Por qué se movió NVDA?',
  List<PortyFact> facts = const [],
  DateTime? readAt,
  String? feedback,
}) => PortyMessage(
  id: id,
  kind: PortyMessageKind.followup,
  title: title,
  body: 'NVDA cerró la semana en USD 142,30.',
  question: question,
  facts: facts,
  createdAt: DateTime.utc(2026, 12, 8, 12),
  readAt: readAt,
  feedback: feedback,
);

final _fact = PortyFact(
  id: 'f1',
  label: 'Precio de NVDA',
  value: 142.3,
  unit: 'usd',
  asOf: DateTime.utc(2026, 12, 8, 20),
  source: 'yahoo',
);

const _concentration = PortyInsight(
  kind: PortyInsightKind.concentration,
  subject: 'NVDA',
  tone: PortyInsightTone.neutral,
  score: 70,
  ticker: 'NVDA',
  numbers: {'weight': 45},
);

const _goal = PortyInsight(
  kind: PortyInsightKind.goalBehind,
  subject: 'g1',
  tone: PortyInsightTone.attention,
  score: 80,
  goalLabel: 'Viaje',
  numbers: {'required': 320, 'planned': 250},
);

ThemeData _theme(bool dark) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c.read(dark ? themeDataDarkProvider : themeDataLightProvider);
}

void main() {
  setUpAll(() async {
    loadSpanishTranslations();
    await initializeDateFormatting('es');
    PortyAvatar.ambientMotion = false;
  });
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  group('PortyMessagesNotifier', () {
    PortyMessagesNotifier build(FakeAgentRepo repo, {bool enabled = true}) =>
        PortyMessagesNotifier(repo, () async => enabled);

    test('load fills the list; with the flag off it asks nothing', () async {
      final repo = FakeAgentRepo([])..messages = [_message('a')];
      final on = build(repo);
      await on.load();
      expect(on.state.messages, hasLength(1));
      expect(on.state.unread, hasLength(1));

      final off = build(
        FakeAgentRepo([])..failWith = const PortyAgentRequestFailed(),
        enabled: false,
      );
      await off.load();
      expect(off.state.loaded, isTrue);
      expect(off.state.loadFailed, isFalse);
      expect(off.state.messages, isEmpty);
    });

    test('a failed load is a flag', () async {
      final n = build(
        FakeAgentRepo([])..failWith = const PortyAgentRequestFailed(),
      );
      await n.load();
      expect(n.state.loadFailed, isTrue);
    });

    test('markRead marks locally and on the server once', () async {
      final repo = FakeAgentRepo([])..messages = [_message('a')];
      final n = build(repo);
      await n.load();
      await n.markRead('a');
      await n.markRead('a');
      expect(n.state.unread, isEmpty);
      expect(repo.marked, [('a', PortyMessageAction.read)]);
    });

    test('dismiss removes it; if the server fails it comes back', () async {
      final repo = FakeAgentRepo([])..messages = [_message('a'), _message('b')];
      final n = build(repo);
      await n.load();
      await n.dismiss('a');
      expect(n.state.messages.map((m) => m.id), ['b']);
      repo.failWith = const PortyAgentRequestFailed();
      await expectLater(
        n.dismiss('b'),
        throwsA(isA<PortyAgentRequestFailed>()),
      );
      expect(n.state.messages.map((m) => m.id), ['b']);
    });

    test(
      'rate stores the feedback; a failure throws and keeps it empty',
      () async {
        final repo = FakeAgentRepo([])..messages = [_message('a')];
        final n = build(repo);
        await n.load();
        repo.failWith = const PortyAgentRequestFailed();
        await expectLater(
          n.rate('a', useful: true),
          throwsA(isA<PortyAgentRequestFailed>()),
        );
        expect(n.state.messages.single.feedback, isNull);
        repo.failWith = null;
        await n.rate('a', useful: false);
        expect(n.state.messages.single.feedback, 'not_useful');
        expect(repo.marked.last, ('a', PortyMessageAction.notUseful));
      },
    );

    test('find falls back to the server for a message from a push', () async {
      final repo = FakeAgentRepo([])..messages = [_message('x')];
      final n = build(repo);
      expect((await n.find('x'))?.id, 'x');
      expect(await n.find('nope'), isNull);
      expect(n.state.messages.map((m) => m.id), ['x']);
    });
  });

  group('PortyInboxSection with messages', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      required List<PortyMessage> messages,
      List<PortyInsight> insights = const [],
      bool dark = false,
      FakeAgentRepo? repo,
    }) async {
      await tester.binding.setSurfaceSize(const Size(375, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fake = repo ?? (FakeAgentRepo([])..messages = messages);
      final container = ProviderContainer(
        overrides: [
          subscriptionProvider.overrideWith((ref) => _Subscription()),
          portyAgentRepositoryProvider.overrideWithValue(fake),
          portyFollowupsEnabledProvider.overrideWith((ref) async => true),
          portyAllInsightsProvider.overrideWith((ref) => insights),
        ],
      );
      addTearDown(container.dispose);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder:
                (_, _) => const Scaffold(
                  body: SingleChildScrollView(child: PortyInboxSection()),
                ),
          ),
          GoRoute(
            name: PortyMessageRouter.routeName,
            path: PortyMessageRouter.path,
            builder:
                (_, s) =>
                    Scaffold(body: Text('detalle:${s.pathParameters['id']}')),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            theme: _theme(dark),
            locale: const Locale('es', 'ES'),
            supportedLocales: const [Locale('es', 'ES')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return container;
    }

    for (final dark in [false, true]) {
      testWidgets('unread messages go before the insights, 3 in total '
          '(${dark ? 'dark' : 'light'}, 375)', (tester) async {
        await pump(
          tester,
          dark: dark,
          messages: [_message('a'), _message('b', title: 'Resultados de MELI')],
          insights: const [_goal, _concentration],
        );
        expect(find.text('Hoy te marco 3 cosas'), findsOneWidget);
        expect(find.text('Cómo cerró tu semana'), findsOneWidget);
        expect(find.text('Resultados de MELI'), findsOneWidget);
        // Tope de 3: de los dos insights entra solo el primero.
        expect(find.byType(Dismissible), findsNWidgets(3));
        final titleY = tester.getTopLeft(find.text('Cómo cerró tu semana')).dy;
        final insightY =
            tester.getTopLeft(find.textContaining('Viaje').first).dy;
        expect(titleY, lessThan(insightY));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('read messages are not shown; with nothing there is no row', (
      tester,
    ) async {
      await pump(
        tester,
        messages: [_message('a', readAt: DateTime.utc(2026, 12, 9))],
      );
      expect(find.byType(PortyInboxSection), findsOneWidget);
      expect(tester.getSize(find.byType(PortyInboxSection)).height, 0);
    });

    testWidgets('tapping a message opens its detail by id', (tester) async {
      await pump(tester, messages: [_message('abc')]);
      await tester.tap(find.text('Cómo cerró tu semana'));
      await tester.pumpAndSettle();
      expect(find.text('detalle:abc'), findsOneWidget);
    });

    testWidgets('swiping a message takes it out of the inbox', (tester) async {
      final repo = FakeAgentRepo([])..messages = [_message('a')];
      await pump(tester, messages: const [], repo: repo);
      await tester.drag(
        find.text('Cómo cerró tu semana'),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();
      expect(repo.marked, [('a', PortyMessageAction.dismiss)]);
      expect(find.text('Cómo cerró tu semana'), findsNothing);
    });
  });

  group('PortyMessageScreen', () {
    final opened = <Uri>[];
    setUp(opened.clear);

    Future<(ProviderContainer, FakeAgentRepo)> pump(
      WidgetTester tester,
      FakeAgentRepo repo, {
      String id = 'a',
      bool dark = false,
      List<Override> extra = const [],
    }) async {
      await tester.binding.setSurfaceSize(const Size(375, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = ProviderContainer(
        overrides: [
          subscriptionProvider.overrideWith((ref) => _Subscription()),
          portyAgentRepositoryProvider.overrideWithValue(repo),
          portyFollowupsEnabledProvider.overrideWith((ref) async => true),
          whyMovedLinkOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
          ...extra,
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: _theme(dark),
            locale: const Locale('es', 'ES'),
            supportedLocales: const [Locale('es', 'ES')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: PortyMessageScreen(messageId: id),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      return (container, repo);
    }

    for (final dark in [false, true]) {
      testWidgets('shows the text, where each number comes from and marks it '
          'read (${dark ? 'dark' : 'light'}, 375)', (tester) async {
        final repo = FakeAgentRepo([])
          ..messages = [
            _message('a', facts: [_fact]),
          ];
        await pump(tester, repo, dark: dark);
        expect(find.text('Cómo cerró tu semana'), findsOneWidget);
        expect(find.textContaining('USD 142,30'), findsOneWidget);
        expect(find.text('De dónde sale'), findsOneWidget);
        expect(find.text('Precio de NVDA'), findsOneWidget);
        expect(find.textContaining('yahoo'), findsOneWidget);
        expect(find.text('Preguntale a Porty'), findsOneWidget);
        expect(find.textContaining('no una recomendación'), findsOneWidget);
        expect(repo.marked, [('a', PortyMessageAction.read)]);
        expect(tester.takeException(), isNull);
      });
    }

    // B6: el aviso de ritmo de aportes. El texto del servidor trae su propia
    // pregunta; la pantalla arma `goal_pace_inbox` con los datos y el nombre
    // de la meta buscado en el teléfono (nunca viaja en el mensaje).
    PortyMessage goalPace() =>
        PortyMessage.fromRow({
          'id': 'a',
          'kind': 'heartbeat',
          'title': 'Tu meta, hoy',
          'body':
              'Cambió el ritmo de aportes de tu meta. ¿Querés ver el detalle?',
          'created_at': '2026-12-09T15:00:00Z',
          'variant': 'goal_pace',
          'question': '¿Querés ver cómo impacta en tu meta?',
          'facts': [
            {
              'id': 'f1',
              'label': 'Aportado en las últimas 4 semanas',
              'value': 150,
              'unit': 'usd',
              'private': true,
            },
            {
              'id': 'f2',
              'label': 'Necesario en el mismo período',
              'value': 400,
              'unit': 'usd',
              'private': true,
            },
          ],
          'chips': [
            {
              'kind': 'sheet',
              'sheet': 'goal_contribution',
              'prefill': {'goal_id': 'g1'},
              'label_key': 'next_step_sheet_goal_contribution',
            },
          ],
        })!;

    test(
      'goal_pace: the row keeps its variant and the goal id of the chip',
      () {
        final m = goalPace();
        expect(m.isGoalPace, isTrue);
        expect(m.goalPaceGoalId, 'g1');
        expect(m.goalPaceAmounts, (done: 150.0, needed: 400.0));
      },
    );

    for (final dark in [false, true]) {
      for (final (label, goals, expected) in <(String, List<UserGoal>, String)>[
        ('known goal', [_userGoal('Casa')], 'para Casa; la meta necesita'),
        ('deleted goal', <UserGoal>[], 'para tu meta; la meta necesita'),
      ]) {
        testWidgets('goal_pace ($label): sentence with amounts, no repeated '
            'question (${dark ? 'dark' : 'light'})', (tester) async {
          final repo = FakeAgentRepo([])..messages = [goalPace()];
          await pump(
            tester,
            repo,
            dark: dark,
            extra: [
              goalsProvider.overrideWith((ref) => _Goals(goals)),
              goalHoldingsProvider.overrideWithValue(const {}),
              watchlistProvider.overrideWith((ref) => _NoWatchlist()),
              priceAlertsProvider.overrideWith((ref) => _NoAlerts()),
            ],
          );
          expect(
            find.textContaining('aportaste \$150.00 $expected'),
            findsOneWidget,
          );
          expect(
            find.textContaining('\$400.00 en el mismo período'),
            findsOneWidget,
          );
          // El texto del servidor (con su pregunta) no se muestra.
          expect(find.textContaining('¿Querés ver el detalle?'), findsNothing);
          expect(find.textContaining('atrasad'), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }

    PortyMessage whyMoved({bool aiOrdered = false, int n = 2}) => PortyMessage(
      id: 'a',
      kind: PortyMessageKind.heartbeat,
      title: 'NVDA hoy',
      body: 'NVDA bajó 6,1 % hoy.',
      createdAt: DateTime.utc(2026, 12, 9, 15),
      variant: 'why_moved',
      aiOrdered: aiOrdered,
      facts: [
        PortyFact(
          id: 'f1',
          label: 'NVDA change',
          value: 6.1,
          unit: 'pct',
          asOf: DateTime.utc(2026, 12, 9),
          ticker: 'NVDA',
        ),
      ],
      headlines: [
        for (var i = 0; i < n; i++)
          PortyHeadline(
            id: 'h$i',
            title: 'Titular número $i',
            source: 'Reuters',
            url: Uri.parse('https://example.com/$i'),
            publishedAt: DateTime.utc(2026, 12, 9, 14, 32),
          ),
      ],
    );

    for (final dark in [false, true]) {
      testWidgets('why_moved: quoted headlines with outlet, link opens outside '
          '(${dark ? 'dark' : 'light'}, 375)', (tester) async {
        final repo = FakeAgentRepo([])..messages = [whyMoved()];
        await pump(tester, repo, dark: dark);
        expect(find.textContaining('Según Reuters'), findsNWidgets(2));
        expect(find.textContaining('«Titular número 0»'), findsOneWidget);
        expect(find.textContaining('No podemos confirmar'), findsOneWidget);
        expect(find.textContaining('Titulares de terceros'), findsOneWidget);
        // Sin orden del modelo no hay rótulo de marca.
        expect(find.text('Ordenado por Porty'), findsNothing);
        await tester.ensureVisible(find.text('Abrir la nota en Reuters').first);
        await tester.tap(find.text('Abrir la nota en Reuters').first);
        await tester.pump();
        expect(opened, [Uri.parse('https://example.com/0')]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('why_moved: model-ordered shows "Ordenado por Porty", never '
        'the word IA', (tester) async {
      final repo = FakeAgentRepo([])..messages = [whyMoved(aiOrdered: true)];
      await pump(tester, repo);
      expect(find.text('Ordenado por Porty'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\bIA\b')), findsNothing);
    });

    testWidgets('why_moved without headlines says so, with no causes', (
      tester,
    ) async {
      final repo = FakeAgentRepo([])..messages = [whyMoved(n: 0)];
      await pump(tester, repo);
      expect(find.textContaining('No encontramos un titular'), findsOneWidget);
      expect(find.textContaining('Según'), findsNothing);
    });

    test('PortyMessage.fromRow keeps only https headlines, max 3, and '
        'ignores unknown variants', () {
      Map<String, dynamic> row(Object? variant, List<Object?> headlines) => {
        'id': 'a',
        'kind': 'heartbeat',
        'title': 't',
        'body': 'b',
        'created_at': '2026-12-09T15:00:00Z',
        'variant': variant,
        'headlines': headlines,
        'ai_ordered': true,
      };
      Map<String, Object?> h(String id, String url) => {
        'id': id,
        'title': 'T$id',
        'source': 'Reuters',
        'url': url,
        'published_at': '2026-12-09T14:32:00Z',
      };
      final m =
          PortyMessage.fromRow(
            row('why_moved', [
              h('h1', 'https://a.com/1'),
              h('h2', 'http://a.com/2'),
              h('h3', 'https://a.com/3'),
              h('h4', 'https://a.com/4'),
              h('h5', 'https://a.com/5'),
            ]),
          )!;
      expect(m.isWhyMoved, isTrue);
      expect(m.aiOrdered, isTrue);
      expect(m.headlines.map((x) => x.id), ['h1', 'h3']);
      final other =
          PortyMessage.fromRow(row('other', [h('h1', 'https://a.com')]))!;
      expect(other.variant, isNull);
      expect(other.headlines, isEmpty);
    });

    testWidgets('without question there is no ask button; without facts no '
        'source section', (tester) async {
      final repo = FakeAgentRepo([])
        ..messages = [_message('a', question: null)];
      await pump(tester, repo);
      expect(find.text('Preguntale a Porty'), findsNothing);
      expect(find.text('De dónde sale'), findsNothing);
    });

    testWidgets('"¿Te sirvió?" sends the rating and then thanks', (
      tester,
    ) async {
      final repo = FakeAgentRepo([])..messages = [_message('a')];
      await pump(tester, repo);
      await tester.ensureVisible(find.text('Sí'));
      await tester.tap(find.text('Sí'));
      await tester.pump();
      expect(repo.marked.last, ('a', PortyMessageAction.useful));
      expect(find.text('Gracias, lo tengo en cuenta.'), findsOneWidget);
      expect(find.text('Sí'), findsNothing);
    });

    testWidgets('a message that is gone says so', (tester) async {
      await pump(tester, FakeAgentRepo([]), id: 'nope');
      expect(find.text('Ese mensaje ya no está'), findsOneWidget);
    });

    testWidgets('a failure offers to retry', (tester) async {
      final repo = FakeAgentRepo([])
        ..failWith = const PortyAgentRequestFailed();
      await pump(tester, repo);
      expect(find.text('No pude abrir el mensaje'), findsOneWidget);
      repo.failWith = null;
      repo.messages = [_message('a')];
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Cómo cerró tu semana'), findsOneWidget);
    });
  });

  group('PortyFactFormat', () {
    test('formats by unit', () {
      PortyFact f(Object v, String? unit) =>
          PortyFact(id: 'x', label: 'x', value: v, unit: unit);
      expect(PortyFactFormat.value(f('hoy', null)), 'hoy');
      expect(PortyFactFormat.value(f(12.5, 'pct')), '+12.5%');
      expect(PortyFactFormat.value(f(3, 'shares')), '3');
    });
  });
}
