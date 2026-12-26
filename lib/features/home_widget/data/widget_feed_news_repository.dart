import 'package:dartz/dartz.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/company_news_item.dart';
import 'package:portfolio_assistant/domain/repositories/company_news_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_feed_repository.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';

/// Las noticias del widget salen del mismo feed que la pantalla de Noticias
/// (`daily-brief?scope=feed`): tiene respaldos cuando GDELT no responde y
/// entiende los CEDEAR (AAPL.BA → AAPL). `headlines` ([fallback]) depende
/// solo de GDELT: se usa si el feed está apagado en el servidor.
///
/// Los tickers que llegan juntos comparten UN pedido (el servidor lee la
/// cartera de la base). Nunca lanza.
class WidgetFeedNewsRepository implements CompanyNewsRepository {
  WidgetFeedNewsRepository({
    required this.feed,
    required this.fallback,
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? Future<void>.delayed;

  /// Se pide recién al buscar: sin Supabase listo, el widget igual se escribe.
  final NewsFeedRepository Function() feed;
  final CompanyNewsRepository fallback;
  final Future<void> Function(Duration) _wait;

  Future<Either<HttpError, NewsBundle?>>? _inFlight;

  @override
  Future<Either<HttpError, List<CompanyNewsItem>>> getRecentNews(
    String ticker, {
    int limit = 3,
    DateTime? from,
    DateTime? to,
  }) async {
    final loaded =
        await (_inFlight ??= _load().whenComplete(() => _inFlight = null));
    return loaded.fold((e) => Left(e), (bundle) {
      if (bundle == null) {
        return fallback.getRecentNews(ticker, limit: limit, from: from, to: to);
      }
      return Right(_of(bundle, ticker, from, to).take(limit).toList());
    });
  }

  /// `Right(null)` = feed apagado. Sin notas y sin haber podido consultar es
  /// una falla (quien llama conserva lo anterior), no "no hay noticias".
  Future<Either<HttpError, NewsBundle?>> _load() async {
    try {
      var bundle = await feed().load(NewsScope.feed);
      for (
        var i = 0;
        i < NewsSearching.maxRetries &&
            bundle.mine.isEmpty &&
            bundle.isSearching;
        i++
      ) {
        await _wait(
          bundle.searching?.retryAfter ?? NewsSearching.defaultRetryAfter,
        );
        bundle = await feed().load(NewsScope.feed);
      }
      if (bundle.mine.isEmpty &&
          (bundle.isSearching ||
              bundle.mineStatus == NewsListStatus.unavailable)) {
        return Left(HttpError(code: 'feed_unavailable'));
      }
      return Right(bundle);
    } on DailyBriefDisabled {
      return const Right(null);
    } catch (_) {
      return Left(HttpError(code: 'feed_failed'));
    }
  }

  static List<CompanyNewsItem> _of(
    NewsBundle bundle,
    String ticker,
    DateTime? from,
    DateTime? to,
  ) {
    final wanted = ticker.toUpperCase();
    final items = <CompanyNewsItem>[];
    for (final a in bundle.mine) {
      final at = a.publishedAt;
      if (a.watch || a.ticker?.toUpperCase() != wanted || at == null) continue;
      if (!a.url.startsWith('http')) continue;
      if (from != null && at.isBefore(from)) continue;
      if (to != null && at.isAfter(to)) continue;
      items.add(
        CompanyNewsItem(
          ticker: ticker,
          headline: a.title,
          summary: '',
          url: a.url,
          source: a.source,
          publishedAt: at.toUtc(),
          sourceDomain: a.domain.isEmpty ? null : a.domain,
        ),
      );
    }
    return items..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
  }
}
