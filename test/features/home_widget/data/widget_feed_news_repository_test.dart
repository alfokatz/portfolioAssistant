// WidgetFeedNewsRepository: el widget lee el mismo feed que la pantalla de
// Noticias; `headlines` solo si el feed está apagado.
// Correr: flutter test test/features/home_widget/data/widget_feed_news_repository_test.dart
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/company_news_item.dart';
import 'package:portfolio_assistant/domain/repositories/company_news_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_feed_news_repository.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_feed_repository.dart';

class _Store implements DailyBriefStore {
  _Store(this.replies);

  /// Una respuesta por pedido (la última se repite): body o excepción.
  final List<Object> replies;
  int calls = 0;

  @override
  Future<Map<String, Object?>> bundle(
    String scope, {
    required String day,
    required String lang,
    String? topic,
  }) async {
    expect(scope, 'feed');
    final reply = replies[calls < replies.length ? calls : replies.length - 1];
    calls++;
    if (reply is Exception) throw reply;
    return reply as Map<String, Object?>;
  }

  @override
  Future<DailyBriefStatus> status() async => DailyBriefStatus.unreachable;
  @override
  Future<DailyBriefClaim> claim(String day) async =>
      const BriefClaimUnavailable();
  @override
  Future<bool> complete(String day, Map<String, Object?> payload) async => true;
  @override
  Future<void> fail(String day) async {}
}

class _Headlines implements CompanyNewsRepository {
  final asked = <String>[];

  @override
  Future<Either<HttpError, List<CompanyNewsItem>>> getRecentNews(
    String ticker, {
    int limit = 3,
    DateTime? from,
    DateTime? to,
  }) async {
    asked.add(ticker);
    return const Right([]);
  }
}

Map<String, Object?> _article(
  String ticker,
  String title,
  String at, {
  String kind = 'held',
}) => {
  'id': title,
  'ticker': ticker,
  'kind': kind,
  'title': title,
  'source': 'Fuente Ejemplo',
  'domain': 'example.com',
  'url': 'https://example.com/$title',
  'published_at': at,
};

const _searching = {
  'mine': <Object?>[],
  'mine_status': 'searching',
  'searching': {
    'tickers': ['AAPL'],
    'retry_after_s': 7,
  },
};

void main() {
  final waits = <Duration>[];
  late _Headlines headlines;

  WidgetFeedNewsRepository repo(_Store store) => WidgetFeedNewsRepository(
    feed: () => NewsFeedRepository(store, language: () => 'es'),
    fallback: headlines,
    wait: (d) async => waits.add(d),
  );

  setUp(() {
    waits.clear();
    headlines = _Headlines();
  });

  test('one request for all tickers; newest first, held only', () async {
    final store = _Store([
      {
        'mine': [
          _article('AAPL.BA', 'vieja', '2026-12-25T10:00:00Z'),
          _article('AAPL.BA', 'nueva', '2026-12-26T10:00:00Z'),
          _article('AAPL.BA', 'fuera', '2026-12-20T10:00:00Z'),
          _article('TSLA', 'seguida', '2026-12-26T10:00:00Z', kind: 'watch'),
        ],
        'mine_status': 'ok',
      },
    ]);
    final r = repo(store);
    final from = DateTime.utc(2026, 12, 24);
    final results = await Future.wait([
      r.getRecentNews('AAPL.BA', limit: 5, from: from),
      r.getRecentNews('TSLA', limit: 5, from: from),
    ]);
    expect(store.calls, 1);
    final aapl = results[0].getOrElse(() => fail('left'));
    expect([for (final n in aapl) n.headline], ['nueva', 'vieja']);
    expect(aapl.first.source, 'Fuente Ejemplo');
    expect(results[1].getOrElse(() => fail('left')), isEmpty);
    expect(headlines.asked, isEmpty);
  });

  test('waits for the search the server is running', () async {
    final store = _Store([
      _searching,
      {
        'mine': [_article('AAPL', 'nota', '2026-12-26T10:00:00Z')],
        'mine_status': 'ok',
      },
    ]);
    final result = await repo(store).getRecentNews('AAPL');
    expect(result.getOrElse(() => fail('left')), hasLength(1));
    expect(waits, [const Duration(seconds: 7)]);
  });

  test('could not check is a failure, not "no news"', () async {
    final unavailable = _Store([
      {'mine': <Object?>[], 'mine_status': 'unavailable'},
    ]);
    expect((await repo(unavailable).getRecentNews('AAPL')).isLeft(), isTrue);

    final endless = _Store([_searching]);
    expect((await repo(endless).getRecentNews('AAPL')).isLeft(), isTrue);
    expect(endless.calls, 5);

    final down = _Store([const DailyBriefNetworkFailure()]);
    expect((await repo(down).getRecentNews('AAPL')).isLeft(), isTrue);
    expect(headlines.asked, isEmpty);
  });

  test('checked and nothing new: empty, without error', () async {
    final store = _Store([
      {'mine': <Object?>[], 'mine_status': 'empty'},
    ]);
    final result = await repo(store).getRecentNews('AAPL');
    expect(result.getOrElse(() => fail('left')), isEmpty);
  });

  test('feed off on the server: uses headlines', () async {
    final store = _Store([const DailyBriefDisabled()]);
    await repo(store).getRecentNews('AAPL');
    expect(headlines.asked, ['AAPL']);
  });
}
