// La pregunta de aporte detectado de la apertura del chat (B6.2, H13c):
// solo con el flag y con la meta en el teléfono; las dos respuestas pesan
// igual; "Registrar aporte" abre la hoja SIN guardar; "No fue un aporte" no
// vuelve; ignorarla no guarda nada.
// Correr: flutter test test/features/assistant/view/goal_contribution_ask_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/savings_plan_calculator.dart';
import 'package:portfolio_assistant/features/assistant/providers/goal_contribution_ask_provider.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/goal_contribution_ask_card.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/data/goals_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../../subscription/paywall_test_harness.dart';

class _Repo extends GoalContributionsRepository {
  _Repo(this.rows) : super(client: () => null);

  final List<GoalContributionCandidate> rows;
  int candidateCalls = 0;
  final marks = <({String goal, String position, bool notContribution})>[];
  final adds = <Map<String, Object?>>[];

  @override
  Future<List<GoalContributionCandidate>> candidates() async {
    candidateCalls++;
    return rows;
  }

  @override
  Future<void> markAsk(
    String goalId,
    String positionId, {
    required bool notContribution,
  }) async => marks.add((
    goal: goalId,
    position: positionId,
    notContribution: notContribution,
  ));

  @override
  Future<GoalContributionAdded> add({
    required String goalId,
    required double amount,
    DateTime? on,
    GoalContributionKind kind = GoalContributionKind.outside,
    String? note,
    GoalContributionSource source = GoalContributionSource.app,
    String? positionId,
  }) async {
    adds.add({
      'goal': goalId,
      'amount': amount,
      'kind': kind.name,
      'source': source.name,
      'position': positionId,
    });
    return const GoalContributionAdded(id: 'c1', externalSavings: 0);
  }
}

class _Goals extends GoalsNotifier {
  _Goals(List<UserGoal> goals) : super(GoalsRepository(client: () => null)) {
    state = GoalsState(goals: goals, loaded: true);
  }

  @override
  Future<void> afterContribution(String goalId) async {}
}

UserGoal _goal({
  String id = 'g1',
  String label = 'Casa',
  GoalStatus status = GoalStatus.active,
}) => UserGoal(
  id: id,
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
  status: status,
  createdAt: DateTime(2026, 6, 1),
  linkedTickers: const {'VOO'},
);

final _candidate = GoalContributionCandidate(
  goalId: 'g1',
  positionId: 'p1',
  ticker: 'VOO',
  quantity: 0.5,
  amountUsd: 250,
  purchaseDate: DateTime(2026, 12, 2),
);

void _loadEs() => Localization.load(
  const Locale('es', 'ES'),
  translations: Translations(
    jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
        as Map<String, dynamic>,
  ),
  ignorePluralRules: false,
);

Future<void> _pump(
  WidgetTester tester, {
  required _Repo repo,
  required FakeProductEvents events,
  List<UserGoal>? goals,
  bool flag = true,
  bool dark = false,
}) async {
  tester.view.physicalSize = const Size(375, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final theme = ProviderContainer();
  addTearDown(theme.dispose);
  final overrides = [
    goalContributionsRepositoryProvider.overrideWithValue(repo),
    goalsProvider.overrideWith((ref) => _Goals(goals ?? [_goal()])),
    portyGoalContributionsEnabledProvider.overrideWith((ref) async => flag),
    productEventsProvider.overrideWithValue(events),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: theme.read(
          dark ? themeDataDarkProvider : themeDataLightProvider,
        ),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final ask = ref.watch(goalContributionAskProvider).valueOrNull;
              return ask == null
                  ? const SizedBox(key: Key('no_ask'))
                  : GoalContributionAskCard(ask: ask);
            },
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(_loadEs);

  group('goalContributionAskProvider', () {
    test('flag apagado: sin pregunta y ni se consulta al servidor', () async {
      final repo = _Repo([_candidate]);
      final c = ProviderContainer(
        overrides: [
          goalContributionsRepositoryProvider.overrideWithValue(repo),
          goalsProvider.overrideWith((ref) => _Goals([_goal()])),
          portyGoalContributionsEnabledProvider.overrideWith(
            (ref) async => false,
          ),
        ],
      );
      addTearDown(c.dispose);
      expect(await c.read(goalContributionAskProvider.future), isNull);
      expect(repo.candidateCalls, 0);
    });

    test(
      'con candidato y la meta en el teléfono: el nombre sale de ahí',
      () async {
        final c = ProviderContainer(
          overrides: [
            goalContributionsRepositoryProvider.overrideWithValue(
              _Repo([_candidate]),
            ),
            goalsProvider.overrideWith(
              (ref) => _Goals([_goal(label: 'Mi casa')]),
            ),
            portyGoalContributionsEnabledProvider.overrideWith(
              (ref) async => true,
            ),
          ],
        );
        addTearDown(c.dispose);
        final ask = await c.read(goalContributionAskProvider.future);
        expect(ask?.goalLabel, 'Mi casa');
        expect(ask?.candidate.positionId, 'p1');
      },
    );

    test('meta que el teléfono no tiene o ya cumplida: sin pregunta', () async {
      for (final goals in [
        <UserGoal>[],
        [_goal(status: GoalStatus.achieved)],
        [_goal(id: 'otra')],
      ]) {
        final c = ProviderContainer(
          overrides: [
            goalContributionsRepositoryProvider.overrideWithValue(
              _Repo([_candidate]),
            ),
            goalsProvider.overrideWith((ref) => _Goals(goals)),
            portyGoalContributionsEnabledProvider.overrideWith(
              (ref) async => true,
            ),
          ],
        );
        addTearDown(c.dispose);
        expect(await c.read(goalContributionAskProvider.future), isNull);
      }
    });

    test('sin candidatos: sin pregunta', () async {
      final c = ProviderContainer(
        overrides: [
          goalContributionsRepositoryProvider.overrideWithValue(
            _Repo(const []),
          ),
          goalsProvider.overrideWith((ref) => _Goals([_goal()])),
          portyGoalContributionsEnabledProvider.overrideWith(
            (ref) async => true,
          ),
        ],
      );
      addTearDown(c.dispose);
      expect(await c.read(goalContributionAskProvider.future), isNull);
    });
  });

  group('GoalContributionAskCard', () {
    for (final dark in [false, true]) {
      testWidgets('muestra la línea con los datos y dos chips iguales; marca '
          '"seen" una vez (dark=$dark)', (tester) async {
        final repo = _Repo([_candidate]);
        await _pump(
          tester,
          repo: repo,
          events: FakeProductEvents(),
          dark: dark,
        );
        expect(
          find.textContaining('¿Esto fue un aporte para Casa?'),
          findsOneWidget,
        );
        expect(find.textContaining('0.5 más de VOO'), findsOneWidget);
        final register = find.byKey(
          const ValueKey('goal_contrib_ask_register'),
        );
        final no = find.byKey(const ValueKey('goal_contrib_ask_no'));
        expect(register, findsOneWidget);
        expect(no, findsOneWidget);
        // Mismo tipo de chip y mismo tamaño: ninguna respuesta pesa más.
        expect(
          tester.widget(register).runtimeType,
          tester.widget(no).runtimeType,
        );
        expect(tester.getSize(register).height, tester.getSize(no).height);
        expect(repo.marks, hasLength(1));
        expect(repo.marks.single.notContribution, isFalse);
        expect(repo.adds, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('"Registrar aporte" abre la hoja prellenada y NO guarda hasta '
        'tocar Guardar', (tester) async {
      final repo = _Repo([_candidate]);
      await _pump(tester, repo: repo, events: FakeProductEvents());
      await tester.tap(find.byKey(const ValueKey('goal_contrib_ask_register')));
      await tester.pumpAndSettle();
      expect(find.text('Registrar un aporte'), findsOneWidget);
      expect(find.text('250'), findsOneWidget);
      // La hoja está abierta y no se guardó nada.
      expect(repo.adds, isEmpty);

      // Cerrar la hoja sin guardar: la pregunta sigue, sin aporte.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(repo.adds, isEmpty);
      expect(
        find.byKey(const ValueKey('goal_contrib_ask_card')),
        findsOneWidget,
      );
    });

    testWidgets(
      'Guardar registra con source sync, tipo invested y la posición',
      (tester) async {
        final repo = _Repo([_candidate]);
        await _pump(tester, repo: repo, events: FakeProductEvents());
        await tester.tap(
          find.byKey(const ValueKey('goal_contrib_ask_register')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guardar aporte'));
        await tester.pumpAndSettle();
        expect(repo.adds, [
          {
            'goal': 'g1',
            'amount': 250.0,
            'kind': 'invested',
            'source': 'sync',
            'position': 'p1',
          },
        ]);
        expect(
          find.byKey(const ValueKey('goal_contrib_ask_card')),
          findsNothing,
        );
      },
    );

    testWidgets('"No fue un aporte": lo marca, se va y no guarda nada', (
      tester,
    ) async {
      final repo = _Repo([_candidate]);
      final events = FakeProductEvents();
      await _pump(tester, repo: repo, events: events);
      await tester.tap(find.byKey(const ValueKey('goal_contrib_ask_no')));
      await tester.pumpAndSettle();
      expect(repo.marks.map((m) => m.notContribution), [false, true]);
      expect(repo.adds, isEmpty);
      expect(find.byKey(const ValueKey('goal_contrib_ask_card')), findsNothing);
      final answered = events.of(ProductEvent.goalContribAskAnswered);
      expect(answered, hasLength(1));
      // Sin monto, sin ticker, sin nombre de la meta (O12).
      expect(answered.single, {'answer': 'not_contribution'});
    });

    testWidgets('ignorarla no guarda nada', (tester) async {
      final repo = _Repo([_candidate]);
      await _pump(tester, repo: repo, events: FakeProductEvents());
      await tester.pump(const Duration(seconds: 5));
      expect(repo.adds, isEmpty);
      expect(repo.marks.where((m) => m.notContribution), isEmpty);
    });

    testWidgets('con el flag apagado no hay tarjeta', (tester) async {
      final repo = _Repo([_candidate]);
      await _pump(tester, repo: repo, events: FakeProductEvents(), flag: false);
      expect(find.byKey(const Key('no_ask')), findsOneWidget);
      expect(repo.marks, isEmpty);
    });
  });
}
