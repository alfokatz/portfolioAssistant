// Tarjeta de apertura del chat (F3): plantillas de la lista aprobada, "Ya no"
// del pendiente, apariciones del pendiente (S10) y chips. Correr:
// flutter test test/features/assistant/view/porty_opening_card_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_opening_card.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_episodes_repository.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening.dart';
import 'package:portfolio_assistant/features/porty_opening/providers/porty_opening_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/porty_edge_client.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

class _Events extends ProductEvents {
  _Events() : super(client: () => null, prefs: () => null);
  @override
  void log(ProductEvent event, [Map<String, Object?> props = const {}]) {}
}

class _Repo extends PortyEpisodesRepository {
  _Repo() : super(client: () => null, edge: PortyEdgeClient.new);
  final dismissed = <String>[];

  @override
  Future<void> dismissLoop(String episodeId, String loopId) async =>
      dismissed.add('$episodeId/$loopId');
}

final _since = DateTime.utc(2026, 12, 4, 15);
final _policy = NextStepTickerPolicy(held: const ['MELI']);

const _loop = OpeningLoop(
  episodeId: 'e1',
  loopId: 'l1',
  text: 'Decidir entre VOO y QQQ',
);

Future<ProviderContainer> _pump(
  WidgetTester tester,
  PortyOpening opening, {
  List<String>? asked,
  _Repo? repo,
  ThemeData? theme,
}) async {
  await tester.binding.setSurfaceSize(const Size(375, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        productEventsProvider.overrideWithValue(_Events()),
        portyEpisodesRepositoryProvider.overrideWithValue(repo ?? _Repo()),
      ],
      child: Builder(
        builder: (context) {
          container = ProviderScope.containerOf(context);
          return MaterialApp(
            theme: theme ?? base.read(themeDataLightProvider),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: PortyOpeningCard(
                  opening: opening,
                  policy: _policy,
                  onAsk: (q) => asked?.add(q),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  testWidgets('renders the template lines and the closed-list chips', (
    tester,
  ) async {
    final asked = <String>[];
    await _pump(
      tester,
      PortyOpening(
        since: _since,
        lines: const [
          OpeningLine(
            kind: OpeningKind.holdingMove,
            textKey: 'opening_move_up',
            args: {
              'ticker': 'MELI',
              'pct': '4,2',
              'date': 'jueves',
              'contrib': '0,8',
            },
          ),
          OpeningLine(
            kind: OpeningKind.portyMessages,
            textKey: 'opening_inbox_one',
          ),
        ],
        chips: [NextSteps.askWhyMoved('MELI'), NextSteps.openAlerts()],
      ),
      asked: asked,
    );
    expect(
      find.text('MELI subió 4,2 % desde el jueves y aportó 0,8 puntos a tu cartera.'),
      findsOneWidget,
    );
    expect(find.text('Te dejé 1 cosa en la bandeja.'), findsOneWidget);
    expect(find.text('Ver tus alertas'), findsOneWidget);

    await tester.tap(find.text('¿Por qué se movió MELI?'));
    await tester.pump();
    expect(asked, ['¿Por qué se movió MELI?']);
  });

  testWidgets('quiet opening says nothing important changed', (tester) async {
    await _pump(
      tester,
      PortyOpening(since: _since, quietArgs: const {'day': 'jueves'}),
    );
    expect(find.text('Nada importante cambió desde el jueves.'), findsOneWidget);
  });

  testWidgets('the loop is a neutral question and "Ya no" dismisses it', (
    tester,
  ) async {
    final repo = _Repo();
    await _pump(
      tester,
      PortyOpening(since: _since, loop: _loop),
      repo: repo,
    );
    expect(
      find.text('Quedó pendiente: Decidir entre VOO y QQQ. ¿Lo retomamos?'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('porty_opening_dismiss_loop')));
    await tester.pump();
    await tester.pump();
    expect(repo.dismissed, ['e1/l1']);
    expect(find.textContaining('Quedó pendiente'), findsNothing);
  });

  testWidgets('showing the card counts one appearance of the loop', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      PortyOpening(since: _since, loop: _loop),
    );
    await tester.pump();
    expect(container.read(portyOpeningLoopShownProvider), {'e1/l1': 1});
  });

  testWidgets('a chip with a ticker the user does not have is dropped', (
    tester,
  ) async {
    await _pump(
      tester,
      PortyOpening(since: _since, chips: [NextSteps.askWhyMoved('TSLA')]),
    );
    expect(find.textContaining('TSLA'), findsNothing);
  });

  testWidgets('chips flow in a Wrap: at 320 wide they wrap instead of '
      'overflowing', (tester) async {
    await _pump(
      tester,
      PortyOpening(
        since: _since,
        chips: [NextSteps.askWhyMoved('MELI'), NextSteps.openAlerts()],
      ),
    );
    await tester.binding.setSurfaceSize(const Size(320, 800));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('porty_opening_card')),
        matching: find.byType(Wrap),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark theme at 375 wide renders without overflow', (
    tester,
  ) async {
    final base = ProviderContainer();
    addTearDown(base.dispose);
    await _pump(
      tester,
      PortyOpening(
        since: _since,
        loop: _loop,
        chips: [NextSteps.askWeekChanged(), NextSteps.openPortfolio()],
      ),
      theme: base.read(themeDataDarkProvider),
    );
    expect(tester.takeException(), isNull);
  });
}
