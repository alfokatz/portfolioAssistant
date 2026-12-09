// Hoja "Registrar un aporte": validación del monto, afuera vs compré algo,
// prefill de la sincronización y guardado (add + recarga de la meta).
// Correr con: flutter test test/features/goals/goal_contribution_sheet_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/view/goal_contribution_sheet.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/segmented_choice.dart';

import 'goal_contributions_fakes.dart';

// Sin traducciones cargadas, `.tr()` devuelve la clave.
const _save = 'goal_contrib_sheet_save';

void main() {
  late FakeGoals goals;
  late FakeContributionsRepo repo;
  late FakeEvents events;
  bool? result;

  setUp(() {
    goals = FakeGoals([contribGoal()]);
    repo = FakeContributionsRepo();
    events = FakeEvents();
    result = null;
  });

  Future<void> pump(
    WidgetTester tester, {
    GoalContributionPrefill? prefill,
    bool dark = false,
  }) async {
    await contribSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: contribOverrides(goals: goals, repo: repo, events: events),
        child: MaterialApp(
          theme: contribTheme(dark: dark),
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: Consumer(
                    builder:
                        (context, ref, _) => TextButton(
                          onPressed: () async {
                            result = await goalContributionSheetShow(
                              context,
                              ref,
                              'g1',
                              prefill: prefill,
                            );
                          },
                          child: const Text('abrir'),
                        ),
                  ),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  FilledButton saveButton(WidgetTester tester) => tester.widget<FilledButton>(
    find.ancestor(of: find.text(_save), matching: find.byType(FilledButton)),
  );

  Finder amountField() => find.byType(TextField).first;

  for (final dark in [false, true]) {
    testWidgets(
      'save is disabled until the amount is valid (${dark ? 'dark' : 'light'})',
      (tester) async {
        await pump(tester, dark: dark);
        expect(saveButton(tester).onPressed, isNull);
        await tester.enterText(amountField(), '0');
        await tester.pump();
        expect(saveButton(tester).onPressed, isNull);
        await tester.enterText(amountField(), '250,5');
        await tester.pump();
        expect(saveButton(tester).onPressed, isNotNull);
      },
    );
  }

  testWidgets('only outside can be a negative amount (withdrawal)', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(amountField(), '-40');
    await tester.pump();
    expect(saveButton(tester).onPressed, isNotNull);
    await tester.tap(find.text('goal_contrib_sheet_kind_invested'));
    await tester.pumpAndSettle();
    expect(saveButton(tester).onPressed, isNull);
  });

  testWidgets(
    'saves outside by default: add with app source, reloads the goal, closes with true',
    (tester) async {
      await pump(tester);
      await tester.enterText(amountField(), '250,5');
      await tester.enterText(find.byType(TextField).last, '  sueldo ');
      await tester.pump();
      await tester.tap(find.text(_save));
      await tester.pumpAndSettle();

      final call = repo.adds.single;
      expect(call.goalId, 'g1');
      expect(call.amount, 250.5);
      expect(call.kind, GoalContributionKind.outside);
      expect(call.source, GoalContributionSource.app);
      expect(call.positionId, isNull);
      expect(call.note, '  sueldo ');
      final today = DateTime.now();
      expect(call.on!.year, today.year);
      expect(call.on!.month, today.month);
      expect(call.on!.day, today.day);
      expect(goals.reloaded, ['g1']);
      expect(events.logged.single.$1, ProductEvent.goalContribLogged);
      expect(events.logged.single.$2, {'source': 'app', 'kind': 'outside'});
      expect(result, isTrue);
      expect(find.text(_save), findsNothing);
    },
  );

  testWidgets('invested kind is sent as invested', (tester) async {
    await pump(tester);
    await tester.tap(find.text('goal_contrib_sheet_kind_invested'));
    await tester.pumpAndSettle();
    await tester.enterText(amountField(), '100');
    await tester.pump();
    await tester.tap(find.text(_save));
    await tester.pumpAndSettle();
    expect(repo.adds.single.kind, GoalContributionKind.invested);
    expect(events.logged.single.$2['kind'], 'invested');
  });

  testWidgets(
    'sync prefill: amount, date and invested are loaded; no kind selector; saves as sync with the position',
    (tester) async {
      await pump(
        tester,
        prefill: GoalContributionPrefill(
          amount: 230,
          date: DateTime(2026, 12, 5),
          kind: GoalContributionKind.invested,
          positionId: 'p1',
        ),
      );
      expect(find.byType(SegmentedChoice<GoalContributionKind>), findsNothing);
      expect(tester.widget<TextField>(amountField()).controller!.text, '230');
      // Nada se guarda hasta tocar Guardar.
      expect(repo.adds, isEmpty);
      await tester.tap(find.text(_save));
      await tester.pumpAndSettle();
      final call = repo.adds.single;
      expect(call.amount, 230);
      expect(call.kind, GoalContributionKind.invested);
      expect(call.source, GoalContributionSource.sync);
      expect(call.positionId, 'p1');
      expect(call.on, DateTime(2026, 12, 5));
      expect(events.logged.map((e) => e.$1), [
        ProductEvent.goalContribLogged,
        ProductEvent.goalContribAskAnswered,
      ]);
      expect(result, isTrue);
    },
  );

  testWidgets('prefill with decimals keeps them', (tester) async {
    await pump(
      tester,
      prefill: const GoalContributionPrefill(amount: 230.45, positionId: 'p1'),
    );
    expect(tester.widget<TextField>(amountField()).controller!.text, '230.45');
  });

  testWidgets(
    'server failures show the matching message and keep the sheet open',
    (tester) async {
      const cases = {
        GoalContributionFailureType.insufficientSavings:
            'goal_contrib_err_savings',
        GoalContributionFailureType.futureDate: 'goal_contrib_err_future',
        GoalContributionFailureType.invalid: 'goal_contrib_err_amount',
        GoalContributionFailureType.alreadyLogged: 'goal_contrib_err_generic',
      };
      await pump(tester);
      await tester.enterText(amountField(), '10');
      await tester.pump();
      for (final e in cases.entries) {
        repo.addFailure = GoalContributionFailure(e.key);
        await tester.tap(find.text(_save));
        await tester.pumpAndSettle();
        expect(find.text(e.value), findsOneWidget, reason: '${e.key}');
      }
      expect(repo.adds, isEmpty);
      expect(goals.reloaded, isEmpty);
      expect(result, isNull);
      // Escribir de nuevo limpia el error.
      await tester.enterText(amountField(), '11');
      await tester.pump();
      expect(find.text('goal_contrib_err_generic'), findsNothing);
    },
  );
}
