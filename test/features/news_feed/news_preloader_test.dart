// La precarga de Noticias: después de la Home, antes de entrar a la pestaña,
// y el punto cuando llega algo que no se vio. Correr:
// flutter test test/features/news_feed/news_preloader_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_local_cache.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_holdings_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_seen_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_preloader.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';

import '../daily_brief/fakes/daily_brief_fakes.dart';

class _Home extends StateNotifier<HomeState> implements HomeProvider {
  _Home(super.state);
  void show(HomeState next) => state = next;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Explain extends NewsExplainClient {
  final asked = <String>[];
  @override
  Future<NewsExplanation?> explain(NewsExplainRequest request) async {
    asked.add(request.url);
    return const NewsExplanation(summary: 's');
  }
}

HomeState _holding(List<String> tickers) => HomeState(
  loading: false,
  summary: PortfolioSummary(
    totalValue: 1,
    totalCostBasis: 1,
    totalPnlAbsolute: 0,
    totalPnlPercent: 0,
    valuations: [
      for (final t in tickers)
        PortfolioCalculator.valuate(
          position: Position(
            id: t,
            ticker: t,
            quantity: 1,
            purchasePrice: 1,
            purchaseDate: DateTime(2025),
          ),
          currentPrice: 1,
        ),
    ],
  ),
);

void main() {
  testWidgets('loads after Home, lights the dot and keeps it up to date', (
    tester,
  ) async {
    final home = _Home(HomeState());
    final store = FakeDailyBriefStore(
      bundleBody: bundleFixture('bundle_feed_premium'),
    );
    final explain = _Explain();
    var now = DateTime.utc(2026, 12, 2, 9);
    final tier = StateProvider((_) => SubscriptionTier.premium);
    final container = ProviderContainer(
      overrides: [
        homeProvider.overrideWith((_) => home),
        newsFeedAvailableProvider.overrideWithValue(true),
        newsLatestMarkerProvider.overrideWithValue(null),
        dailyBriefTierProvider.overrideWith((ref) => ref.watch(tier)),
        dailyBriefRepositoryProvider.overrideWithValue(store),
        newsUserIdProvider.overrideWithValue('u'),
        newsLocalCacheProvider.overrideWithValue(
          NewsLocalCache(preferences: null, userId: 'u'),
        ),
        newsClockProvider.overrideWithValue(() => now),
        newsHoldingWeightsProvider.overrideWithValue(const {}),
        newsExplainClientProvider.overrideWithValue(explain),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(newsBadgeProvider, (_, __) {});
    addTearDown(sub.close);
    Future<void> show(String language) => tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: NewsPreloader(language: language, child: const SizedBox()),
      ),
    );
    Future<void> pass(Duration d) async {
      now = now.add(d);
      await tester.pump(d);
      await tester.pump();
    }

    // Sin posiciones no se pide nada.
    await show('es');
    await pass(const Duration(seconds: 10));
    expect(store.bundleCalls, isEmpty);
    expect(sub.read(), isFalse);

    // Con la Home lista, se precarga sola: punto prendido y primeros resúmenes.
    home.show(_holding(['NVDA', 'AAPL']));
    await tester.pump();
    expect(store.bundleCalls, isEmpty);
    await pass(const Duration(seconds: 2));
    await tester.pump();
    expect(store.bundleCalls, ['feed']);
    expect(sub.read(), isTrue);
    expect(explain.asked, hasLength(2));

    container
        .read(newsSeenUrlsProvider.notifier)
        .markSeen(
          container.read(newsFeedProvider).bundle!.mine.map((a) => a.url),
        );
    await tester.pump();
    expect(sub.read(), isFalse);

    // Con la app abierta vuelve a mirar cada 15 minutos.
    await pass(const Duration(minutes: 15));
    expect(store.bundleCalls, hasLength(2));
    expect(sub.read(), isFalse);

    // Suma un activo: pide de nuevo cuando termina de cargar.
    home.show(_holding(['NVDA', 'AAPL', 'MSFT']));
    await tester.pump();
    expect(store.bundleCalls, hasLength(2));
    await pass(const Duration(seconds: 20));
    expect(store.bundleCalls, hasLength(3));

    // Cambia el idioma o el plan: enseguida.
    await show('en');
    await tester.pump();
    expect(store.bundleCalls, hasLength(4));
    container.read(tier.notifier).state = SubscriptionTier.gold;
    await tester.pump();
    await tester.pump();
    expect(store.bundleCalls, hasLength(5));
  });
}
