// Sección "Aportes" del detalle de la meta: vacío, lista con ritmo, borrar
// con confirmación, error de carga y flag apagado.
// Correr con: flutter test test/features/goals/goal_contributions_section_test.dart
import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/goals/view/goal_contribution_sheet.dart';
import 'package:portfolio_assistant/features/goals/view/goal_contributions_section.dart';
import 'package:portfolio_assistant/features/goals/view/goal_detail_screen.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_data.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';

import 'goal_contributions_fakes.dart';

void main() {
  setUpAll(() {
    Localization.load(
      const Locale('es', 'ES'),
      translations: Translations(
        jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
      ignorePluralRules: false,
    );
  });

  final now = DateTime(2026, 12, 9, 12);
  late FakeGoals goals;
  late FakeContributionsRepo repo;
  late ProviderContainer container;
  late List<AlertData?> alerts;

  setUp(() {
    goals = FakeGoals([contribGoal()]);
    repo = FakeContributionsRepo();
    alerts = [];
  });

  Future<void> pump(WidgetTester tester, {bool dark = false}) async {
    await contribSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: contribOverrides(goals: goals, repo: repo),
        child: MaterialApp(
          theme: contribTheme(dark: dark),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Consumer(
                builder: (context, ref, _) {
                  return GoalContributionsSection(
                    goal: ref.watch(goalsProvider).byId('g1')!,
                    now: now,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(GoalContributionsSection)),
    );
    container.listen<AlertData?>(alertProvider, (_, next) => alerts.add(next));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'empty: Porty explains, no pace, and the register action is there',
    (tester) async {
      await pump(tester);
      expect(find.text('Aportes'), findsOneWidget);
      expect(
        find.text('Todavía no registraste aportes para esta meta.'),
        findsOneWidget,
      );
      expect(find.textContaining('En las últimas 4 semanas'), findsNothing);
      expect(find.text('Registrar un aporte'), findsOneWidget);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'list with pace, origin, note and negative sign (${dark ? 'dark' : 'light'})',
      (tester) async {
        repo.items = [
          contrib('c1', 100, DateTime(2026, 12, 8), note: 'sueldo'),
          contrib(
            'c2',
            -30,
            DateTime(2026, 12, 1),
            source: GoalContributionSource.porty,
          ),
          contrib(
            'c3',
            50,
            DateTime(2026, 11, 29),
            source: GoalContributionSource.sync,
            kind: GoalContributionKind.invested,
          ),
        ];
        await pump(tester, dark: dark);
        // 100 - 30 + 50 = 120 hechos; 304.4 * 28 / 30.44 = 280 necesarios.
        expect(
          find.text(
            'En las últimas 4 semanas aportaste \$120 para Auto; la meta '
            'necesita \$280 en el mismo período.',
          ),
          findsOneWidget,
        );
        expect(find.text('\$100'), findsOneWidget);
        expect(find.text('-\$30'), findsOneWidget);
        expect(find.textContaining('sueldo'), findsOneWidget);
        expect(find.textContaining('desde Porty'), findsOneWidget);
        expect(find.textContaining('de tu bróker'), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline_rounded), findsNWidgets(3));
      },
    );
  }

  testWidgets('load failure shows a message instead of the list', (
    tester,
  ) async {
    repo.listFails = true;
    await pump(tester);
    expect(find.text('No pudimos cargar los aportes.'), findsOneWidget);
  });

  testWidgets(
    'delete asks first; cancel keeps it, confirm deletes and reloads',
    (tester) async {
      repo.items = [contrib('c1', 100, DateTime(2026, 12, 8))];
      await pump(tester);

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmSheet), findsOneWidget);
      expect(find.text('¿Borrar este aporte?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(repo.deletes, isEmpty);
      expect(find.text('\$100'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ConfirmSheet),
          matching: find.text('Borrar aporte'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.deletes, ['c1']);
      expect(goals.reloaded, ['g1']);
      expect(find.text('\$100'), findsNothing);
      expect(
        find.text('Todavía no registraste aportes para esta meta.'),
        findsOneWidget,
      );
      expect(alerts.whereType<AlertData>().last.message, 'Aporte borrado.');
    },
  );

  testWidgets('a failed delete shows an error toast and keeps the row', (
    tester,
  ) async {
    repo.items = [contrib('c1', 100, DateTime(2026, 12, 8))];
    repo.deleteFailure = const GoalContributionFailure(
      GoalContributionFailureType.notFound,
    );
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(ConfirmSheet),
        matching: find.text('Borrar aporte'),
      ),
    );
    await tester.pumpAndSettle();
    expect(goals.reloaded, isEmpty);
    expect(find.text('\$100'), findsOneWidget);
    expect(
      alerts.whereType<AlertData>().last.message,
      'No pudimos borrar el aporte. Probá de nuevo.',
    );
  });

  testWidgets('"Registrar un aporte" opens the sheet', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Registrar un aporte'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalContributionSheet), findsOneWidget);
  });

  group('GoalDetailScreen flag', () {
    Future<void> pumpDetail(WidgetTester tester, {required bool flag}) async {
      await contribSurface(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...contribOverrides(goals: goals, repo: repo, flag: flag),
            goalHoldingsProvider.overrideWithValue(const {}),
          ],
          child: MaterialApp(
            theme: contribTheme(),
            home: const GoalDetailScreen(goalId: 'g1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('flag on shows the section', (tester) async {
      await pumpDetail(tester, flag: true);
      await tester.scrollUntilVisible(
        find.byType(GoalContributionsSection),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(GoalContributionsSection), findsOneWidget);
    });

    testWidgets('flag off hides it and never reads the contributions', (
      tester,
    ) async {
      await pumpDetail(tester, flag: false);
      // Hasta el final de la pantalla: la sección no está en ningún lado.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(find.byType(GoalContributionsSection), findsNothing);
      expect(repo.lists, 0);
    });
  });
}
