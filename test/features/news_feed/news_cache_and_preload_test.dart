// Noticias guardadas en el teléfono, lo nuevo por atrás y el aviso de
// "noticias nuevas". Correr:
// flutter test test/features/news_feed/news_cache_and_preload_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_local_cache.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_story.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_seen_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime.utc(2026, 12, 28, 12);

Map<String, Object?> _note(
  String slug, {
  String ticker = 'NVDA',
  int hoursAgo = 2,
  bool filing = false,
}) => {
  'id': 'h1',
  'ticker': ticker,
  'kind': 'held',
  'title': 'Nota $slug',
  'source': 'Reuters',
  'domain': 'reuters.com',
  'url': 'https://www.reuters.com/$slug',
  'published_at': _now.subtract(Duration(hours: hoursAgo)).toIso8601String(),
  if (filing) 'source_kind': 'filing',
};

Map<String, Object?> _body(
  List<Map<String, Object?>> mine, {
  String? status,
  List<String>? searching,
  bool locked = false,
}) => {
  'plan': {'tier': locked ? 'free' : 'premium'},
  'mine': mine,
  'mine_status': status ?? (mine.isEmpty ? 'empty' : 'ok'),
  'locked': locked ? {'mine_tickers_48h': 2} : null,
  if (searching != null)
    'searching': {'tickers': searching, 'retry_after_s': 10},
};

List<String> _slugs(NewsBundle? b) => [
  for (final a in b?.mine ?? const <NewsArticle>[]) a.url.split('/').last,
];

Future<NewsLocalCache> _cache({
  String userId = 'u',
  DateTime? at,
  bool reset = true,
}) async {
  if (reset) SharedPreferences.setMockInitialValues({});
  return NewsLocalCache(
    preferences: await SharedPreferences.getInstance(),
    userId: userId,
    clock: () => at ?? _now,
  );
}

class _Feed {
  _Feed(this.cache);
  final NewsLocalCache cache;
  final answers = <Object>[];
  var calls = 0;
  var seen = <String>{};
  var now = _now;

  NewsFeedNotifier build() {
    final n = NewsFeedNotifier(
      fetch: (_) async {
        calls++;
        final a = answers.length > 1 ? answers.removeAt(0) : answers.first;
        if (a is Map<String, Object?>) return a;
        throw a;
      },
      cache: cache,
      seen: () => seen,
      language: () => 'es',
      clock: () => now,
    );
    addTearDown(n.dispose);
    return n;
  }
}

String _url(String slug) => 'https://www.reuters.com/$slug';

class _ExplainClient extends NewsExplainClient {
  NewsExplanation? result;
  var calls = 0;
  @override
  Future<NewsExplanation?> explain(NewsExplainRequest request) async {
    calls++;
    return result;
  }
}

void main() {
  group('NewsLocalCache', () {
    test('keeps the feed per user and language', () async {
      final cache = await _cache();
      cache.writeFeed('es', _body([_note('a')]));
      expect(cache.readFeed('es')!['mine'], hasLength(1));
      expect(cache.readFeed('en'), isNull);
      final other = await _cache(userId: 'otro', reset: false);
      expect(other.readFeed('es'), isNull);
    });

    test('drops notes older than 48 h and a feed saved days ago', () async {
      final cache = await _cache();
      cache.writeFeed(
        'es',
        _body([
          _note('hoy'),
          _note('vieja', hoursAgo: 60),
          _note('sec', hoursAgo: 24 * 5, filing: true),
        ]),
      );
      expect(_slugs(NewsBundle.parse(cache.readFeed('es')!)), ['hoy', 'sec']);
      final later = await _cache(
        at: _now.add(const Duration(hours: 49)),
        reset: false,
      );
      expect(later.readFeed('es'), isNull);
    });

    test('all expired is not "no news"; closed writes nothing', () async {
      final cache = await _cache();
      cache.writeFeed('es', _body([_note('vieja', hoursAgo: 60)]));
      expect(cache.readFeed('es'), isNull);
      cache.close();
      cache.writeFeed('en', _body([_note('a')]));
      expect((await _cache(reset: false)).readFeed('en'), isNull);
    });

    test('ignores broken data', () async {
      SharedPreferences.setMockInitialValues({'news_feed_v1_u_es': '{nope'});
      expect((await _cache(reset: false)).readFeed('es'), isNull);
    });

    test('keeps summaries 7 days and at most 60', () async {
      final cache = await _cache();
      for (var i = 0; i < 65; i++) {
        cache.writeExplanation('u$i', 'es', NewsExplanation(summary: 's$i'));
      }
      expect(cache.readExplanation('u0', 'es'), isNull);
      expect(cache.readExplanation('u64', 'es')!.summary, 's64');
      expect(cache.readExplanation('u64', 'en'), isNull);
      final later = await _cache(
        at: _now.add(const Duration(days: 8)),
        reset: false,
      );
      expect(later.readExplanation('u64', 'es'), isNull);
    });
  });

  group('mergeNewsFeed', () {
    final before = _body([_note('a'), _note('b', ticker: 'AAPL')]);
    List<String> merged(Map<String, Object?> next) =>
        _slugs(NewsBundle.parse(mergeNewsFeed(before, next, _now)));

    test('keeps the notes when the sources cannot be asked', () {
      expect(merged(_body([], status: 'unavailable')), ['a', 'b']);
    });

    test('while searching keeps only what is still being searched', () {
      expect(merged(_body([_note('c')], searching: ['AAPL'])), ['c', 'b']);
    });

    test('a real answer wins, also an empty one or a locked plan', () {
      expect(merged(_body([_note('c')])), ['c']);
      expect(merged(_body([])), isEmpty);
      expect(merged(_body([], locked: true)), isEmpty);
    });
  });

  group('NewsFeedNotifier', () {
    test('opens with the saved notes and brings the new ones behind', () async {
      final cache = await _cache();
      cache.writeFeed('es', _body([_note('a')]));
      final feed =
          _Feed(cache)
            ..seen = {_url('a')}
            ..answers.add(_body([_note('a'), _note('b')]));
      final n = feed.build();
      expect(n.state.phase, NewsLoadPhase.loading);
      expect(_slugs(n.state.bundle), ['a']);
      await pumpEventQueue();
      expect(_slugs(n.state.bundle), ['a', 'b']);
      expect(n.state.newUrls, {_url('b')});
      expect(cache.readFeed('es')!['mine'], hasLength(2));
    });

    test('without connection the saved notes stay', () async {
      final cache = await _cache();
      cache.writeFeed('es', _body([_note('a')]));
      final n =
          (_Feed(cache)..answers.add(const DailyBriefNetworkFailure())).build();
      await pumpEventQueue();
      expect(_slugs(n.state.bundle), ['a']);
      expect(n.state.failed, isFalse);
    });

    test(
      'an unavailable or half-done answer never replaces the saved one',
      () async {
        final cache = await _cache();
        final n =
            (_Feed(cache)
              ..answers.add(_body([], status: 'unavailable'))).build();
        await pumpEventQueue();
        expect(n.state.bundle!.mineStatus, NewsListStatus.unavailable);
        expect(cache.readFeed('es'), isNull);
      },
    );

    test('while reading, what is new waits until asked or left', () async {
      final feed = _Feed(await _cache())
        ..answers.addAll([
          _body([_note('a')]),
          _body([_note('b'), _note('a')]),
        ]);
      final n = feed.build();
      await pumpEventQueue();
      feed.seen = {_url('a')};
      n.reading = true;
      await n.load();
      expect(_slugs(n.state.bundle), ['a']);
      expect(_slugs(n.state.pending), ['b', 'a']);
      n.reading = false;
      expect(_slugs(n.state.bundle), ['b', 'a']);
      expect(n.state.pending, isNull);
      expect(n.state.newUrls, {_url('b')});
    });

    test(
      'a new note stays marked after seeing it, until others arrive',
      () async {
        final feed =
            _Feed(await _cache())
              ..seen = {_url('a')}
              ..answers.add(_body([_note('a'), _note('b')]));
        final n = feed.build();
        await pumpEventQueue();
        feed.seen = {_url('a'), _url('b')};
        await n.load();
        expect(n.state.newUrls, {_url('b')});
        feed.answers[0] = _body([_note('a'), _note('b'), _note('c')]);
        await n.load();
        expect(n.state.newUrls, {_url('c')});
      },
    );

    testWidgets('a retry that fails does not leave it searching forever', (
      tester,
    ) async {
      final feed = _Feed(await _cache())
        ..answers.addAll([
          _body([], status: 'searching', searching: ['NVDA']),
          const DailyBriefNetworkFailure(),
          _body([_note('a')]),
        ]);
      final n = feed.build();
      await tester.pump();
      expect(n.state.searching, isTrue);
      await tester.pump(const Duration(seconds: 10));
      expect(n.state.searching, isFalse);
      await n.refreshIfOlder(const Duration(minutes: 5));
      expect(_slugs(n.state.bundle), ['a']);
    });

    test(
      'refreshIfOlder only asks after a while, or if the last failed',
      () async {
        final feed = _Feed(await _cache())..answers.add(_body([_note('a')]));
        final n = feed.build();
        await pumpEventQueue();
        await n.refreshIfOlder(const Duration(minutes: 5));
        expect(feed.calls, 1);
        feed.now = _now.add(const Duration(minutes: 6));
        await n.refreshIfOlder(const Duration(minutes: 5));
        expect(feed.calls, 2);
        feed.answers[0] = const DailyBriefNetworkFailure();
        await n.load();
        await n.refreshIfOlder(const Duration(minutes: 5));
        expect(feed.calls, 4);
      },
    );
  });

  test('new stories go first and are marked; all new are not', () {
    final bundle = NewsBundle.parse(
      _body([_note('a'), _note('b', ticker: 'AAPL')]),
    );
    List<NewsStory> build(Set<String> fresh) => buildNewsStories(
      bundle,
      weights: const {'NVDA': 80, 'AAPL': 20},
      newUrls: fresh,
    );
    final some = build({_url('b')});
    expect((some.first as NewsIntroStory).newCount, 1);
    final articles = some.whereType<NewsArticleStory>().toList();
    expect(articles.map((s) => s.isNew), [true, false]);
    expect(articles.first.article.url, _url('b'));
    final all = build({_url('a'), _url('b')});
    expect((all.first as NewsIntroStory).newCount, 0);
    expect(all.whereType<NewsArticleStory>().first.article.url, _url('a'));
  });

  test('seen notes are remembered per user', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    NewsSeenUrlsNotifier(preferences: prefs, userId: 'a').markSeen(['x', 'y']);
    expect(NewsSeenUrlsNotifier(preferences: prefs, userId: 'a').state, {
      'x',
      'y',
    });
    expect(
      NewsSeenUrlsNotifier(preferences: prefs, userId: 'b').state,
      isEmpty,
    );
  });

  test('a summary already read opens without asking the server', () async {
    final cache = await _cache();
    final client =
        _ExplainClient()..result = const NewsExplanation(summary: 's');
    final request = newsExplainRequestFor(NewsArticle.tryParse(_note('a'))!);
    for (var session = 0; session < 2; session++) {
      final c = ProviderContainer(
        overrides: [
          newsLocalCacheProvider.overrideWithValue(cache),
          newsExplainClientProvider.overrideWithValue(client),
        ],
      );
      final e = await c.read(newsExplanationProvider(request).future);
      expect(e!.summary, 's');
      c.dispose();
    }
    expect(client.calls, 1);
  });
}
