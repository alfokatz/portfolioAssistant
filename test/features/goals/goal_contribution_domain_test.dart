// GoalContribution.fromRow, GoalContributionCandidate.fromRow y
// GoalContributionPace (mismos números que goal_pace v2 del servidor).
// Correr con: flutter test test/features/goals/goal_contribution_domain_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution_pace.dart';

GoalContribution _c(double amount, DateTime on) => GoalContribution(
  id: '$on$amount',
  amount: amount,
  contributedOn: on,
  kind: GoalContributionKind.outside,
  source: GoalContributionSource.app,
);

void main() {
  final now = DateTime(2026, 12, 9, 18, 30);

  group('GoalContribution.fromRow', () {
    test('parses a full row', () {
      final c =
          GoalContribution.fromRow({
            'id': 'c1',
            'amount': 100,
            'contributed_on': '2026-12-01',
            'kind': 'invested',
            'source': 'porty',
            'note': 'sueldo',
          })!;
      expect(c.amount, 100.0);
      expect(c.contributedOn, DateTime(2026, 12, 1));
      expect(c.kind, GoalContributionKind.invested);
      expect(c.source, GoalContributionSource.porty);
      expect(c.note, 'sueldo');
    });

    test(
      'unknown kind and source fall back to outside and app; blank note is null',
      () {
        final c =
            GoalContribution.fromRow({
              'id': 'c1',
              'amount': -5.5,
              'contributed_on': '2026-12-01',
              'kind': 'otro',
              'source': 'otro',
              'note': '  ',
            })!;
        expect(c.kind, GoalContributionKind.outside);
        expect(c.source, GoalContributionSource.app);
        expect(c.note, isNull);
        expect(c.amount, -5.5);
      },
    );

    test('broken rows give null', () {
      expect(
        GoalContribution.fromRow({'amount': 1, 'contributed_on': '2026-12-01'}),
        isNull,
      );
      expect(
        GoalContribution.fromRow({
          'id': 'a',
          'amount': '1',
          'contributed_on': '2026-12-01',
        }),
        isNull,
      );
      expect(
        GoalContribution.fromRow({
          'id': 'a',
          'amount': 1,
          'contributed_on': 'ayer',
        }),
        isNull,
      );
    });
  });

  group('GoalContributionCandidate.fromRow', () {
    test('parses and rejects incomplete rows', () {
      final ok = GoalContributionCandidate.fromRow({
        'goal_id': 'g',
        'position_id': 'p',
        'ticker': 'VT',
        'quantity': 1.5,
        'amount_usd': 160,
        'purchase_date': '2026-12-05',
      });
      expect(ok!.ticker, 'VT');
      expect(ok.quantity, 1.5);
      expect(ok.purchaseDate, DateTime(2026, 12, 5));
      expect(GoalContributionCandidate.fromRow({'goal_id': 'g'}), isNull);
    });
  });

  group('GoalContributionPace', () {
    test('without a monthly plan contribution there is no pace', () {
      final list = [_c(100, DateTime(2026, 12, 5))];
      expect(
        GoalContributionPace.of(list, monthlyNeeded: null, now: now),
        isNull,
      );
      expect(GoalContributionPace.of(list, monthlyNeeded: 0, now: now), isNull);
    });

    test('without any contribution in the last 90 days there is no pace', () {
      final old = [_c(100, DateTime(2026, 8, 1))];
      expect(
        GoalContributionPace.of(old, monthlyNeeded: 300, now: now),
        isNull,
      );
      expect(
        GoalContributionPace.of(const [], monthlyNeeded: 300, now: now),
        isNull,
      );
    });

    test(
      'done sums the last 28 days (negatives included); needed is prorated to 28 days',
      () {
        final list = [
          _c(100, DateTime(2026, 12, 9)),
          _c(-30, DateTime(2026, 11, 20)),
          _c(500, DateTime(2026, 10, 1)), // dentro de 90, fuera de 28
        ];
        final pace =
            GoalContributionPace.of(list, monthlyNeeded: 304.4, now: now)!;
        expect(pace.done, 70);
        expect(pace.needed, closeTo(280, 1e-9));
      },
    );

    test(
      'the 28-day window excludes day 28 and the 90-day one excludes day 90',
      () {
        // Hoy 9/12: hace 28 días es 11/11 (afuera), hace 27 es 12/11 (adentro).
        final edge =
            GoalContributionPace.of(
              [_c(10, DateTime(2026, 11, 11)), _c(20, DateTime(2026, 11, 12))],
              monthlyNeeded: 100,
              now: now,
            )!;
        expect(edge.done, 20);
        // Hace 90 días es 10/9: no cuenta como reciente.
        expect(
          GoalContributionPace.of(
            [_c(10, DateTime(2026, 9, 10))],
            monthlyNeeded: 100,
            now: now,
          ),
          isNull,
        );
        expect(
          GoalContributionPace.of(
            [_c(10, DateTime(2026, 9, 11))],
            monthlyNeeded: 100,
            now: now,
          ),
          isNotNull,
        );
      },
    );
  });
}
