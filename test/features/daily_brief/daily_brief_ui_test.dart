// Pantalla del brief (historias) y fila de la Home: navegación por toque,
// deslizamiento y segmentos, una idea por pantalla, detalle oculto hasta
// tocarlo, cierre con feedback y pie, por plan, claro y oscuro, en iPhone SE
// y Pro. Sin traducciones cargadas, `.tr()` devuelve la clave: se busca por
// clave. Correr: flutter test test/features/daily_brief/daily_brief_ui_test.dart
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_numbers_loader.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/daily_brief/nav/daily_brief_router.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_screen.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_today_card.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_stories.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_pages.dart';
import 'package:portfolio_assistant/features/daily_brief/view/widgets/daily_brief_feedback.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_holdings_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';

import '../subscription/paywall_test_harness.dart';
import 'fakes/daily_brief_fakes.dart';

const _se = Size(375, 667);
const _pro = Size(402, 874);

DailyBriefController _controller(FakeDailyBriefStore store) =>
    DailyBriefController(
      store: store,
      numbers: DailyBriefNumbersLoader(quotes: FakeQuotes()),
      writer: FakeDailyBriefWriter(),
      userId: () => 'u',
      clock: briefNow,
      language: () => 'es',
      retryDelay: const Duration(milliseconds: 10),
    );

FakeDailyBriefStore _premiumStore() => FakeDailyBriefStore(
  claims: const [BriefClaimGranted(courtesy: false, attempt: 1)],
  bundleBody: bundleFixture('bundle_brief_full'),
);

ThemeData _theme(Brightness b) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c.read(
    b == Brightness.dark ? themeDataDarkProvider : themeDataLightProvider,
  );
}

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<PaywallHarness> _pumpScreen(
  WidgetTester tester,
  DailyBriefController controller, {
  Brightness brightness = Brightness.light,
  Size size = _se,
  List<Uri>? launched,
  Widget? screen,
}) async {
  _size(tester, size);
  final h = PaywallHarness();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...h.overrides,
        dailyBriefControllerProvider.overrideWith((ref) => controller),
        newsFeedAvailableProvider.overrideWithValue(false),
        dailyBriefUrlLauncherProvider.overrideWithValue((uri) async {
          launched?.add(uri);
          return true;
        }),
      ],
      child: MaterialApp(
        theme: _theme(brightness),
        home: screen ?? const DailyBriefScreen(day: briefDay),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return h;
}

// ── Historias armadas a mano (sin controller) ────────────────────────────

/// Lo que las historias le piden a su host, anotado.
class _Actions {
  final reads = <(String, String?)>[];
  final asks = <String>[];
  final compares = <(String, bool)>[];
  final topics = <String>[];
  final feedback = <(bool, String?)>[];
  var askPorty = 0;
  var teaser = 0;
  var seeAll = 0;

  BriefStoryActions build({bool canCompare = true, bool feed = false}) =>
      BriefStoryActions(
        canCompare: canCompare,
        feedAvailable: feed,
        onRead: (kind, source) => reads.add((kind, source?.source)),
        onAskAffects: (title, {source, ticker}) => asks.add('$ticker|$title'),
        onCompare:
            (ticker, {required held, url}) => compares.add((ticker, held)),
        onAskPorty: () => askPorty++,
        onTeaser: () => teaser++,
        onOpenTopic: topics.add,
        onSeeAll: () => seeAll++,
        onFeedback: (useful, reason) => feedback.add((useful, reason)),
      );
}

Future<void> _pumpStories(
  WidgetTester tester,
  DailyBrief brief,
  _Actions actions, {
  Brightness brightness = Brightness.light,
  Size size = _se,
  bool canCompare = true,
  bool feed = false,
}) async {
  _size(tester, size);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        newsHoldingWeightsProvider.overrideWithValue(const {'MSFT': 9.5}),
      ],
      child: MaterialApp(
        theme: _theme(brightness),
        home: Scaffold(
          body: DailyBriefStories(
            brief: brief,
            actions: actions.build(canCompare: canCompare, feed: feed),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Toca el borde derecho (avanza) o el izquierdo (retrocede), en una zona
/// sin botones ni citas.
Future<void> _next(WidgetTester tester) async {
  final size = tester.view.physicalSize;
  await tester.tapAt(Offset(size.width - 12, size.height - 160));
  await tester.pumpAndSettle();
}

Future<void> _prev(WidgetTester tester) async {
  final size = tester.view.physicalSize;
  await tester.tapAt(Offset(12, size.height - 160));
  await tester.pumpAndSettle();
}

Future<void> _nextTimes(WidgetTester tester, int n) async {
  for (var i = 0; i < n; i++) {
    await _next(tester);
  }
}

Finder _segments() => find.bySemanticsLabel(RegExp('brief_story_go'));

bool _isCurrent(WidgetTester tester, int segment) =>
    tester.getSemantics(_segments().at(segment)).flagsCollection.isSelected ==
    Tristate.isTrue;

void main() {
  setUpAll(() => PortyAvatar.ambientMotion = false);
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  group('DailyBriefStories (navigation)', () {
    testWidgets('cover: Porty, the headline with the pct and no amounts', (
      tester,
    ) async {
      await _pumpStories(tester, richStoriesBrief(), _Actions());

      expect(find.byType(PortyAvatar), findsOneWidget);
      expect(
        tester.widget<PortyAvatar>(find.byType(PortyAvatar)).state,
        PortyAvatarState.answered,
      );
      expect(
        find.textContaining('brief_story_headline_up', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          AppNumberFormat.percent(0.7, signed: false),
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('brief_porty_intro'), findsOneWidget);
      expect(find.text('brief_story_hint'), findsOneWidget);
      // Ni el monto del cierre ni el de los activos: eso va al detalle.
      expect(find.text('daily_brief_amount_closed'), findsNothing);
      expect(find.textContaining('41.50'), findsNothing);
      // El resumen es de Porty y se dice en todas las pantallas.
      expect(find.text('news_ai_notice_short'), findsOneWidget);
    });

    testWidgets('a down day says it and Porty is concerned; flat is serious', (
      tester,
    ) async {
      await _pumpStories(tester, richStoriesBrief(pct: -1.4), _Actions());
      expect(
        find.textContaining('brief_story_headline_down', findRichText: true),
        findsOneWidget,
      );
      // Sin signo: "bajó 1.4%".
      expect(
        find.textContaining(
          AppNumberFormat.percent(1.4, signed: false),
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<PortyAvatar>(find.byType(PortyAvatar)).state,
        PortyAvatarState.concerned,
      );
    });

    testWidgets('a flat day has no pct in the headline', (tester) async {
      await _pumpStories(tester, richStoriesBrief(pct: 0.01), _Actions());
      expect(
        find.textContaining('brief_story_headline_flat', findRichText: true),
        findsOneWidget,
      );
      expect(
        tester.widget<PortyAvatar>(find.byType(PortyAvatar)).state,
        PortyAvatarState.serious,
      );
    });

    testWidgets('right half goes forward, left half goes back', (tester) async {
      await _pumpStories(tester, richStoriesBrief(), _Actions());
      expect(_segments(), findsNWidgets(8));
      expect(_isCurrent(tester, 0), isTrue);

      await _next(tester);
      expect(find.text('NVDA'), findsOneWidget);
      expect(find.byType(PortyAvatar), findsNothing);
      expect(_isCurrent(tester, 1), isTrue);

      await _prev(tester);
      expect(find.byType(PortyAvatar), findsOneWidget);
      expect(_isCurrent(tester, 0), isTrue);

      // En la primera, la izquierda no hace nada.
      await _prev(tester);
      expect(_isCurrent(tester, 0), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('swiping moves between screens too', (tester) async {
      await _pumpStories(tester, richStoriesBrief(), _Actions());
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
      await tester.pumpAndSettle();
      expect(find.text('NVDA'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
      await tester.pumpAndSettle();
      expect(find.byType(PortyAvatar), findsOneWidget);
    });

    testWidgets('a segment jumps to its screen; the last one is the wrap-up', (
      tester,
    ) async {
      await _pumpStories(tester, richStoriesBrief(), _Actions());
      await tester.tap(_segments().last);
      await tester.pumpAndSettle();
      expect(_isCurrent(tester, 7), isTrue);
      expect(find.text('daily_brief_feedback_title'), findsOneWidget);

      await tester.tap(_segments().first);
      await tester.pumpAndSettle();
      expect(find.byType(PortyAvatar), findsOneWidget);
    });

    testWidgets('no auto-advance: it stays put without touches', (
      tester,
    ) async {
      await _pumpStories(tester, richStoriesBrief(), _Actions());
      await tester.pump(const Duration(seconds: 30));
      expect(_isCurrent(tester, 0), isTrue);
    });

    testWidgets('reduced motion: the page changes without animating', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _pumpStories(tester, richStoriesBrief(), _Actions());
      final size = tester.view.physicalSize;
      await tester.tapAt(Offset(size.width - 12, size.height - 160));
      await tester.pump();
      expect(find.text('NVDA'), findsOneWidget);
    });

    testWidgets('screen reader gets previous and next as buttons', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpStories(tester, richStoriesBrief(), _Actions());

      final prev = find.bySemanticsLabel('brief_story_prev');
      final next = find.bySemanticsLabel('brief_story_next');
      bool enabled(Finder f) =>
          tester.getSemantics(f).flagsCollection.isEnabled == Tristate.isTrue;
      expect(prev, findsOneWidget);
      expect(enabled(prev), isFalse);
      expect(enabled(next), isTrue);
      // Cada pantalla dice cuál es: "Pantalla 1 de 8".
      expect(find.bySemanticsLabel(RegExp('brief_story_page')), findsWidgets);

      tester.semantics.tap(find.semantics.byLabel('brief_story_next'));
      await tester.pumpAndSettle();
      expect(find.text('NVDA'), findsOneWidget);
      expect(enabled(prev), isTrue);
      tester.semantics.tap(find.semantics.byLabel('brief_story_prev'));
      await tester.pumpAndSettle();
      expect(find.byType(PortyAvatar), findsOneWidget);
      handle.dispose();
    });
  });

  group('DailyBriefStories (screens)', () {
    testWidgets('asset: big logo, pct and the note with its citation', (
      tester,
    ) async {
      final actions = _Actions();
      await _pumpStories(tester, richStoriesBrief(), actions);
      await _next(tester);

      expect(find.byType(QaTickerAvatar), findsOneWidget);
      expect(
        tester.getSize(find.byType(QaTickerAvatar)),
        const Size.square(96),
      );
      expect(find.text('NVDA'), findsOneWidget);
      expect(find.text('+4.1%'), findsOneWidget);
      expect(
        find.textContaining(
          'el día que presentó resultados',
          findRichText: true,
        ),
        findsOneWidget,
      );
      // Una sola idea: la otra nota de NVDA y los números quedan en el detalle.
      expect(
        find.textContaining('nueva línea de chips', findRichText: true),
        findsNothing,
      );
      expect(find.text('brief_story_contribution'), findsNothing);
      expect(find.text('brief_story_weight'), findsNothing);

      // La cita del medio abre la nota.
      await tester.tap(find.textContaining('Reuters', findRichText: true));
      await tester.pump();
      expect(actions.reads, [('headline', 'Reuters')]);
    });

    testWidgets('asset detail shows what was hidden and the other notes', (
      tester,
    ) async {
      final actions = _Actions();
      await _pumpStories(tester, richStoriesBrief(), actions);
      await _next(tester);

      await tester.tap(find.text('brief_story_detail'));
      await tester.pumpAndSettle();
      expect(find.text('brief_story_contribution'), findsOneWidget);
      expect(find.textContaining('41.50'), findsOneWidget);
      expect(find.text('brief_story_weight'), findsOneWidget);
      expect(find.text('50.2%'), findsOneWidget);
      expect(find.text('brief_story_more'), findsOneWidget);
      expect(
        find.textContaining('nueva línea de chips', findRichText: true),
        findsOneWidget,
      );

      // "¿Cómo me afecta?" cierra la hoja y le avisa al host.
      await tester.tap(find.text('daily_brief_how_affects'));
      await tester.pumpAndSettle();
      expect(actions.asks, hasLength(1));
      expect(actions.asks.single, startsWith('NVDA|'));
      expect(find.text('brief_story_contribution'), findsNothing);
    });

    testWidgets('compare is offered only when the plan allows it', (
      tester,
    ) async {
      final actions = _Actions();
      await _pumpStories(tester, richStoriesBrief(), actions);
      await _next(tester);
      await tester.tap(find.text('brief_story_detail'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('news_feed_compare'));
      await tester.pumpAndSettle();
      expect(actions.compares, [('NVDA', true)]);

      final other = _Actions();
      await _pumpStories(tester, richStoriesBrief(), other, canCompare: false);
      await _next(tester);
      await tester.tap(find.text('brief_story_detail'));
      await tester.pumpAndSettle();
      expect(find.text('news_feed_compare'), findsNothing);
    });

    testWidgets(
      'a mover without notes says if it added or took, no invention',
      (tester) async {
        await _pumpStories(tester, richStoriesBrief(), _Actions());
        await _nextTimes(tester, 2);
        expect(find.text('AAPL'), findsOneWidget);
        expect(find.text('-0.5%'), findsOneWidget);
        expect(find.text('brief_story_mover_down'), findsOneWidget);

        await tester.tap(find.text('brief_story_detail'));
        await tester.pumpAndSettle();
        expect(find.textContaining('20.50'), findsOneWidget);
        // Sin notas no hay "¿Cómo me afecta?".
        expect(find.text('daily_brief_how_affects'), findsNothing);
      },
    );

    testWidgets('a held position with news that did not weigh gets a screen', (
      tester,
    ) async {
      await _pumpStories(tester, richStoriesBrief(), _Actions());
      await _nextTimes(tester, 3);
      expect(find.text('MSFT'), findsOneWidget);
      expect(
        find.textContaining('centros de datos', findRichText: true),
        findsOneWidget,
      );
      // Sin % del día (no fue de las que más pesaron).
      expect(find.textContaining('%'), findsNothing);
      await tester.tap(find.text('brief_story_detail'));
      await tester.pumpAndSettle();
      // El peso sale de la cartera, no del brief.
      expect(find.text('9.5%'), findsOneWidget);
      expect(find.text('brief_story_contribution'), findsNothing);
    });

    testWidgets('watchlist: one row per ticker with its logo, tap for detail', (
      tester,
    ) async {
      final actions = _Actions();
      await _pumpStories(tester, richStoriesBrief(), actions);
      await _nextTimes(tester, 4);

      expect(find.text('brief_chapter_watch'), findsOneWidget);
      expect(find.byType(QaTickerAvatar), findsNWidgets(2));
      expect(find.text('TSLA'), findsOneWidget);
      expect(find.text('AMD'), findsOneWidget);

      await tester.tap(find.text('TSLA'));
      await tester.pumpAndSettle();
      expect(find.text('daily_brief_how_affects'), findsOneWidget);
      // Un seguido no es tuyo: comparar va con held: false.
      await tester.tap(find.text('news_feed_compare'));
      await tester.pumpAndSettle();
      expect(actions.compares, [('TSLA', false)]);
    });

    testWidgets('market: facts with citation, connection and the topic', (
      tester,
    ) async {
      final actions = _Actions();
      await _pumpStories(tester, richStoriesBrief(), actions);
      await _nextTimes(tester, 5);

      expect(find.text('brief_chapter_market'), findsOneWidget);
      expect(find.text('La Fed dejó las tasas sin cambios.'), findsNothing);
      expect(
        find.textContaining('La Fed dejó las tasas', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('Tenés bonos, que se mueven con las tasas.'),
        findsOneWidget,
      );
      await tester.tap(find.text('brief_see_topic'));
      expect(actions.topics, ['fed_rates']);
      await tester.tap(find.textContaining('Reuters', findRichText: true));
      expect(actions.reads, [('macro', 'Reuters')]);
    });

    testWidgets('"Atento a": earnings and concentration, with logos', (
      tester,
    ) async {
      final actions = _Actions();
      await _pumpStories(tester, richStoriesBrief(), actions);
      await _nextTimes(tester, 6);

      expect(find.text('brief_story_heads_title'), findsOneWidget);
      // Dos resultados y la concentración, cada uno con el logo.
      expect(find.byType(QaTickerAvatar), findsNWidgets(3));
      expect(find.text('daily_brief_signal_concentration'), findsOneWidget);
      expect(find.text('daily_brief_estimated'), findsOneWidget);
      await tester.tap(find.text('daily_brief_earnings_source'));
      expect(actions.reads, [('earnings', 'SEC')]);
    });

    testWidgets('wrap-up: actions, feedback once, and the full notice', (
      tester,
    ) async {
      final actions = _Actions();
      await _pumpStories(tester, richStoriesBrief(), actions, feed: true);
      await _nextTimes(tester, 7);

      expect(_isCurrent(tester, 7), isTrue);
      expect(find.text('brief_story_close_line'), findsOneWidget);
      // El pie completo en el cierre; la línea corta ya no.
      expect(find.text('news_ai_notice'), findsOneWidget);
      expect(find.text('news_ai_notice_short'), findsNothing);
      expect(find.text('daily_brief_teaser_premium'), findsNothing);

      await tester.tap(find.text('daily_brief_see_all'));
      await tester.tap(find.text('daily_brief_ask_porty'));
      expect(actions.seeAll, 1);
      expect(actions.askPorty, 1);

      await tester.tap(find.text('daily_brief_feedback_yes'));
      await tester.pumpAndSettle();
      expect(actions.feedback, [(true, null)]);
      expect(find.text('daily_brief_feedback_thanks'), findsOneWidget);

      // Ir y volver no reinicia la pregunta: una respuesta por apertura.
      await _prev(tester);
      await _next(tester);
      expect(find.text('daily_brief_feedback_thanks'), findsOneWidget);
      expect(find.text('daily_brief_feedback_yes'), findsNothing);
    });

    testWidgets('wrap-up without the feed has no "see all"', (tester) async {
      await _pumpStories(tester, richStoriesBrief(), _Actions());
      await _nextTimes(tester, 7);
      expect(find.text('daily_brief_see_all'), findsNothing);
      expect(find.text('daily_brief_ask_porty'), findsOneWidget);
    });

    testWidgets('Free: the plan notice is in the wrap-up', (tester) async {
      final actions = _Actions();
      await _pumpStories(
        tester,
        richStoriesBrief(withTeaser: true, withNotes: false),
        actions,
      );
      // Sin notas: portada, 2 activos, mercado y cierre.
      expect(_segments(), findsNWidgets(5));
      await _nextTimes(tester, 4);
      await tester.tap(find.text('daily_brief_teaser_premium'));
      expect(actions.teaser, 1);
    });

    testWidgets('numbers only: assets show the moves and nothing invented', (
      tester,
    ) async {
      await _pumpStories(tester, richStoriesBrief(withNotes: false), _Actions());
      await _next(tester);
      expect(find.text('NVDA'), findsOneWidget);
      expect(find.text('brief_story_mover_up'), findsOneWidget);
      expect(find.textContaining('Reuters', findRichText: true), findsNothing);
    });

    testWidgets('courtesy brief says which day it is, on the cover', (
      tester,
    ) async {
      await _pumpStories(tester, richStoriesBrief(courtesy: true), _Actions());
      expect(find.text('daily_brief_courtesy'), findsOneWidget);
    });

    for (final size in [_se, _pro]) {
      for (final brightness in Brightness.values) {
        testWidgets(
          'every screen fits at ${size.width.toInt()} in ${brightness.name}',
          (tester) async {
            await _pumpStories(
              tester,
              richStoriesBrief(withTeaser: true),
              _Actions(),
              brightness: brightness,
              size: size,
              feed: true,
            );
            for (var i = 0; i < 8; i++) {
              expect(tester.takeException(), isNull, reason: 'screen $i');
              if (i == 1) {
                await tester.tap(find.text('brief_story_detail'));
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull, reason: 'sheet');
                await tester.tapAt(const Offset(200, 20));
                await tester.pumpAndSettle();
              }
              if (i < 7) await _next(tester);
            }
          },
        );
      }
    }
  });

  group('DailyBriefScreen (Premium, full)', () {
    for (final brightness in Brightness.values) {
      testWidgets('opens on the cover in ${brightness.name}', (tester) async {
        final controller = _controller(_premiumStore());
        await controller.ensureFor(history(), lots);
        await _pumpScreen(tester, controller, brightness: brightness);

        expect(tester.takeException(), isNull);
        expect(find.text('brief_porty_intro'), findsOneWidget);
        expect(
          find.textContaining(
            AppNumberFormat.percent(
              controller.state.brief!.numbers.pct.abs(),
              signed: false,
            ),
            findRichText: true,
          ),
          findsWidgets,
        );
        // Portada, NVDA, AAPL, mercado y cierre.
        expect(_segments(), findsNWidgets(5));

        await _next(tester);
        expect(find.text('NVDA'), findsOneWidget);
        expect(
          find.textContaining(
            'el día que presentó resultados',
            findRichText: true,
          ),
          findsOneWidget,
        );
        expect(find.text('daily_brief_teaser_premium'), findsNothing);
      });
    }

    testWidgets('every news line shows its outlet citation and opens it', (
      tester,
    ) async {
      final controller = _controller(_premiumStore());
      await controller.ensureFor(history(), lots);
      final launched = <Uri>[];
      await _pumpScreen(tester, controller, launched: launched);
      await _next(tester);

      // La cita del medio va al lado de la frase ("Reuters 1").
      await tester.tap(find.textContaining('Reuters', findRichText: true));
      await tester.pump();
      expect(
        launched.single.toString(),
        startsWith('https://www.reuters.com/'),
      );
    });

    testWidgets('courtesy brief says which day it is', (tester) async {
      final store = FakeDailyBriefStore(
        claims: const [
          BriefClaimGranted(
            courtesy: true,
            attempt: 1,
            courtesyNumber: 3,
            courtesyTotal: 7,
          ),
        ],
        bundleBody: bundleFixture('bundle_brief_full'),
      );
      final controller = _controller(store);
      await controller.ensureFor(history(), lots);
      await _pumpScreen(tester, controller);
      expect(find.text('daily_brief_courtesy_n'), findsOneWidget);
    });

    testWidgets('logs daily_brief_opened with source and variant', (
      tester,
    ) async {
      final controller = _controller(_premiumStore());
      await controller.ensureFor(history(), lots);
      final h = await _pumpScreen(
        tester,
        controller,
        screen: const DailyBriefScreen(day: briefDay, source: 'push'),
      );
      final opened = h.events.of(ProductEvent.dailyBriefOpened).single;
      expect(opened['source'], 'push');
      expect(opened['variant'], 'full');
      expect(opened['courtesy'], false);
    });

    testWidgets('the wrap-up logs the feedback and the citation tap', (
      tester,
    ) async {
      final controller = _controller(_premiumStore());
      await controller.ensureFor(history(), lots);
      final h = await _pumpScreen(tester, controller);
      await _next(tester);
      await tester.tap(find.textContaining('Reuters', findRichText: true));
      await tester.pump();
      expect(
        h.events.of(ProductEvent.dailyBriefItemTapped).single['kind'],
        'headline',
      );

      await tester.tap(_segments().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('daily_brief_feedback_yes'));
      await tester.pumpAndSettle();
      final feedback = h.events.of(ProductEvent.dailyBriefFeedback).single;
      expect(feedback['useful'], true);
    });
  });

  group('DailyBriefScreen (Free, numbers)', () {
    for (final brightness in Brightness.values) {
      testWidgets(
        'no ticker news, one market fact and the plan notice (${brightness.name})',
        (tester) async {
          final controller = _controller(FakeDailyBriefStore());
          await controller.ensureFor(history(), lots);
          await _pumpScreen(tester, controller, brightness: brightness);

          expect(tester.takeException(), isNull);
          // Sin titulares de la cartera: los activos muestran solo el movimiento.
          await _next(tester);
          expect(find.text('daily_brief_how_affects'), findsNothing);
          expect(find.text('brief_story_mover_up'), findsOneWidget);
          // El hecho de mercado con su medio, y en el cierre el aviso.
          await _nextTimes(tester, 2);
          expect(
            find.textContaining('Reuters', findRichText: true),
            findsWidgets,
          );
          await _next(tester);
          expect(find.text('daily_brief_teaser_premium'), findsOneWidget);
        },
      );
    }

    testWidgets('the notice opens the paywall with source daily_brief', (
      tester,
    ) async {
      final controller = _controller(FakeDailyBriefStore());
      await controller.ensureFor(history(), lots);
      final h = await _pumpScreen(tester, controller);

      await tester.tap(_segments().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('daily_brief_teaser_premium'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        h.events.of(ProductEvent.paywallViewed).single['source'],
        PaywallSource.dailyBrief,
      );
      expect(
        h.events.of(ProductEvent.dailyBriefItemTapped).single['kind'],
        'teaser',
      );
    });
  });

  group('DailyBriefScreen (empty)', () {
    testWidgets('no brief today: Porty says so, no empty box', (tester) async {
      final controller = _controller(
        FakeDailyBriefStore(claims: const [BriefClaimNotBusinessDay()]),
      );
      await controller.ensureFor(history(), lots);
      await _pumpScreen(tester, controller);
      expect(find.text('daily_brief_empty_title'), findsOneWidget);
      expect(find.text('daily_brief_empty_body'), findsOneWidget);
      expect(find.byType(PageView), findsNothing);
    });

    testWidgets('server unreachable: error with retry', (tester) async {
      final controller = _controller(
        FakeDailyBriefStore(claims: const [BriefClaimUnavailable()]),
      );
      await controller.ensureFor(history(), lots);
      await _pumpScreen(tester, controller);
      expect(find.text('daily_brief_error_title'), findsOneWidget);
      expect(find.text('retry'), findsOneWidget);
    });
  });

  group('DailyBriefFeedback', () {
    testWidgets('yes answers useful once and thanks', (tester) async {
      final answers = <(bool, String?)>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          home: Scaffold(
            body: DailyBriefFeedback(onAnswer: (u, r) => answers.add((u, r))),
          ),
        ),
      );
      await tester.tap(find.text('daily_brief_feedback_yes'));
      await tester.pumpAndSettle();
      expect(answers, [(true, null)]);
      expect(find.text('daily_brief_feedback_thanks'), findsOneWidget);
      expect(find.text('daily_brief_feedback_yes'), findsNothing);
    });

    testWidgets('no asks why, then reports the reason', (tester) async {
      final answers = <(bool, String?)>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.dark),
          home: Scaffold(
            body: DailyBriefFeedback(onAnswer: (u, r) => answers.add((u, r))),
          ),
        ),
      );
      await tester.tap(find.text('daily_brief_feedback_no'));
      await tester.pumpAndSettle();
      expect(answers, isEmpty);
      await tester.tap(find.text('daily_brief_feedback_reason_too_long'));
      await tester.pumpAndSettle();
      expect(answers, [(false, 'too_long')]);
    });
  });

  group('DailyBriefTodayCard', () {
    Future<void> pumpHome(
      WidgetTester tester,
      DailyBriefController controller, {
      bool feedAvailable = false,
    }) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder:
                (_, _) => Scaffold(
                  body: Column(
                    children: [
                      DailyBriefTodayCard(history: history(), lots: lots),
                    ],
                  ),
                ),
          ),
          GoRoute(
            name: DailyBriefRouter.routeName,
            path: DailyBriefRouter.path,
            builder:
                (_, state) => Text('screen:${(state.extra as Map)['source']}'),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...PaywallHarness().overrides,
            dailyBriefControllerProvider.overrideWith((ref) => controller),
            newsFeedAvailableProvider.overrideWithValue(feedAvailable),
          ],
          child: MaterialApp.router(
            theme: _theme(Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('switch off: nothing is drawn', (tester) async {
      final store = FakeDailyBriefStore(statusResult: DailyBriefStatus.off);
      await pumpHome(tester, _controller(store), feedAvailable: true);
      expect(find.text('today_card_cta'), findsNothing);
      expect(store.claimCalls, 0);
    });

    testWidgets('on: Porty, the top notes and the button open the brief', (
      tester,
    ) async {
      final controller = _controller(_premiumStore());
      await pumpHome(tester, controller);
      expect(find.byType(PortyAvatar), findsOneWidget);
      expect(find.text('today_card_cta'), findsOneWidget);
      // Hasta dos notas, con ticker y medio.
      expect(find.text('NVDA'), findsOneWidget);
      expect(find.textContaining('Reuters'), findsWidgets);
      expect(
        find.textContaining('today_card_phrase', findRichText: true),
        findsOneWidget,
      );

      await tester.tap(find.text('today_card_cta'));
      await tester.pumpAndSettle();
      expect(find.text('screen:home'), findsOneWidget);
    });

    testWidgets('free plan without notes: Porty says how it closed', (
      tester,
    ) async {
      final controller = _controller(FakeDailyBriefStore());
      await pumpHome(tester, controller);
      expect(
        find.textContaining('today_card_phrase_none', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('today_card_cta'), findsOneWidget);
    });

    test('TodayNote lists each news once, why-lines first', () async {
      final controller = _controller(_premiumStore());
      await controller.ensureFor(history(), lots);
      final notes = TodayNote.allOf(controller.state.brief!);
      expect(notes, isNotEmpty);
      expect(notes.map((n) => n.title).toSet().length, notes.length);
    });
  });
}
