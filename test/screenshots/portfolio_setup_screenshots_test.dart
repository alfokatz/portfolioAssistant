// Capturas de las guías para usuarios nuevos: la Home sin cartera (elegir y
// retomar), la guía de cada forma (pasos, trabado, cargado), la presentación
// de Noticias y la hoja de noticias del widget. No corre en la suite normal:
//
//   RUN_SCREENSHOTS=1 SCREENSHOTS_OUT=/tmp/shots SHOT_LANG=es \
//     flutter test test/screenshots/portfolio_setup_screenshots_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_numbers_loader.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_items_cache.dart';
import 'package:portfolio_assistant/features/home_widget/view/widget_news_sheet.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_feed_screen.dart';
import 'package:portfolio_assistant/features/news_preferences/data/news_preferences_repository.dart';
import 'package:portfolio_assistant/features/portfolio_setup/domain/portfolio_way.dart';
import 'package:portfolio_assistant/features/weekly_report/providers/weekly_report_controller.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/home_screen.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_background_gradient.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_bottom_nav_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/ai_consent_override.dart';
import '../features/daily_brief/fakes/daily_brief_fakes.dart';
import '../features/news_preferences/fakes/news_preferences_fakes.dart';
import '../features/portfolio_setup/portfolio_setup_harness.dart';
import '../features/weekly_report/weekly_report_ui_test.dart'
    show FixedWeeklyReportController;
import '../features/subscription/paywall_test_harness.dart';

final _out = Platform.environment['SCREENSHOTS_OUT'] ?? 'build/screenshots';
final _enabled = Platform.environment['RUN_SCREENSHOTS'] == '1';
final _en = Platform.environment['SHOT_LANG'] == 'en';
final _locale = _en ? const Locale('en', 'US') : const Locale('es', 'ES');

late final Map<String, dynamic> _texts;
String _text(String key) => _texts[key] as String;

const _devices = {'se': (Size(375, 667), 2.0), 'pro': (Size(402, 874), 3.0)};

const _screens = [
  'home',
  'home_retomar',
  'guia_broker',
  'guia_file',
  'guia_write',
  'guia_manual',
  'trabado',
  'cargado',
  'noticias_1',
  'noticias_2',
  'widget',
];

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        File(f).readAsBytes().then((b) => ByteData.view(b.buffer)),
      );
    }
    await loader.load();
  }

  final sdk =
      Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/Development/flutter';
  await load('MaterialIcons', [
    '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
  const weights = {'Regular': 400, 'Medium': 500, 'SemiBold': 600, 'Bold': 700};
  for (final MapEntry(key: name, value: w) in weights.entries) {
    final file = 'assets/fonts/PlusJakartaSans-$name.ttf';
    await load('PlusJakartaSans_${w == 400 ? 'regular' : w}', [file]);
    await load('Plus Jakarta Sans', [file]);
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
  double dpr,
) async {
  final render =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = (await tester.runAsync(() => render.toImage(pixelRatio: dpr)))!;
  final bytes =
      (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.png),
      ))!;
  File('$_out/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes.buffer.asUint8List());
}

Widget _shell(AppNavDestination current, Widget body) => Scaffold(
  backgroundColor: Colors.transparent,
  extendBody: true,
  bottomNavigationBar: AppBottomNavBar(
    current: current,
    showNews: true,
    onSelect: (_) {},
  ),
  body: body,
);

Widget _gradient(BuildContext context, Widget? child) => Stack(
  children: [const Positioned.fill(child: AppBackgroundGradient()), child!],
);

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    PortyAvatar.ambientMotion = false;
    GoogleFonts.config.allowRuntimeFetching = false;
    final tag = _en ? 'en-US' : 'es-ES';
    final texts =
        jsonDecode(File('assets/translations/$tag.json').readAsStringSync())
            as Map<String, dynamic>;
    _texts = texts;
    Localization.load(_locale, translations: Translations(texts));
    Intl.defaultLocale = _en ? 'en_US' : 'es_ES';
    await initializeDateFormatting(Intl.defaultLocale);
    await _loadFonts();
  });

  for (final MapEntry(key: device, value: spec) in _devices.entries) {
    for (final brightness in Brightness.values) {
      for (final screen in _screens) {
        final id = '${screen}_${device}_${brightness.name}';
        testWidgets(id, (tester) async {
          final (size, dpr) = spec;
          tester.view.physicalSize = size * dpr;
          tester.view.devicePixelRatio = dpr;
          final top = FakeViewPadding(top: (device == 'se' ? 20 : 59) * dpr);
          tester.view.padding = top;
          tester.view.viewPadding = top;
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(tester.view.reset);
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final themes = ProviderContainer();
          final theme = themes.read(
            brightness == Brightness.light
                ? themeDataLightProvider
                : themeDataDarkProvider,
          );
          themes.dispose();
          SharedPreferences.setMockInitialValues({});
          final prefs = await SharedPreferences.getInstance();
          final boundary = GlobalKey();

          Future<void> settle() async {
            for (var i = 0; i < 2; i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 50)),
              );
              await tester.pump(const Duration(seconds: 1));
            }
          }

          Future<void> tap(Finder finder) async {
            await tester.ensureVisible(finder);
            await settle();
            await tester.tap(finder);
            await settle();
          }

          final brief = DailyBriefController(
            store: FakeDailyBriefStore(statusResult: DailyBriefStatus.off),
            numbers: DailyBriefNumbersLoader(quotes: FakeQuotes()),
            writer: FakeDailyBriefWriter(),
            userId: () => 'u',
            aiAllowed: () => true,
            clock: briefNow,
            language: () => 'es',
          );

          if (screen.startsWith('noticias') || screen == 'widget') {
            final feed = FakeDailyBriefStore(
              statusResult: const DailyBriefStatus(enabled: true),
              bundleBody: bundleFixture('bundle_feed_premium'),
            );
            final now = DateTime(2026, 12, 29, 13, 40);
            await tester.pumpWidget(
              RepaintBoundary(
                key: boundary,
                child: ProviderScope(
                  overrides: [
                    ...PaywallHarness().overrides,
                    sharedPreferencesProvider.overrideWithValue(prefs),
                    homeProvider.overrideWith((ref) => SetupHome(['AAPL'])),
                    newsUserIdProvider.overrideWithValue('u'),
                    dailyBriefRepositoryProvider.overrideWithValue(feed),
                    dailyBriefControllerProvider.overrideWith((ref) => brief),
                    newsPreferencesStoreProvider.overrideWithValue(
                      FakeNewsPreferencesStore(),
                    ),
                  ],
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: theme,
                    locale: _locale,
                    supportedLocales: [_locale],
                    localizationsDelegates:
                        GlobalMaterialLocalizations.delegates,
                    builder: _gradient,
                    home:
                        screen == 'widget'
                            ? Scaffold(
                              backgroundColor: Colors.black45,
                              body: Align(
                                alignment: Alignment.bottomCenter,
                                child: Builder(
                                  builder:
                                      (context) => Material(
                                        color: context.customColors.surfaceCard,
                                        child: WidgetNewsSheet(
                                          now: now,
                                          items: [
                                            for (final (t, s, h) in [
                                              (
                                                'AMZN',
                                                'Reuters',
                                                'Amazon expands same-day delivery to more cities',
                                              ),
                                              (
                                                'META',
                                                'AP',
                                                'US stocks slip following US strikes on Cuba, pullback in Big Tech stocks',
                                              ),
                                            ])
                                              WidgetCachedItem(
                                                id: t,
                                                kind: 'news',
                                                ticker: t,
                                                headline: h,
                                                source: s,
                                                url: 'https://example.com/$t',
                                                publishedAt: now.subtract(
                                                  const Duration(hours: 26),
                                                ),
                                                expiresAt: now.add(
                                                  const Duration(hours: 20),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                ),
                              ),
                            )
                            : _shell(
                              AppNavDestination.news,
                              const NewsFeedScreen(),
                            ),
                  ),
                ),
              ),
            );
            await settle();
            if (screen == 'noticias_2') {
              await tap(find.text(_text('news_welcome_pick')));
            }
          } else {
            final h = SetupHarness(
              homePage: _shell(AppNavDestination.home, const HomeScreen()),
            );
            await tester.pumpWidget(
              RepaintBoundary(
                key: boundary,
                child: h.app(
                  prefs,
                  theme,
                  builder: _gradient,
                  locale: _locale,
                  delegates: GlobalMaterialLocalizations.delegates,
                  overrides: [
                    dailyBriefControllerProvider.overrideWith((ref) => brief),
                    aiConsentOverride(),
                    weeklyReportControllerProvider.overrideWith(
                      (ref) => FixedWeeklyReportController(
                        const WeeklyReportState(),
                      ),
                    ),
                  ],
                ),
              ),
            );
            await settle();
            final way = switch (screen) {
              'home' => null,
              'guia_broker' || 'trabado' => PortfolioWay.broker,
              'guia_write' => PortfolioWay.write,
              'guia_manual' || 'cargado' => PortfolioWay.manual,
              _ => PortfolioWay.file,
            };
            if (way != null) {
              await tap(find.text(_text(way.titleKey)));
            }
            if (screen == 'home_retomar') {
              h.router.pop();
              await settle();
            }
            if (screen == 'trabado' || screen == 'cargado') {
              await tap(find.text(_text(way!.ctaKey)));
              if (screen == 'cargado') {
                await tester.tap(find.text('cargar'));
              } else {
                await tester.tap(find.text('volver'));
              }
              await settle();
            }
          }
          await _capture(tester, boundary, id, dpr);
        }, skip: !_enabled);
      }
    }
  }
}
