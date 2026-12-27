// Screenshots de la Home más limpia: arriba, el total, "Hoy en tu cartera"
// con lo urgente que Porty marca al pie y "Tu semana" sin leer; en Insights,
// "Tu semana" ya leída, lo que se repite día tras día y "Lo que vi en tu
// cartera". Claro y oscuro, iPhone SE y Pro, fuentes y textos reales. No
// corre en la suite normal (escribe PNGs):
//
//   RUN_SCREENSHOTS=1 SCREENSHOTS_OUT=/tmp/shots \
//     flutter test test/screenshots/home_cleanup_screenshots_test.dart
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
// Viene con el SDK (y con easy_localization); solo para estos screenshots.
// ignore: depend_on_referenced_packages
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_numbers_loader.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_today_card.dart';
import 'package:portfolio_assistant/features/display_currency/providers/display_currency_provider.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/providers/portfolio_diagnosis_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insight.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_messages_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/view/porty_inbox_section.dart';
import 'package:portfolio_assistant/features/weekly_report/domain/weekly_report.dart';
import 'package:portfolio_assistant/features/weekly_report/providers/weekly_report_controller.dart';
import 'package:portfolio_assistant/features/weekly_report/view/weekly_report_card.dart';
import 'package:portfolio_assistant/domain/entities/benchmark_point.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/insights_overview.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/flows/home/models/chart_time_range.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/home_section_tabs.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/portfolio_hero_section.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_background_gradient.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/daily_brief/fakes/daily_brief_fakes.dart';
import '../features/subscription/paywall_test_harness.dart';
import '../features/weekly_report/weekly_report_ui_test.dart' as weekly;

final _out = Platform.environment['SCREENSHOTS_OUT'] ?? 'build/screenshots';
final _enabled = Platform.environment['RUN_SCREENSHOTS'] == '1';

const _devices = {'se': (Size(375, 667), 2.0), 'pro': (Size(402, 874), 3.0)};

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

/// Solo el estado: la tarjeta de diagnóstico mira si hay cartera.
class _Home extends StateNotifier<HomeState> implements HomeProvider {
  _Home(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Seen extends StateNotifier<bool> implements DiagnosisSeenNotifier {
  _Seen() : super(true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _summary = PortfolioSummary(
  totalValue: 13700.45,
  totalCostBasis: 12100,
  totalPnlAbsolute: 1600.45,
  totalPnlPercent: 13.2,
  valuations: [
    for (final l in lots)
      PositionValuation(
        position: l,
        currentPrice: 150,
        marketValue: 150 * l.quantity,
        pnlAbsolute: 10,
        pnlPercent: 1,
      ),
  ],
);

final _history = [
  for (var i = 0; i < 22; i++)
    PortfolioHistoryPoint(
      date: DateTime(2026, 11, 1 + i),
      totalValue: 14700 - 45.0 * i + (i.isEven ? 180 : -120),
      totalCostBasis: 12100,
    ),
];

const _insights = [
  PortyInsight(
    kind: PortyInsightKind.concentration,
    subject: 'VOO',
    tone: PortyInsightTone.neutral,
    score: 70,
    ticker: 'VOO',
    numbers: {'weight': 50},
  ),
  PortyInsight(
    kind: PortyInsightKind.goalBehind,
    subject: 'g1',
    tone: PortyInsightTone.attention,
    score: 80,
    goalLabel: 'Viaje a Japón',
    numbers: {'required': 412, 'planned': 300},
  ),
  PortyInsight(
    kind: PortyInsightKind.alertNear,
    subject: 'a1',
    tone: PortyInsightTone.neutral,
    score: 60,
    ticker: 'NVDA',
    numbers: {'price': 178.4, 'target': 180, 'distance': 0.9},
  ),
  PortyInsight(
    kind: PortyInsightKind.deepLoss,
    subject: 'META',
    tone: PortyInsightTone.attention,
    score: 55,
    ticker: 'META',
    numbers: {'pnl': -24, 'weight': 7.5},
  ),
];

final Map<String, WeeklyReport> _samples = {
  for (final MapEntry(:key, :value)
      in (jsonDecode(
                File(
                  'test/screenshots/weekly_report_samples.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>)
          .entries)
    key: WeeklyReport.tryParse(value as Map<String, dynamic>)!,
};

DailyBriefController _brief() => DailyBriefController(
  store: FakeDailyBriefStore(
    claims: const [BriefClaimGranted(courtesy: false, attempt: 1)],
    bundleBody: bundleFixture('bundle_brief_full'),
  ),
  numbers: DailyBriefNumbersLoader(quotes: FakeQuotes()),
  writer: FakeDailyBriefWriter(),
  userId: () => 'u',
  aiAllowed: () => true,
  clock: briefNow,
  language: () => 'es',
  retryDelay: const Duration(milliseconds: 10),
);

Widget _page(bool insights) {
  if (!insights) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Consumer(
          builder:
              (context, ref, _) => PortfolioHeroSection(
                summary: _summary,
                history: _history,
                periodPnlAbsolute: -1008.06,
                periodPnlPercent: -6.9,
                selectedRange: ChartTimeRange.m1,
                onRangeSelected: (_) {},
                money: ref.watch(displayMoneyProvider),
              ),
        ),
        const SizedBox(height: AppDimens.sectionGap),
        DailyBriefTodayCard(
          history: history(),
          lots: lots,
          footer: const PortyInboxEmbedded(),
          footerCount: 2,
        ),
        WeeklyReportCard(lots: lots, compact: true),
        HomeSectionTabs(selected: HomeSection.assets, onSelected: (_) {}),
        const SizedBox(height: 200),
      ],
    );
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      HomeSectionTabs(selected: HomeSection.insights, onSelected: (_) {}),
      const SizedBox(height: AppDimens.sp16),
      InsightsOverview(
        valuations: _summary.valuations,
        benchmarkAllowed: true,
        portfolioPercent: -8.3,
        benchmarkPoints: [
          BenchmarkPoint(
            date: DateTime(2026, 11, 1),
            portfolioNormalized: 100,
            sp500Normalized: 100,
          ),
          BenchmarkPoint(
            date: DateTime(2026, 11, 30),
            portfolioNormalized: 91.7,
            sp500Normalized: 94,
          ),
        ],
        range: ChartTimeRange.m1,
        closedCount: 4,
        onOpenClosed: () {},
      ),
      const SizedBox(height: 400),
    ],
  );
}

Widget _app(Brightness brightness, bool insights, SharedPreferences sp) {
  final container = ProviderContainer();
  final theme = container.read(
    brightness == Brightness.light
        ? themeDataLightProvider
        : themeDataDarkProvider,
  );
  container.dispose();
  final h = PaywallHarness();
  return ProviderScope(
    overrides: [
      ...h.overrides,
      sharedPreferencesProvider.overrideWithValue(sp),
      dailyBriefControllerProvider.overrideWith((ref) => _brief()),
      newsFeedAvailableProvider.overrideWithValue(true),
      portyAllInsightsProvider.overrideWithValue(_insights),
      portyUnreadMessagesProvider.overrideWithValue(const <PortyMessage>[]),
      weeklyReportControllerProvider.overrideWith(
        (ref) => weekly.FixedWeeklyReportController(
          weekly.ready(_samples['good_week']!, seen: insights),
        ),
      ),
      weeklyReportBenchmarkAllowedProvider.overrideWithValue(true),
      goalHoldingsProvider.overrideWithValue(const {}),
      diagnosisSeenProvider.overrideWith((ref) => _Seen()),
      portyPricePerformanceEnabledProvider.overrideWith((ref) async => true),
      homeProvider.overrideWith(
        (ref) => _Home(HomeState(summary: _summary, loading: false)),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('es', 'ES')],
      locale: const Locale('es', 'ES'),
      builder:
          (context, child) => Stack(
            children: [
              const Positioned.fill(child: AppBackgroundGradient()),
              child!,
            ],
          ),
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 16),
            child: _page(insights),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    PortyAvatar.ambientMotion = false;
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    final es =
        jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
            as Map<String, dynamic>;
    Localization.load(const Locale('es', 'ES'), translations: Translations(es));
    await initializeDateFormatting('es_ES');
    await _loadFonts();
  });

  for (final MapEntry(key: device, value: (size, dpr)) in _devices.entries) {
    for (final brightness in Brightness.values) {
      for (final scene in ['top', 'insights', 'detail']) {
        final insights = scene == 'insights';
        final id = 'home_${scene}_${device}_${brightness.name}';
        testWidgets(id, (tester) async {
          tester.view.physicalSize = Size(size.width, 1250) * dpr;
          tester.view.devicePixelRatio = dpr;
          tester.view.padding = FakeViewPadding(top: 47 * dpr);
          tester.view.viewPadding = FakeViewPadding(top: 47 * dpr);
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(tester.view.reset);
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final sp = await SharedPreferences.getInstance();
          final boundary = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: _app(brightness, insights, sp),
            ),
          );
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 200)),
            );
            await tester.pump(const Duration(seconds: 1));
          }
          if (scene == 'detail') {
            await tester.tap(find.text('Hoy en tu cartera'));
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
          }
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image =
              (await tester.runAsync(() => render.toImage(pixelRatio: dpr)))!;
          final bytes =
              (await tester.runAsync(
                () => image.toByteData(format: ui.ImageByteFormat.png),
              ))!;
          File('$_out/$id.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes.buffer.asUint8List());
        }, skip: !_enabled);
      }
    }
  }
}
