// Feed de noticias, Mercado hoy, tema y videos: parseo de los fixtures del
// contrato, gating por plan, orden fijo, reproductor con fallback. Sin
// traducciones cargadas `.tr()` devuelve la clave. Correr:
// flutter test test/features/news_feed
import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_story.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_seen_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/market_today_screen.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_feed_screen.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_topic_screen.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_story_cards.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_video_sheet.dart';
import 'package:portfolio_assistant/features/news_preferences/data/news_preferences_repository.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_numbers_loader.dart';

import '../daily_brief/fakes/daily_brief_fakes.dart';
import '../news_preferences/fakes/news_preferences_fakes.dart';
import '../subscription/paywall_test_harness.dart';

/// Responde un fixture distinto por scope.
class _ScopedStore extends FakeDailyBriefStore {
  _ScopedStore(
    this.bodies, {
    DailyBriefStatus status = const DailyBriefStatus(enabled: true),
  }) : super(statusResult: status);

  final Map<String, Map<String, Object?>> bodies;
  final topics = <String?>[];

  @override
  Future<Map<String, Object?>> bundle(
    String scope, {
    required String day,
    required String lang,
    String? topic,
  }) async {
    bundleCalls.add(scope);
    topics.add(topic);
    final error = bundleError;
    if (error != null) throw error;
    return bodies[scope]!;
  }
}

ThemeData _theme(Brightness b) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c.read(
    b == Brightness.dark ? themeDataDarkProvider : themeDataLightProvider,
  );
}

class _FakeExplainClient extends NewsExplainClient {
  _FakeExplainClient(this.result, {this.pending});
  final NewsExplanation? result;

  /// Si está, el resumen tarda hasta que el test lo complete.
  final Completer<NewsExplanation?>? pending;
  final asked = <NewsExplainRequest>[];

  @override
  Future<NewsExplanation?> explain(NewsExplainRequest request) async {
    asked.add(request);
    return pending != null ? pending!.future : result;
  }
}

Future<PaywallHarness> _pump(
  WidgetTester tester,
  FakeDailyBriefStore store,
  Widget screen, {
  Brightness brightness = Brightness.light,
  SubscriptionTier tier = SubscriptionTier.premium,
  List<Uri>? launched,
  NewsExplanation? explanation,
  _FakeExplainClient? explainClient,
}) async {
  tester.view.physicalSize = const Size(375, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = PaywallHarness(tier: tier);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...h.overrides,
        sharedPreferencesProvider.overrideWithValue(prefs),
        // El brief (la entrada de "Lo tuyo" y el chip del tema) lee este
        // controlador: uno de mentira, sin Supabase.
        dailyBriefControllerProvider.overrideWith(
          (ref) => DailyBriefController(
            store: store,
            numbers: DailyBriefNumbersLoader(quotes: FakeQuotes()),
            writer: FakeDailyBriefWriter(),
            userId: () => 'u',
            aiAllowed: () => true,
            clock: briefNow,
            language: () => 'es',
          ),
        ),
        dailyBriefRepositoryProvider.overrideWithValue(store),
        // El resumen de Porty de cada nota: sin servidor.
        newsExplainClientProvider.overrideWithValue(
          explainClient ?? _FakeExplainClient(explanation),
        ),
        newsPreferencesStoreProvider.overrideWithValue(
          FakeNewsPreferencesStore(),
        ),
        dailyBriefUrlLauncherProvider.overrideWithValue((uri) async {
          launched?.add(uri);
          return true;
        }),
        newsVideoPlayerBuilderProvider.overrideWithValue(
          (context, id, onError) => TextButton(
            key: const Key('fake-player'),
            onPressed: () => onError('player:notEmbeddable(101)'),
            child: Text('player:$id'),
          ),
        ),
      ],
      child: MaterialApp(theme: _theme(brightness), home: screen),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return h;
}

/// Los fixtures por scope, con `holding_videos` opcionales en el feed.
Map<String, Map<String, Object?>> _bodies(
  String feed, {
  List<Map<String, Object?>>? holdingVideos,
}) => {
  'feed': {
    ...bundleFixture(feed),
    if (holdingVideos != null) 'holding_videos': holdingVideos,
  },
  'market': bundleFixture('bundle_market'),
};

Map<String, Object?> _holdingVideo(String ticker) {
  final id = '${ticker.toLowerCase()}aaaaaaaaaaa'.substring(0, 11);
  return {
    'video_id': id,
    'ticker': ticker,
    'title': 'Video sobre $ticker',
    'channel': 'Bloomberg Línea',
    'published_at': '2026-12-01T22:00:00Z',
    'url': 'https://www.youtube.com/watch?v=$id',
    'thumbnail': 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
    'embeddable': true,
  };
}

Map<String, Object?> _article(
  String id,
  String? ticker, {
  String kind = 'held',
}) => {
  'id': id,
  'ticker': ticker,
  'kind': kind,
  'title': 'Nota $id',
  'source': 'Reuters',
  'domain': 'reuters.com',
  'url': 'https://www.reuters.com/$id',
};

/// Va a la pantalla [page] del feed vertical.
Future<void> _goToPage(WidgetTester tester, int page) async {
  tester
      .widget<PageView>(find.byKey(const Key('news-feed-pager')))
      .controller!
      .jumpToPage(page);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('NewsBundle.parse', () {
    test('premium feed: held headlines, digests and videos', () {
      final b = NewsBundle.parse(bundleFixture('bundle_feed_premium'));
      expect(b.isLocked, isFalse);
      expect(b.mine.map((a) => a.ticker), ['NVDA', 'AAPL']);
      expect(b.mine.first.preferred, isTrue);
      expect(b.topics.first.status, NewsDigestStatus.ok);
      expect(b.topics.last.status, NewsDigestStatus.empty);
      expect(b.videos.single.embeddable, isTrue);
      expect(
        b.sourceOf(b.topics.first.lines.first.sourceIds)?.source,
        'Reuters',
      );
    });

    test('free feed: only a count, no tickers', () {
      final b = NewsBundle.parse(bundleFixture('bundle_feed_free'));
      expect(b.isLocked, isTrue);
      expect(b.lockedCount, 2);
      expect(b.mine, isEmpty);
    });

    test('market keeps catalog order and null pct', () {
      final b = NewsBundle.parse(bundleFixture('bundle_market'));
      expect(b.instruments.first.symbol, '^GSPC');
      expect(b.instruments.map((i) => i.symbol).toList().indexOf('^TNX'), 4);
      expect(b.instruments[4].pct, isNull);
      expect(b.pulse, hasLength(2));
    });

    test('un título que es solo el nombre del medio no es una nota', () {
      expect(
        NewsArticle.tryParse({
          'id': 'a',
          'title': 'CNBC',
          'source': 'CNBC',
          'url': 'https://link.cnbc.com/public/1',
        }),
        isNull,
      );
    });

    test('image_url is optional and only https', () {
      final ok = NewsArticle.tryParse({
        'id': 'a',
        'title': 't',
        'source': 's',
        'url': 'https://x.com/a',
        'image_url': 'https://img.x.com/a.jpg',
      });
      expect(ok!.imageUrl, 'https://img.x.com/a.jpg');
      for (final bad in ['http://img.x.com/a.jpg', '', 'javascript:1', 3]) {
        final a = NewsArticle.tryParse({
          'id': 'a',
          'title': 't',
          'source': 's',
          'url': 'https://x.com/a',
          'image_url': bad,
        });
        expect(a!.imageUrl, isNull, reason: '$bad');
      }
    });

    test('mine_status distinguishes empty from unavailable', () {
      expect(
        NewsBundle.parse(bundleFixture('bundle_feed_unavailable')).mineStatus,
        NewsListStatus.unavailable,
      );
      expect(
        NewsBundle.parse(bundleFixture('bundle_feed_empty')).mineStatus,
        NewsListStatus.empty,
      );
      expect(
        NewsBundle.parse(bundleFixture('bundle_feed_free')).mineStatus,
        isNull,
      );
    });

    test('topic scope parses topic_news without ticker', () {
      final b = NewsBundle.parse(bundleFixture('bundle_topic'));
      expect(b.topicNews, hasLength(2));
      expect(b.topicNews.first.ticker, isNull);
    });

    test('broken blocks arrive empty and a bad video id is not embeddable', () {
      final b = NewsBundle.parse({
        'mine': 'x',
        'videos': [1],
        'topics': null,
      });
      expect(b.mine, isEmpty);
      expect(b.videos, isEmpty);
      const v = NewsVideo(videoId: 'a b', title: 't', channel: 'c', url: 'u');
      expect(v.embeddable, isFalse);
    });

    test('video embeddable follows the server flag when present', () {
      Map<String, Object?> raw(Object? flag) => {
        'video_id': 'abcdefghijk',
        'title': 't',
        'channel': 'c',
        'url': 'https://youtu.be/abcdefghijk',
        if (flag != null) 'embeddable': flag,
      };
      expect(NewsVideo.tryParse(raw(false))!.embeddable, isFalse);
      expect(NewsVideo.tryParse(raw(true))!.embeddable, isTrue);
      // Bundle viejo: sin el campo, manda el formato del id.
      expect(NewsVideo.tryParse(raw(null))!.embeddable, isTrue);
      // Campo con tipo raro: se ignora.
      expect(NewsVideo.tryParse(raw('no'))!.embeddable, isTrue);
    });
  });

  group('NewsBundle searching and SEC', () {
    test('searching bundle parses status, tickers and retry', () {
      final b = NewsBundle.parse(bundleFixture('bundle_feed_searching'));
      expect(b.mineStatus, NewsListStatus.searching);
      expect(b.isSearching, isTrue);
      expect(b.searching!.tickers, ['GGAL.BA']);
      expect(b.searching!.retryAfter, const Duration(seconds: 10));
    });

    test('missing fields keep the old behavior', () {
      final b = NewsBundle.parse(bundleFixture('bundle_feed_empty'));
      expect(b.searching, isNull);
      expect(b.isSearching, isFalse);
      expect(
        NewsSearching.tryParse({'tickers': 3})!.retryAfter,
        NewsSearching.defaultRetryAfter,
      );
    });

    test('SEC filing parses kind and form; press notes are not filings', () {
      final b = NewsBundle.parse(bundleFixture('bundle_feed_sec'));
      final sec = b.mine.firstWhere((a) => a.source == 'SEC');
      expect(sec.isFiling, isTrue);
      expect(sec.filingForm, '8-K');
      expect(sec.imageUrl, isNull);
      expect(b.mine.where((a) => a.isFiling), hasLength(1));
    });
  });

  group('NewsScopeNotifier searching', () {
    NewsBundle searching() =>
        NewsBundle.parse(bundleFixture('bundle_feed_searching'));
    NewsBundle done() => NewsBundle.parse(bundleFixture('bundle_feed_sec'));

    test('asks the same scope every retry_after_s until a result', () {
      fakeAsync((async) {
        var calls = 0;
        final n = NewsScopeNotifier(
          () async => ++calls < 3 ? searching() : done(),
        );
        async.flushMicrotasks();
        expect(calls, 1);
        expect(n.state.searching, isTrue);
        async.elapse(const Duration(seconds: 9));
        expect(calls, 1);
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(calls, 2);
        async.elapse(const Duration(seconds: 10));
        async.flushMicrotasks();
        expect(calls, 3);
        expect(n.state.searching, isFalse);
        async.elapse(const Duration(minutes: 5));
        expect(calls, 3);
        n.dispose();
      });
    });

    test('stops after 4 retries and gives up', () {
      fakeAsync((async) {
        var calls = 0;
        final n = NewsScopeNotifier(() async {
          calls++;
          return searching();
        });
        async.flushMicrotasks();
        for (var i = 0; i < 8; i++) {
          async.elapse(const Duration(seconds: 10));
          async.flushMicrotasks();
        }
        expect(calls, 5);
        expect(n.state.searchGaveUp, isTrue);
        expect(n.state.searching, isFalse);
        n.dispose();
      });
    });

    test('dispose cancels the pending retry', () {
      fakeAsync((async) {
        var calls = 0;
        final n = NewsScopeNotifier(() async {
          calls++;
          return searching();
        });
        async.flushMicrotasks();
        n.dispose();
        async.elapse(const Duration(minutes: 1));
        expect(calls, 1);
      });
    });
  });

  group('NewsScopeNotifier', () {
    test('disabled and failed map to phases', () async {
      Future<NewsScopeState> run(Object error) async {
        final n = NewsScopeNotifier(() async => throw error);
        await Future<void>.delayed(Duration.zero);
        return n.state;
      }

      expect((await run(const DailyBriefDisabled())).disabled, isTrue);
      expect((await run(const DailyBriefNetworkFailure())).failed, isTrue);
    });
  });

  group('NewsFeedScreen', () {
    for (final brightness in Brightness.values) {
      testWidgets(
        'Porty opens, then one story per screen in ${brightness.name}',
        (tester) async {
          final store = _ScopedStore(_bodies('bundle_feed_premium'));
          final h = await _pump(
            tester,
            store,
            const NewsFeedScreen(),
            brightness: brightness,
          );
          expect(tester.takeException(), isNull);
          // Pantalla 1: Porty abre con lo tuyo y la pista para deslizar.
          expect(
            find.text('news_story_intro_many news_story_intro_lead'),
            findsOneWidget,
          );
          expect(find.text('news_story_swipe_hint'), findsOneWidget);
          // Ni pestañas ni la lista vieja.
          expect(find.text('news_feed_tab_topics'), findsNothing);
          await _goToPage(tester, 1);
          expect(tester.takeException(), isNull);
          expect(
            find.text(
              'Nvidia supera las previsiones de ingresos y sube en el after hours',
            ),
            findsOneWidget,
          );
          expect(find.text('Reuters'), findsWidgets);
          expect(find.text('news_story_line_held'), findsOneWidget);
          expect(find.text('news_feed_how_affects'), findsOneWidget);
          expect(find.text('news_feed_compare'), findsOneWidget);
          expect(
            h.events.logged.map((e) => e.$1),
            contains(ProductEvent.newsFeedOpened),
          );
        },
      );
    }

    testWidgets('the swipe hint moves to the next story', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_premium'));
      await _pump(tester, store, const NewsFeedScreen());
      await tester.tap(find.text('news_story_swipe_hint'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('news_feed_how_affects'), findsOneWidget);
    });

    testWidgets('free sees the count and the paywall, never a headline', (
      tester,
    ) async {
      final store = _ScopedStore(_bodies('bundle_feed_free'));
      final h = await _pump(
        tester,
        store,
        const NewsFeedScreen(),
        tier: SubscriptionTier.free,
      );
      expect(find.text('news_feed_locked'), findsOneWidget);
      expect(find.textContaining('NVDA'), findsNothing);
      await tester.tap(find.text('daily_brief_teaser_cta'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        h.events.logged.any((e) => e.$2['source'] == PaywallSource.newsFeed),
        isTrue,
      );
    });

    testWidgets('free still gets the videos of its holdings', (tester) async {
      final store = _ScopedStore(
        _bodies('bundle_feed_free', holdingVideos: [_holdingVideo('NVDA')]),
      );
      await _pump(
        tester,
        store,
        const NewsFeedScreen(),
        tier: SubscriptionTier.free,
      );
      await _goToPage(tester, 1);
      expect(find.text('NVDA'), findsOneWidget);
      expect(find.text('Video sobre NVDA'), findsOneWidget);
      expect(find.text('news_story_video_line'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    });

    testWidgets('a holding video rides on its story; the rest go alone', (
      tester,
    ) async {
      final store = _ScopedStore(
        _bodies(
          'bundle_feed_premium',
          holdingVideos: [_holdingVideo('NVDA'), _holdingVideo('MSFT')],
        ),
      );
      await _pump(tester, store, const NewsFeedScreen());
      await _goToPage(tester, 1);
      expect(find.text('Video sobre NVDA'), findsNothing); // va como video
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(
        find.text(
          'Nvidia supera las previsiones de ingresos y sube en el after hours',
        ),
        findsOneWidget,
      );
      await _goToPage(tester, 3);
      expect(find.text('Video sobre MSFT'), findsOneWidget);
    });

    testWidgets('play shows the player and its failure falls back', (
      tester,
    ) async {
      final store = _ScopedStore(
        _bodies('bundle_feed_premium', holdingVideos: [_holdingVideo('NVDA')]),
      );
      final h = await _pump(tester, store, const NewsFeedScreen());
      await _goToPage(tester, 1);
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      expect(find.byKey(const Key('fake-player')), findsOneWidget);
      // El reproductor falla (153, no embebible): queda "Ver en YouTube".
      await tester.tap(find.byKey(const Key('fake-player')));
      await tester.pump();
      expect(find.byKey(const Key('fake-player')), findsNothing);
      expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
      // Y queda registrado el motivo, para diagnosticar en el dispositivo.
      final failed = h.events.logged.where(
        (e) => e.$1 == ProductEvent.newsVideoFailed,
      );
      expect(failed, hasLength(1));
      expect(failed.single.$2['reason'], 'player:notEmbeddable(101)');
      expect(failed.single.$2['where'], 'feed');
      expect(failed.single.$2['video_id'], isNotEmpty);
    });

    testWidgets('read opens the source outside the app', (tester) async {
      final launched = <Uri>[];
      final store = _ScopedStore(_bodies('bundle_feed_premium'));
      await _pump(tester, store, const NewsFeedScreen(), launched: launched);
      await _goToPage(tester, 1);
      await tester.tap(
        find.text(
          'Nvidia supera las previsiones de ingresos y sube en el after hours',
        ),
      );
      await tester.pump();
      expect(launched.single.host, 'www.reuters.com');
    });

    testWidgets('error shows retry and loads again', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_premium'))
        ..bundleError = const DailyBriefNetworkFailure();
      await _pump(tester, store, const NewsFeedScreen());
      expect(find.text('news_feed_error'), findsOneWidget);
      store.bundleError = null;
      await tester.tap(find.text('retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('news_feed_error'), findsNothing);
      expect(store.bundleCalls, ['feed', 'feed']);
    });

    testWidgets('an old topics link opens on the first topic', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_premium'));
      await _pump(tester, store, const NewsFeedScreen(tab: 'topics'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Fed y tasas'), findsOneWidget);
      expect(
        find.text('La Reserva Federal mantuvo las tasas sin cambios.'),
        findsOneWidget,
      );
      expect(find.text('news_story_topic_cta'), findsOneWidget);
    });

    testWidgets('an old videos link opens on a video', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_premium'));
      await _pump(tester, store, const NewsFeedScreen(tab: 'videos'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.text('Qué pasó hoy en los mercados'), findsOneWidget);
    });

    testWidgets('the market story loads the market when reached', (
      tester,
    ) async {
      final store = _ScopedStore(_bodies('bundle_feed_premium'));
      final h = await _pump(tester, store, const NewsFeedScreen());
      expect(store.bundleCalls, isNot(contains('market')));
      await _goToPage(tester, 3);
      expect(find.text('news_story_market_title'), findsOneWidget);
      expect(store.bundleCalls, contains('market'));
      expect(
        h.events.logged.map((e) => e.$1),
        contains(ProductEvent.marketTodayOpened),
      );
    });

    testWidgets('it ends: Porty says you are caught up', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_premium'));
      await _pump(tester, store, const NewsFeedScreen());
      await _goToPage(tester, 6);
      expect(find.text('news_story_outro_title'), findsOneWidget);
      expect(find.text('news_ai_notice'), findsOneWidget);
      await tester.tap(find.text('news_story_restart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('news_story_swipe_hint'), findsOneWidget);
    });

    testWidgets('mine unavailable says so and retries', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_unavailable'));
      await _pump(tester, store, const NewsFeedScreen());
      expect(find.text('news_feed_unavailable_mine'), findsOneWidget);
      expect(find.text('news_story_intro_empty'), findsNothing);
      expect(find.text('retry'), findsOneWidget);

      // El servidor contesta en el acto lo mismo: igual se ve que buscó, y
      // el texto cambia (antes tocar el botón no mostraba nada).
      final calls = store.bundleCalls.length;
      await tester.tap(find.text('retry'));
      await tester.pump();
      expect(store.bundleCalls.length, calls + 1);
      expect(find.text('news_feed_searching_generic'), findsOneWidget);
      expect(find.text('retry'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('news_feed_unavailable_again'), findsOneWidget);
      expect(find.text('retry'), findsOneWidget);
    });

    testWidgets('searching shows Porty thinking and then gives up to empty', (
      tester,
    ) async {
      final store = _ScopedStore(_bodies('bundle_feed_searching'));
      await _pump(tester, store, const NewsFeedScreen());
      expect(find.text('news_feed_searching'), findsOneWidget);
      expect(find.text('news_story_intro_empty'), findsNothing);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 10));
        await tester.pump();
      }
      expect(store.bundleCalls.where((c) => c == 'feed'), hasLength(5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('news_story_intro_empty'), findsOneWidget);
      expect(find.text('news_feed_searching'), findsNothing);
    });

    testWidgets('new stories wait while reading and open on a tap', (
      tester,
    ) async {
      Map<String, Object?> feed(List<Map<String, Object?>> mine) => {
        ...bundleFixture('bundle_feed_premium'),
        'mine': mine,
        'topics': <Object>[],
        'videos': <Object>[],
      };
      final store = _ScopedStore({
        'feed': feed([_article('a', 'NVDA')]),
        'market': bundleFixture('bundle_market'),
      });
      await _pump(tester, store, const NewsFeedScreen());
      final c = ProviderScope.containerOf(
        tester.element(find.byType(NewsFeedScreen)),
      );
      expect(find.byKey(const Key('news-new-stories')), findsNothing);
      await _goToPage(tester, 1);
      expect(find.text('Nota a'), findsOneWidget);

      store.bodies['feed'] = feed([_article('b', 'AAPL'), _article('a', 'NVDA')]);
      await c.read(newsFeedProvider.notifier).load();
      await tester.pump();
      await tester.pump();
      expect(find.text('Nota a'), findsOneWidget);
      await tester.tap(find.byKey(const Key('news-new-stories')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('news-new-stories')), findsNothing);
      expect(find.textContaining('news_story_intro_new_one'), findsOneWidget);
      await _goToPage(tester, 1);
      expect(find.text('Nota b'), findsOneWidget);
      expect(find.text('news_story_new'), findsOneWidget);
    });

    testWidgets('a hidden tab neither marks as seen nor asks for summaries', (
      tester,
    ) async {
      final store = _ScopedStore(_bodies('bundle_feed_premium'));
      final client = _FakeExplainClient(null);
      await _pump(
        tester,
        store,
        const TickerMode(enabled: false, child: NewsFeedScreen()),
        explainClient: client,
      );
      final c = ProviderScope.containerOf(
        tester.element(find.byType(NewsFeedScreen)),
      );
      expect(c.read(newsSeenUrlsProvider), isEmpty);
      expect(client.asked, isEmpty);
    });

    testWidgets('closing the session stops asking', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_searching'));
      await _pump(tester, store, const NewsFeedScreen());
      final before = store.bundleCalls.length;
      // Se libera el provider (no alcanza con salir de la pestaña: la
      // búsqueda sigue para que las notas estén al volver).
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      expect(store.bundleCalls.length, before);
    });

    for (final brightness in Brightness.values) {
      testWidgets('SEC note shows chip and Read on SEC in ${brightness.name}', (
        tester,
      ) async {
        final store = _ScopedStore(_bodies('bundle_feed_sec'));
        await _pump(
          tester,
          store,
          const NewsFeedScreen(),
          brightness: brightness,
        );
        // El comunicado es la tercera nota (después de NVDA y AAPL).
        await _goToPage(tester, 3);
        expect(find.text('news_filing_chip_form'), findsOneWidget);
        expect(find.byIcon(Icons.description_outlined), findsOneWidget);
        expect(find.text('news_story_line_filing'), findsOneWidget);
        // Sin foto ni video: el logo chico al lado de los chips y el titular
        // abajo (antes el logo ocupaba media pantalla).
        expect(find.byType(QaTickerAvatar), findsOneWidget);
        final logo = tester.getRect(find.byType(QaTickerAvatar));
        expect(logo.height, 44);
        expect(
          logo.right,
          lessThan(tester.getTopLeft(find.text('news_filing_chip_form')).dx),
        );
        expect(
          // El titular y el botón "Leer en la SEC".
          find.bySemanticsLabel(RegExp('news_feed_read_sec')),
          findsNWidgets(2),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Porty\'s summary replaces the generic line and travels to '
        '"how does it affect me?"', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_sec'));
      await _pump(
        tester,
        store,
        const NewsFeedScreen(),
        explanation: const NewsExplanation(
          summary: 'Amazon anunció que recompra acciones por US\$10.000 M.',
          points: ['Recompra de acciones'],
        ),
      );
      await _goToPage(tester, 3);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Amazon anunció que recompra acciones por US\$10.000 M.'),
        findsOneWidget,
      );
      expect(find.text('news_story_line_filing'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('summaries are asked ahead; while one is pending Porty says '
        'he is reading the note', (tester) async {
      final pending = Completer<NewsExplanation?>();
      final client = _FakeExplainClient(null, pending: pending);
      final store = _ScopedStore(_bodies('bundle_feed_sec'));
      await _pump(tester, store, const NewsFeedScreen(), explainClient: client);
      // Antes de llegar a la nota, su resumen ya se pidió.
      expect(client.asked, isNotEmpty);
      final asked = client.asked.length;
      await _goToPage(tester, 3);
      expect(find.text('news_explain_reading'), findsOneWidget);
      expect(find.text('news_story_line_filing'), findsNothing);
      pending.complete(
        const NewsExplanation(summary: 'Amazon recompra acciones.', points: []),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Amazon recompra acciones.'), findsWidgets);
      expect(find.text('news_explain_reading'), findsNothing);
      // Lo ya pedido no se vuelve a pedir.
      expect(
        client.asked.map((r) => r.url).toSet().length,
        client.asked.length,
      );
      expect(client.asked.length, greaterThanOrEqualTo(asked));
    });

    testWidgets('dragging past the end of a long summary goes to the next '
        'note', (tester) async {
      final long = List.filled(12, 'Amazon recompra acciones').join(', ');
      final store = _ScopedStore(_bodies('bundle_feed_sec'));
      await _pump(
        tester,
        store,
        const NewsFeedScreen(),
        explanation: NewsExplanation(summary: '$long.', points: const []),
      );
      tester.view.physicalSize = const Size(375, 667);
      await tester.pump();
      await _goToPage(tester, 3);
      final pager =
          tester
              .widget<PageView>(find.byKey(const Key('news-feed-pager')))
              .controller!;
      expect(pager.page, 3);
      // Primero se desliza el texto; contra su final, la nota siguiente.
      var drags = 0;
      while (pager.page == 3 && drags < 6) {
        // Desde el medio del área del texto (su SingleChildScrollView).
        final area = find.ancestor(
          of: find.text('$long.'),
          matching: find.byType(SingleChildScrollView),
        );
        await tester.dragFrom(
          tester.getCenter(area.first),
          const Offset(0, -150),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        drags++;
      }
      // Hizo falta más de un arrastre: el primero desliza el texto.
      expect(drags, greaterThan(1));
      expect(pager.page, 4);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long topic summary is never cut with an ellipsis: it '
        'scrolls inside the card', (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final long = List.filled(
        6,
        'El Brent cayó cerca de 2 % y rondó su nivel más bajo en cuatro meses',
      ).join(', ');
      final digest = NewsTopicDigest(
        topicId: 'oil',
        label: 'Petróleo y energía',
        status: NewsDigestStatus.values.first,
        lines: [
          for (var i = 0; i < 3; i++)
            NewsDigestLine(text: '$i $long.', sourceIds: const []),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          home: Scaffold(
            body: SizedBox(
              height: 420,
              child: NewsTopicCard(
                digest: digest,
                bundle: NewsBundle.parse(bundleFixture('bundle_topic')),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 3; i++) {
        final text = tester.widget<Text>(find.text('$i $long.'));
        expect(text.maxLines, isNull);
        expect(text.overflow, isNot(TextOverflow.ellipsis));
      }
      // No entra en 420: se desliza hasta el botón del tema.
      await tester.dragUntilVisible(
        find.text('news_story_topic_cta'),
        find.byType(SingleChildScrollView),
        const Offset(0, -200),
      );
      expect(find.text('news_story_topic_cta').hitTestable(), findsOneWidget);
    });

    testWidgets('mine empty (no news in 48 h) is not an error', (tester) async {
      final store = _ScopedStore(_bodies('bundle_feed_empty'));
      await _pump(tester, store, const NewsFeedScreen());
      expect(find.text('news_story_intro_empty'), findsOneWidget);
      expect(find.text('news_feed_unavailable_mine'), findsNothing);
    });
  });

  group('buildNewsStories', () {
    NewsBundle bundle(String name, {List<Map<String, Object?>>? videos}) =>
        NewsBundle.parse(_bodies(name, holdingVideos: videos)['feed']!);

    test('orders by weight, watchlist last, and ends', () {
      final b = NewsBundle.parse({
        'mine': [
          _article('w', 'TSLA', kind: 'watch'),
          _article('a', 'AAPL'),
          _article('n', 'NVDA'),
          _article('x', 'XYZ'),
        ],
        'mine_status': 'ok',
      });
      final stories = buildNewsStories(
        b,
        weights: const {'NVDA': 18, 'AAPL': 6},
      );
      expect(stories.first, isA<NewsIntroStory>());
      final intro = stories.first as NewsIntroStory;
      expect(intro.leadTicker, 'NVDA');
      expect(intro.leadWeight, 18);
      expect(stories.whereType<NewsArticleStory>().map((s) => s.article.id), [
        'n',
        'a',
        'x',
        'w',
      ]);
      expect(stories.last, isA<NewsOutroStory>());
    });

    test('a video goes with the first story of its ticker, once', () {
      final b = bundle(
        'bundle_feed_premium',
        videos: [_holdingVideo('NVDA'), _holdingVideo('MSFT')],
      );
      final stories = buildNewsStories(b);
      final articles = stories.whereType<NewsArticleStory>().toList();
      expect(articles.first.video?.ticker, 'NVDA');
      expect(articles[1].video, isNull);
      final alone = stories.whereType<NewsHoldingVideoStory>().toList();
      expect(alone.single.video.ticker, 'MSFT');
    });

    test('free: no stories from mine, but its holding videos', () {
      final b = bundle('bundle_feed_free', videos: [_holdingVideo('NVDA')]);
      final stories = buildNewsStories(b);
      expect((stories.first as NewsIntroStory).kind, NewsIntroKind.locked);
      expect(stories.whereType<NewsArticleStory>(), isEmpty);
      expect(stories.whereType<NewsHoldingVideoStory>(), hasLength(1));
    });

    test('pieces off leave out market, topics and videos', () {
      final b = bundle('bundle_feed_premium', videos: [_holdingVideo('MSFT')]);
      final stories = buildNewsStories(
        b,
        pieces: const NewsStoryPieces(
          market: false,
          topics: false,
          videos: false,
        ),
      );
      expect(stories.whereType<NewsMarketStory>(), isEmpty);
      expect(stories.whereType<NewsTopicStory>(), isEmpty);
      expect(stories.whereType<NewsVideoStory>(), isEmpty);
      expect(stories.whereType<NewsHoldingVideoStory>(), isEmpty);
      // Un tema sin resumen no tiene pantalla.
      final all = buildNewsStories(b);
      expect(all.whereType<NewsTopicStory>(), hasLength(1));
    });

    test('holding_videos without ticker are dropped', () {
      final b = NewsBundle.parse({
        'holding_videos': [
          _holdingVideo('NVDA'),
          {..._holdingVideo('X'), 'ticker': null},
        ],
      });
      expect(b.holdingVideos.single.ticker, 'NVDA');
    });

    test('Porty line never claims a cause and follows the numbers', () {
      String fmt(double v, {bool signed = true}) => '$v';
      NewsArticle a({String? ticker = 'NVDA', String kind = 'held'}) =>
          NewsArticle.tryParse(_article('a', ticker, kind: kind))!;
      String key(NewsArticle art, {double? w, double? d}) =>
          newsStoryLineKey(art, weight: w, dayPct: d, formatPct: fmt).$1;
      expect(key(a(), d: 3.4, w: 18), 'news_story_line_moved');
      expect(key(a(), d: 0.4, w: 18), 'news_story_line_big');
      expect(key(a(), w: 8), 'news_story_line_mid');
      expect(key(a(), w: 2), 'news_story_line_small');
      expect(key(a()), 'news_story_line_held');
      expect(key(a(kind: 'watch'), w: 30), 'news_story_line_watch');
      expect(key(a(ticker: null)), 'news_story_line_generic');
    });
  });

  group('MarketTodayScreen', () {
    testWidgets('why first, then instruments in catalog order, no rankings', (
      tester,
    ) async {
      final store = _ScopedStore({'market': bundleFixture('bundle_market')});
      final h = await _pump(tester, store, const MarketTodayScreen());
      expect(find.text('market_today_why_title'), findsOneWidget);
      final why = tester.getTopLeft(find.text('market_today_why_title')).dy;
      final inst =
          tester.getTopLeft(find.text('market_today_instruments_title')).dy;
      expect(why, lessThan(inst));
      final order =
          [
            'S&P 500',
            'Nasdaq',
            'Dow Jones',
            'Petróleo WTI',
            'Bono a 10 años de EE. UU.',
            'Bitcoin',
          ].map((l) => tester.getTopLeft(find.text(l)).dy).toList();
      expect(order, [...order]..sort());
      expect(find.text('—'), findsOneWidget);
      expect(
        h.events.logged.map((e) => e.$1),
        contains(ProductEvent.marketTodayOpened),
      );
    });

    testWidgets('empty market says so', (tester) async {
      final store = _ScopedStore({
        'market': {
          'market': {'instruments': [], 'pulse': []},
          'videos': [],
        },
      });
      await _pump(tester, store, const MarketTodayScreen());
      expect(find.text('market_today_empty'), findsOneWidget);
    });
  });

  group('NewsTopicScreen', () {
    testWidgets('shows digest, headlines and asks the right topic', (
      tester,
    ) async {
      final store = _ScopedStore({'topic': bundleFixture('bundle_topic')});
      await _pump(tester, store, const NewsTopicScreen(topicId: 'fed_rates'));
      expect(store.topics, ['fed_rates']);
      expect(find.text('news_topic_screen_headlines'), findsOneWidget);
      expect(
        find.text('Fed holds rates steady and signals patience'),
        findsOneWidget,
      );
    });

    testWidgets('free compare on a topic opens the paywall', (tester) async {
      final store = _ScopedStore({'topic': bundleFixture('bundle_topic')});
      final h = await _pump(
        tester,
        store,
        const NewsTopicScreen(topicId: 'fed_rates'),
        tier: SubscriptionTier.free,
      );
      await tester.tap(find.text('news_feed_compare').first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        h.events.logged.any((e) => e.$2['source'] == PaywallSource.newsCompare),
        isTrue,
      );
    });
  });

  group('NewsVideoSheet', () {
    const video = NewsVideo(
      videoId: 'dQw4w9WgXcQ',
      title: 'Qué pasó hoy en los mercados',
      channel: 'Reuters',
      url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );

    testWidgets('embeds the player and keeps "open on YouTube"', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeDailyBriefStore(),
        const Scaffold(body: NewsVideoSheet(video: video)),
      );
      expect(find.text('player:dQw4w9WgXcQ'), findsOneWidget);
      expect(find.text('news_video_open'), findsOneWidget);
    });

    testWidgets('player error falls back to the YouTube link', (tester) async {
      final launched = <Uri>[];
      final h = await _pump(
        tester,
        FakeDailyBriefStore(),
        const Scaffold(body: NewsVideoSheet(video: video)),
        launched: launched,
      );
      await tester.tap(find.byKey(const Key('fake-player')));
      await tester.pump();
      expect(find.byKey(const Key('fake-player')), findsNothing);
      expect(find.text('news_video_unavailable'), findsOneWidget);
      final failed = h.events.logged.singleWhere(
        (e) => e.$1 == ProductEvent.newsVideoFailed,
      );
      expect(failed.$2['where'], 'sheet');
      await tester.tap(find.text('news_video_open'));
      await tester.pump();
      expect(launched.single.host, 'www.youtube.com');
    });

    testWidgets('an id that cannot be embedded goes straight to the link', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeDailyBriefStore(),
        const Scaffold(
          body: NewsVideoSheet(
            video: NewsVideo(
              videoId: 'bad',
              title: 't',
              channel: 'c',
              url: 'https://www.youtube.com/watch?v=bad',
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('fake-player')), findsNothing);
      expect(find.text('news_video_unavailable'), findsOneWidget);
    });
  });
}
