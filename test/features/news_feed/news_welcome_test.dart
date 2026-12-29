// La primera vez en Noticias: qué hay acá, qué temas te interesan y el feed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_intro_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_seen_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_feed_screen.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_welcome.dart';
import 'package:portfolio_assistant/features/news_preferences/data/news_preferences_repository.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_numbers_loader.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daily_brief/fakes/daily_brief_fakes.dart';
import '../news_preferences/fakes/news_preferences_fakes.dart';
import '../portfolio_setup/portfolio_setup_harness.dart';
import '../subscription/paywall_test_harness.dart';

class _Feed extends FakeDailyBriefStore {
  _Feed() : super(statusResult: const DailyBriefStatus(enabled: true));
}

class _NoExplain implements NewsExplainClient {
  @override
  Future<NewsExplanation?> explain(NewsExplainRequest request) async => null;
}

void main() {
  setUp(() => PortyAvatar.ambientMotion = false);
  tearDown(() => PortyAvatar.ambientMotion = true);

  late FakeNewsPreferencesStore store;
  late PaywallHarness h;
  late SharedPreferences prefs;
  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester, {
    String tab = 'mine',
    Map<String, Object> saved = const {},
    bool loadFails = false,
  }) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(saved);
    prefs = await SharedPreferences.getInstance();
    store = FakeNewsPreferencesStore(loadFails: loadFails);
    h = PaywallHarness();
    final theme = ProviderContainer();
    final light = theme.read(themeDataLightProvider);
    theme.dispose();
    final feed = _Feed();
    container = ProviderContainer(
      overrides: [
        ...h.overrides,
        sharedPreferencesProvider.overrideWithValue(prefs),
        newsUserIdProvider.overrideWithValue('u'),
        homeProvider.overrideWith((ref) => SetupHome(const ['AAPL'])),
        dailyBriefRepositoryProvider.overrideWithValue(feed),
        dailyBriefControllerProvider.overrideWith(
          (ref) => DailyBriefController(
            store: feed,
            numbers: DailyBriefNumbersLoader(quotes: FakeQuotes()),
            writer: FakeDailyBriefWriter(),
            userId: () => 'u',
            aiAllowed: () => true,
            clock: briefNow,
            language: () => 'es',
          ),
        ),
        newsExplainClientProvider.overrideWithValue(_NoExplain()),
        newsPreferencesStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: light, home: NewsFeedScreen(tab: tab)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(text));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('la primera vez cuenta qué hay y pregunta los temas; al '
      'terminar no vuelve a salir', (tester) async {
    await pump(tester);
    expect(find.text('news_welcome_title'), findsOneWidget);
    expect(find.text('news_welcome_mine_title'), findsOneWidget);
    // Nada del feed asoma ni queda como leído detrás.
    expect(find.byKey(const Key('news-feed-pager')), findsNothing);
    expect(container.read(newsSeenUrlsProvider), isEmpty);

    await tap(tester, 'news_welcome_pick');
    expect(find.text('news_welcome_topics_title'), findsOneWidget);
    // Los mismos temas de Ajustes, con los de siempre ya marcados.
    await tap(tester, 'Cripto');
    expect(store.writes, ['topic:crypto:true']);

    await tap(tester, 'news_welcome_done');
    expect(find.byType(NewsWelcome), findsNothing);
    expect(prefs.getBool('news_intro_seen_u'), isTrue);
    expect(h.events.of(ProductEvent.newsIntroDone), [
      {'exit': 'topics', 'changed': 1},
    ]);
  });

  testWidgets('"Ahora no" va directo a las noticias y no insiste', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'news_welcome_skip');
    expect(find.byType(NewsWelcome), findsNothing);
    expect(container.read(newsIntroSeenProvider), isTrue);
    expect(store.writes, isEmpty);
  });

  testWidgets('quien ya la vio entra derecho', (tester) async {
    await pump(tester, saved: {'news_intro_seen_u': true});
    expect(find.byType(NewsWelcome), findsNothing);
  });

  testWidgets('un link a un bloque puntual no se interrumpe', (tester) async {
    await pump(tester, tab: 'market');
    expect(find.byType(NewsWelcome), findsNothing);
    // La presentación queda para cuando entre solo.
    expect(container.read(newsIntroSeenProvider), isFalse);
  });

  testWidgets('sin red los temas se reintentan y se puede seguir igual', (
    tester,
  ) async {
    await pump(tester, loadFails: true);
    await tap(tester, 'news_welcome_pick');
    expect(find.text('retry'), findsOneWidget);
    await tap(tester, 'news_welcome_done');
    expect(find.byType(NewsWelcome), findsNothing);
  });
}
