// Grabaciones de la app real para los videos de marketing
// (tools/marketing/hyperframes): monta las pantallas de verdad, las maneja con
// toques y scroll, y guarda cada cuadro a 60 fps en un .mp4 (con ffmpeg).
// Pantallas, textos y animaciones son los de la app; lo único de ejemplo son
// los datos (cartera, precios y noticias son inventados, aunque las empresas y
// los fondos sean reales). No corre en la suite normal:
//
//   RUN_RECORDINGS=1 RECORDINGS_OUT=build/recordings \
//     flutter test test/screenshots/marketing_recordings_test.dart
//   (una toma: --name 'rec_metas'; todas en paralelo:
//    tools/marketing/hyperframes/serie-funciones/grabar.sh)
//   En inglés: RECORDINGS_LANG=en (marketing_english.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dartz/dartz.dart' show Either, Right;
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
// Viene con el SDK (y con easy_localization); solo para estas grabaciones.
// ignore: depend_on_referenced_packages
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/domain/entities/company_brand.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/repositories/company_brand_repository.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/allocation/data/allocation_repository.dart';
import 'package:portfolio_assistant/features/allocation/domain/allocation_plan.dart';
import 'package:portfolio_assistant/features/allocation/view/allocation_screen.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/savings_plan_calculator.dart';
import 'package:portfolio_assistant/features/assistant/services/company_brand_loader.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_numbers_loader.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_writer.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_today_card.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/nav/goals_router.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/goals/view/goals_screen.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_holdings_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_feed_screen.dart';
import 'package:portfolio_assistant/features/news_preferences/data/news_preferences_repository.dart';
import 'package:portfolio_assistant/features/notifications/data/price_alerts_repository.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/providers/portfolio_diagnosis_provider.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/view/portfolio_diagnosis_screen.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insight.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_messages_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/view/porty_inbox_section.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/domain/repositories/position_repository.dart';
import 'package:portfolio_assistant/domain/use_cases/add_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/close_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_current_price_use_case.dart';
import 'package:portfolio_assistant/domain/repositories/closed_position_repository.dart';
import 'package:portfolio_assistant/features/assistant/services/chat_dictation.dart';
import 'package:portfolio_assistant/features/assistant/models/portfolio_qa_message.dart';
import 'package:portfolio_assistant/features/assistant/nav/assistant_router.dart';
import 'package:portfolio_assistant/features/assistant/providers/assistant_provider.dart';
import 'package:portfolio_assistant/features/assistant/states/assistant_state.dart';
import 'package:portfolio_assistant/features/assistant/view/assistant_screen.dart';
import 'package:portfolio_assistant/features/assistant/view/porty_chat_sheet.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_composer_field.dart';
import 'package:portfolio_assistant/features/binance/data/binance_repository.dart';
import 'package:portfolio_assistant/features/binance/domain/binance_connection.dart';
import 'package:portfolio_assistant/features/broker_connect/view/connect_broker_screen.dart';
import 'package:portfolio_assistant/features/etoro/data/etoro_connection_repository.dart';
import 'package:portfolio_assistant/features/etoro/domain/etoro_connection.dart';
import 'package:portfolio_assistant/features/etoro/nav/etoro_router.dart';
import 'package:portfolio_assistant/features/snaptrade/data/snaptrade_repository.dart';
import 'package:portfolio_assistant/features/snaptrade/domain/snaptrade_connection.dart';
import 'package:portfolio_assistant/features/snaptrade/nav/snaptrade_router.dart';
import 'package:portfolio_assistant/features/statement_import/data/statement_import_client.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_row.dart';
import 'package:portfolio_assistant/features/statement_import/providers/statement_import_provider.dart';
import 'package:portfolio_assistant/features/statement_import/view/import_ai_notice.dart';
import 'package:portfolio_assistant/features/statement_import/view/statement_import_screen.dart';
import 'package:portfolio_assistant/infraestructure/repositories/quote_repository_impl.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/add_position_screen.dart';
import 'package:portfolio_assistant/features/weekly_report/domain/weekly_report.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/flows/home/models/chart_time_range.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/home_app_bar.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/portfolio_hero_section.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/positions_section.dart';
import 'package:portfolio_assistant/presentation/flows/home/utils/home_chart_utils.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_background_gradient.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_bottom_nav_bar.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/news_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/daily_brief/fakes/daily_brief_fakes.dart';
import '../features/goals/goal_contributions_fakes.dart';
import '../features/news_preferences/fakes/news_preferences_fakes.dart';
import '../features/subscription/paywall_test_harness.dart';
import '../features/weekly_report/weekly_report_ui_test.dart' as weekly;
import '../helpers/ai_consent_override.dart';
import 'marketing_chat_fakes.dart';
import 'marketing_english.dart';
import 'marketing_prices.dart';

final _out = Platform.environment['RECORDINGS_OUT'] ?? 'build/recordings';
final _enabled = Platform.environment['RUN_RECORDINGS'] == '1';

const _size = Size(402, 874);
final _locale =
    recordingsInEnglish ? const Locale('en', 'US') : const Locale('es', 'ES');
const _dpr = 2.5; // 1005 × 2185: alcanza para acercarse en un video de 1080.
const _fps = 60;

// ------------------------------------------------------------- grabador

/// Graba lo que hay bajo [_boundary]: cada cuadro avanza el reloj de la app
/// 1/60 s y va crudo a ffmpeg. Los toques se ven (un círculo translúcido).
class _Recorder {
  _Recorder(this.tester, this.name);

  final WidgetTester tester;
  final String name;
  final _boundary = GlobalKey();
  final _touch = ValueNotifier<(Offset, double)?>(null);
  Process? _ffmpeg;
  final _errors = StringBuffer();
  int _frames = 0;

  /// En qué segundo pasa cada cosa (va a "toma.json"): los videos sincronizan
  /// títulos, cámara y sonido con esto.
  final _marks = <String, double>{};
  void mark(String name) =>
      _marks[name] = double.parse((_frames / _fps).toStringAsFixed(3));

  Widget wrap(Widget app) => RepaintBoundary(
    key: _boundary,
    child: Directionality(
      textDirection: ui.TextDirection.ltr,
      child: Stack(
        children: [
          app,
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder(
                valueListenable: _touch,
                builder: (_, t, _) => CustomPaint(painter: _TouchPainter(t)),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> start() async {
    final w = (_size.width * _dpr).round(), h = (_size.height * _dpr).round();
    Directory(_out).createSync(recursive: true);
    await tester.runAsync(() async {
      final p = await Process.start('ffmpeg', [
        ...'-v error -y -f rawvideo -pix_fmt rgba'.split(' '),
        ...['-s', '${w}x$h', '-r', '$_fps', '-i', '-'],
        // Tamaño par para yuv420p. Cuadros clave seguidos: el render del
        // video busca cuadro por cuadro.
        ...'-vf crop=1004:2184:0:0 -c:v libx264 -crf 12 -preset fast'.split(
          ' ',
        ),
        ...'-pix_fmt yuv420p -g 12 -movflags +faststart'.split(' '),
        '$_out/$name.mp4',
      ]);
      p.stderr.transform(utf8.decoder).listen(_errors.write);
      p.stdout.drain<void>();
      _ffmpeg = p;
    });
  }

  Future<void> frame() async {
    await tester.pump(const Duration(microseconds: 1000000 ~/ _fps));
    final p = _ffmpeg;
    if (p == null) return;
    final render =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: _dpr);
      final data = await image.toByteData();
      image.dispose();
      p.stdin.add(data!.buffer.asUint8List());
      await p.stdin.flush();
    });
    _frames++;
  }

  Future<void> hold(double seconds) async {
    for (var i = 0; i < (seconds * _fps).round(); i++) {
      await frame();
    }
  }

  /// Un toque: el círculo aparece, aprieta y se va.
  Future<void> tap(Finder finder) async {
    final at = tester.getCenter(finder);
    for (var i = 1; i <= 9; i++) {
      _touch.value = (at, i / 9);
      await frame();
    }
    final g = await tester.startGesture(at);
    await hold(.09);
    await g.up();
    for (var i = 8; i >= 0; i--) {
      _touch.value = i == 0 ? null : (at, i / 9);
      await frame();
    }
  }

  /// Desliza [dy] píxeles en [seconds] con el dedo y suelta: la inercia (o el
  /// encaje de página) es la de la app.
  Future<void> swipe(Offset from, double dy, double seconds) async {
    final n = (seconds * _fps).round();
    final curve = dy.abs() > 300 ? Curves.easeInQuad : Curves.easeInOutCubic;
    for (var i = 1; i <= 7; i++) {
      _touch.value = (from, i / 7);
      await frame();
    }
    final g = await tester.startGesture(from);
    var y = 0.0;
    for (var i = 1; i <= n; i++) {
      final next = dy * curve.transform(i / n);
      await g.moveBy(
        Offset(0, next - y),
        timeStamp: Duration(microseconds: i * 1000000 ~/ _fps),
      );
      y = next;
      _touch.value = (from + Offset(0, y), 1);
      await frame();
    }
    await g.up(timeStamp: Duration(microseconds: (n + 1) * 1000000 ~/ _fps));
    for (var i = 6; i >= 0; i--) {
      _touch.value = i == 0 ? null : (from + Offset(0, y), i / 7);
      await frame();
    }
  }

  /// Arrastra el control de [slider] [dx] píxeles en [seconds].
  Future<void> slide(Finder slider, double dx, double seconds) async {
    final w = tester.widget<Slider>(slider);
    final box = tester.getRect(slider);
    // La pista deja lugar para el círculo a cada lado.
    final at = Offset(
      box.left + 24 + (box.width - 48) * (w.value - w.min) / (w.max - w.min),
      box.center.dy,
    );
    mark('slide');
    final n = (seconds * _fps).round();
    final g = await tester.startGesture(at);
    var x = 0.0;
    for (var i = 1; i <= n; i++) {
      final next = dx * Curves.easeInOutCubic.transform(i / n);
      await g.moveBy(Offset(next - x, 0));
      x = next;
      _touch.value = (at + Offset(x, 0), math.min(1, i / 7));
      await frame();
    }
    await g.up();
    for (var i = 6; i >= 0; i--) {
      _touch.value = i == 0 ? null : (at + Offset(x, 0), i / 7);
      await frame();
    }
  }

  /// Abre "Preguntale" y pregunta: toca la sugerencia, o la escribe si
  /// [typed].
  Future<void> ask(
    String text, {
    bool typed = false,
    double after = 2.6,
  }) async {
    final question = loc(text);
    mark('ask');
    await tap(find.byType(PortyAskButton));
    await hold(.75);
    mark('question');
    if (typed) {
      await type(find.byType(TextField).last, question, each: .04);
      await hold(.15);
      await tap(find.byType(AssistantSendButton).last);
    } else {
      await tap(find.text(question));
    }
    await answered(after: after);
  }

  /// Sube el chat para ver la tarjeta entera.
  Future<void> showCard(double dy, {double after = 2.6}) async {
    mark('card');
    await swipe(const Offset(200, 620), -dy, .55);
    await hold(after);
  }

  /// Hasta que Porty termina de escribir.
  Future<void> answered({double after = 2.6}) async {
    AssistantState state() => ProviderScope.containerOf(
      tester.element(find.byType(AssistantScreen)),
    ).read(assistantProvider(AssistantArgs.session));
    var typing = false;
    for (var i = 0; i < 60 * 20; i++) {
      final last = state().messages.lastOrNull;
      final isAnswer = last?.role == PortfolioQaRole.assistant;
      if (!typing && isAnswer && !last!.isStreaming) {
        typing = true;
        mark('answer');
      }
      if (typing && last!.hasRevealed) break;
      await frame();
    }
    mark('answered');
    await hold(after);
  }

  /// Escribe tecla por tecla.
  Future<void> type(Finder field, String text, {double each = .13}) async {
    for (var i = 1; i <= text.length; i++) {
      await tester.enterText(field, text.substring(0, i));
      await hold(each);
    }
  }

  Future<void> stop() async {
    final p = _ffmpeg!;
    _ffmpeg = null;
    final code = await tester.runAsync(() async {
      await p.stdin.close();
      return p.exitCode;
    });
    expect(code, 0, reason: '$_errors');
    mark('end');
    File('$_out/$name.json').writeAsStringSync(jsonEncode(_marks));
    debugPrint('$_out/$name.mp4: ${(_frames / _fps).toStringAsFixed(2)} s');
  }
}

class _TouchPainter extends CustomPainter {
  _TouchPainter(this.touch);
  final (Offset, double)? touch;

  @override
  void paint(Canvas canvas, Size size) {
    if (touch case (final at, final k)?) {
      final r = 20 + 10 * (1 - k);
      canvas
        ..drawCircle(
          at,
          r,
          Paint()..color = Color.fromRGBO(47, 52, 55, .22 * k),
        )
        ..drawCircle(
          at,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Color.fromRGBO(255, 255, 255, .8 * k),
        );
    }
  }

  @override
  bool shouldRepaint(_TouchPainter old) => old.touch != touch;
}

// ------------------------------------------------------------- app y datos

Future<void> _loadAssets() async {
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
  final file = 'assets/translations/${_locale.toLanguageTag()}.json';
  final texts =
      jsonDecode(File(file).readAsStringSync()) as Map<String, dynamic>;
  Localization.load(_locale, translations: Translations(texts));
  await initializeDateFormatting('en_US');
  await initializeDateFormatting('es_ES');
  await initializeDateFormatting('es_419');
  // Como MyApp en cada idioma.
  Intl.defaultLocale = recordingsInEnglish ? 'en_US' : 'es_419';
  AppLanguage.set(_locale.languageCode);
}

Widget _app(
  Widget home, {
  List<Override> overrides = const [],
  List<RouteBase> routes = const [],
}) {
  final themes = ProviderContainer();
  final theme = themes.read(themeDataLightProvider);
  themes.dispose();
  return ProviderScope(
    overrides: [
      companyBrandLoaderProvider.overrideWithValue(
        CompanyBrandLoader(_Brands()),
      ),
      ...PaywallHarness(tier: SubscriptionTier.gold).overrides,
      aiConsentOverride(),
      ...overrides,
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: [_locale],
      locale: _locale,
      builder:
          (context, child) => Stack(
            children: [
              const Positioned.fill(child: AppBackgroundGradient()),
              child!,
            ],
          ),
      routerConfig: GoRouter(
        initialLocation: '/',
        routes: [GoRoute(path: '/', builder: (_, _) => home), ...routes],
      ),
    ),
  );
}

PositionValuation _pos(String ticker, double value, double gain, double qty) =>
    PortfolioCalculator.valuate(
      position: Position(
        id: ticker,
        ticker: ticker,
        quantity: qty,
        purchasePrice: value / gain / qty,
        purchaseDate: DateTime(2025, 2, 3),
      ),
      currentPrice: value / qty,
    );

/// La cartera de ejemplo de todos los videos: \$10.000, los pesos en % son los
/// de "cien puntos" (30 % directo en tecnología, 52 % contando los fondos).
final _positions = [
  _pos('VOO', 3000, 1.09, 4.5),
  _pos('MSFT', 1800, 1.12, 4),
  _pos('BND', 1500, 1.02, 20),
  _pos('KO', 1300, .97, 18),
  _pos('NVDA', 1200, 1.11, 6.4),
  _pos('XLK', 1200, 1.06, 8),
];

final _summary = _summaryOf(_positions);

PortfolioSummary _summaryOf(List<PositionValuation> positions) {
  final value = positions.fold(0.0, (s, v) => s + v.marketValue);
  final cost = positions.fold(
    0.0,
    (s, v) => s + v.position.purchasePrice * v.position.quantity,
  );
  return PortfolioSummary(
    totalValue: value,
    totalCostBasis: cost,
    totalPnlAbsolute: value - cost,
    totalPnlPercent: (value - cost) / cost * 100,
    valuations: positions,
  );
}

List<Override> _chat(List<ChatTurn> turns) =>
    chatOverrides(summary: _summary, turns: turns);

/// La pestaña de Porty: a donde va "¿Cómo me afecta?".
final _chatTab = GoRoute(
  path: AssistantRouter.path,
  name: AssistantRouter.routeName,
  builder:
      (_, state) => _tab(
        AppNavDestination.assistant,
        AssistantScreen(question: state.extra as AssistantQuestionRequest?),
      ),
);

Widget _tab(AppNavDestination current, Widget body) => Scaffold(
  backgroundColor: Colors.transparent,
  extendBody: true,
  bottomNavigationBar: AppBottomNavBar(
    current: current,
    showNews: true,
    onSelect: (_) {},
  ),
  body: body,
);

/// Un mes de historia que termina en [value]: sube 1,4 % y el último día es el
/// 0,45 % que muestra "Hoy en tu cartera".
List<PortfolioHistoryPoint> _month(double value) {
  final path = marketPath(
    seed: 14,
    vol: .004,
    knots: const [(0, .986), (29, 1 / 1.0045), (30, 1)],
  );
  return [
    for (final (i, k) in path.indexed)
      PortfolioHistoryPoint(
        date: DateTime(2026, 11, 24).add(Duration(days: i)),
        totalValue: value * k,
        totalCostBasis: value * .94,
      ),
  ];
}

const _today = '2026-12-02';

/// La Home, con las mismas secciones y en el mismo orden que HomeScreen.
class _Home extends StatelessWidget {
  const _Home({required this.now, this.marks = 0});
  final DateTime now;
  final int marks;

  @override
  Widget build(BuildContext context) {
    final value = _positions.fold(0.0, (s, v) => s + v.marketValue);
    final cost = _positions.fold(
      0.0,
      (s, v) => s + v.position.purchasePrice * v.position.quantity,
    );
    final month = _month(value);
    final period = HomeChartUtils.periodPnlFromHistory(month);
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBody: true,
      bottomNavigationBar: AppBottomNavBar(
        current: AppNavDestination.home,
        showNews: true,
        onSelect: (_) {},
      ),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeAppBar(firstName: loc('Martín'), now: now),
              PortfolioHeroSection(
                summary: PortfolioSummary(
                  totalValue: value,
                  totalCostBasis: cost,
                  totalPnlAbsolute: value - cost,
                  totalPnlPercent: (value - cost) / cost * 100,
                  valuations: _positions,
                ),
                history: month,
                periodPnlAbsolute: period.absolute,
                periodPnlPercent: period.percent,
                selectedRange: ChartTimeRange.m1,
                onRangeSelected: (_) {},
              ),
              const SizedBox(height: AppDimens.sectionGap),
              DailyBriefTodayCard(
                history: _briefHistory,
                lots: _briefLots,
                footer: marks > 0 ? const PortyInboxEmbedded() : null,
                footerCount: marks,
              ),
              PositionsSection(valuations: _positions),
            ],
          ),
        ),
      ),
    );
  }
}

final _briefLots = [for (final v in _positions) v.position];
final _briefCandles = {
  for (final (ticker, day) in const [
    ('VOO', .2),
    ('MSFT', .9),
    ('BND', .1),
    ('KO', -.8),
    ('NVDA', 2.1),
    ('XLK', .6),
  ])
    ticker: [
      PriceCandle(date: DateTime(2026, 11, 24), close: _close(ticker, day)),
      PriceCandle(date: DateTime(2026, 11, 25), close: _close(ticker, 0)),
    ],
};

double _close(String ticker, double day) =>
    _positions.firstWhere((p) => p.position.ticker == ticker).currentPrice /
    (1 + day / 100);

final _briefHistory = [
  for (final (i, d) in [(0, 24), (1, 25)])
    PortfolioHistoryPoint(
      date: DateTime(2026, 11, d),
      totalValue: _briefLots.fold(
        0.0,
        (s, l) => s + l.quantity * _briefCandles[l.ticker]![i].close,
      ),
      totalCostBasis: 9400,
    ),
];

Map<String, Object?> _article(String id, String ticker, String title) => {
  'id': id,
  'ticker': ticker,
  'kind': 'held',
  'title': title,
  'source': 'Diario de ejemplo',
  'domain': 'example.com',
  'url': 'https://example.com/$id',
  'published_at': '${_today}T07:10:00Z',
  'lang': 'es',
  'preferred': false,
  'image_url': 'https://example.com/$id.jpg',
};

final _bundle = <String, Object?>{
  ...bundleFixture('bundle_feed_premium'),
  'as_of': '${_today}T08:01:00Z',
  'mine': [
    _article(
      'h1',
      'NVDA',
      'NVIDIA presentó un chip nuevo para inteligencia artificial',
    ),
    _article(
      'h2',
      'MSFT',
      'Microsoft suma más funciones de IA a sus programas',
    ),
    _article('h3', 'VOO', 'Qué cambió en el S&P 500, el índice que sigue VOO'),
  ],
  'topics': <Object?>[],
  'videos': <Object?>[],
  'sources': <String, Object?>{},
};

/// El feed completo: lo tuyo, un video de lo tuyo, el mercado, un tema y su
/// video. Los números son inventados.
final _feed = <String, Object?>{
  ..._bundle,
  'holding_videos': [
    {
      'video_id': 'ejemploAAA1',
      'title': 'Qué tiene adentro un fondo como XLK',
      'channel': 'Canal de ejemplo',
      'ticker': 'XLK',
      'published_at': '${_today}T01:00:00Z',
      'url': 'https://www.youtube.com/watch?v=ejemploAAA1',
      'thumbnail': 'https://example.com/v1.jpg',
    },
  ],
  'topics': [
    {
      'topic_id': 'fed_rates',
      'label': 'Tasas de interés',
      'status': 'ok',
      'summary': [
        {
          'text': 'El banco central mantuvo la tasa sin cambios.',
          'source_ids': ['c1'],
        },
        {
          'text': 'Los bonos casi no se movieron después del anuncio.',
          'source_ids': ['c1'],
        },
      ],
      'as_of': '${_today}T06:35:00Z',
    },
  ],
  'market': {
    'instruments': [
      for (final (label, kind, pct) in const [
        ('Acciones de EE. UU.', 'index', .4),
        ('Acciones tecnológicas', 'index', .6),
        ('Petróleo', 'commodity', -.8),
      ])
        {
          'symbol': label,
          'label': label,
          'kind': kind,
          'pct': pct,
          'as_of': '${_today}T07:00:00Z',
        },
    ],
    'pulse': [
      {
        'text': 'El mercado subió un poco, con las tecnológicas adelante.',
        'source_ids': ['c1'],
        'topic_id': null,
      },
    ],
  },
  'videos': [
    {
      'video_id': 'ejemploAAA2',
      'title': 'Qué son las tasas y por qué importan',
      'channel': 'Canal de ejemplo',
      'topic_id': 'fed_rates',
      'published_at': '${_today}T01:00:00Z',
      'url': 'https://www.youtube.com/watch?v=ejemploAAA2',
      'thumbnail': 'https://example.com/v2.jpg',
    },
  ],
  'sources': {
    'c1': {
      'title': 'Nota de ejemplo',
      'source': 'Diario de ejemplo',
      'domain': 'example.com',
      'url': 'https://example.com/c1',
    },
  },
};

class _Store extends FakeDailyBriefStore {
  _Store([Map<String, Object?>? bundle])
    : super(
        claims: const [BriefClaimGranted(courtesy: false, attempt: 1)],
        bundleBody: loc(bundle ?? _bundle),
      );
}

/// Los resúmenes de Porty. Con [_Explain.manual], cada uno llega cuando la
/// toma lo pide, para que se vea "leyendo la nota" y después el resumen.
class _Explain extends NewsExplainClient {
  static bool manual = false;
  static final _waiting = <String, Completer<void>>{};
  static Completer<void> _gate(String id) =>
      _waiting.putIfAbsent(id, Completer<void>.new);
  static void arrive(String id) => _gate(id).complete();

  static const _texts = {
    'h1':
        'La nota cuenta para qué sirve el chip nuevo: lo usan los centros '
        'de datos donde funcionan los programas de inteligencia '
        'artificial.',
    'h2':
        'La nota repasa las funciones de inteligencia artificial que '
        'Microsoft fue sumando a los programas que ya vende, y qué '
        'espera ganar con eso.',
    'h3':
        'La nota cuenta que entraron y salieron empresas del índice que '
        'sigue VOO. El fondo se ajusta solo cuando eso pasa.',
  };

  @override
  Future<NewsExplanation?> explain(NewsExplainRequest request) async {
    final id = request.url.split('/').last;
    if (manual) await _gate(id).future;
    return NewsExplanation(summary: loc(_texts[id]!));
  }
}

/// Fotos de ejemplo: un degradé con un ícono (nunca fotos de notas reales).
Future<Uint8List> _photo(int seed) async {
  final (colors, icon) =
      [
        (const [Color(0xFF3F6472), Color(0xFF8FB0B8)], Icons.memory_rounded),
        (const [Color(0xFF6B4E71), Color(0xFFC9A6B8)], Icons.code_rounded),
        (const [Color(0xFF3F5E47), Color(0xFFA9C2A6)], Icons.public_rounded),
        (const [Color(0xFF8A5A33), Color(0xFFD9B08C)], Icons.category_rounded),
        (const [Color(0xFF4A5A78), Color(0xFFA9B7CF)], Icons.percent_rounded),
      ][seed];
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(800, 500);
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(800, 500),
        colors,
      ),
  );
  for (final (r, a) in const [(330.0, .07), (230.0, .09), (140.0, .12)]) {
    canvas.drawCircle(
      const Offset(400, 250),
      r,
      Paint()..color = Colors.white.withValues(alpha: a),
    );
  }
  final text = TextPainter(
    textDirection: ui.TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: 'MaterialIcons',
        fontSize: 170,
        color: Colors.white.withValues(alpha: .95),
      ),
    ),
  )..layout();
  text.paint(canvas, Offset(400 - text.width / 2, 250 - text.height / 2));
  final image = await recorder.endRecording().toImage(800, 500);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

UserGoal _goal(
  String id,
  String label,
  double target, {
  required int months,
  required int ago,
  required double saved,
}) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month - ago, now.day);
  return UserGoal(
    id: id,
    label: loc(label),
    type: GoalType.purchase,
    targetAmount: target,
    targetDate: DateTime(start.year, start.month + months, start.day),
    snapshot: GoalPlanSnapshot(
      inputs: SavingsPlanInputs(
        targetAmount: target,
        months: months,
        currentAmount: 0,
        risk: RiskTolerance.conservative,
        startDate: start,
        monthlyContribution: target / months,
      ),
    ),
    status: GoalStatus.active,
    createdAt: start,
    externalSavings: saved,
  );
}

/// Recargar no vacía la lista (el repo real, sin sesión, devuelve cero).
class _Goals extends FakeGoals {
  _Goals(super.goals);
  @override
  Future<List<UserGoal>> load() async => state.goals;
}

class _Alerts extends PriceAlertsRepository {
  _Alerts() : super(client: () => null);

  PriceAlert _of(PriceAlertDraft d) => PriceAlert(
    id: 'n',
    symbol: d.symbol,
    condition: d.condition,
    target: d.target,
    referencePrice: d.referencePrice,
    repeatDaily: d.repeatDaily,
    status: PriceAlertStatus.active,
    createdAt: DateTime(2026, 12, 2),
    lastPrice: 187.5,
  );

  @override
  Future<List<PriceAlert>> list() async => [
    PriceAlert(
      id: 'a',
      symbol: 'KO',
      condition: PriceAlertCondition.below,
      target: 68,
      status: PriceAlertStatus.active,
      createdAt: DateTime(2026, 11, 20),
      lastPrice: 72.2,
    ),
  ];

  @override
  Future<PriceAlert> create(PriceAlertDraft draft) async => _of(draft);
}

final _cash = loc('EFECTIVO');

class _Plan implements AllocationRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<AllocationPlan?> load() async =>
      AllocationPlan(targets: {'VOO': 40, 'BND': 30, 'AAPL': 20, _cash: 10});
}

/// Los logos que usa la app (Finnhub), bajados por grabar.sh a
/// grabaciones/logos. Los fondos no tienen: va el monograma, como en la app.
class _Brands implements CompanyBrandRepository {
  static final _files = {
    for (final t in const ['NVDA', 'MSFT', 'KO', 'AAPL'])
      if (File('$_out/logos/$t.png').existsSync())
        t: File('$_out/logos/$t.png').readAsBytesSync(),
  };

  static String _url(String ticker) => 'https://logos.test/$ticker';

  /// Deja los logos en la caché de imágenes antes de grabar.
  static Future<void> load() async {
    for (final MapEntry(key: ticker, value: bytes) in _files.entries) {
      final image = await decodeImageFromList(bytes);
      PaintingBinding.instance.imageCache.putIfAbsent(
        NetworkImage(_url(ticker)),
        () =>
            OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
      );
    }
  }

  @override
  Future<CompanyBrand?> getBrand(String ticker) async => CompanyBrand(
    ticker: ticker,
    logoUrl: _files.containsKey(ticker) ? _url(ticker) : null,
  );
}

class _Quotes extends FakeQuotes {
  _Quotes() : super(_briefCandles);
  @override
  Future<Either<HttpError, double>> getCurrentPrice(String ticker) async =>
      Right(const {'VOO': 666.67, 'QQQ': 625.0}[ticker] ?? 187.5);
}

WeeklyReport _report() {
  final raw =
      ((jsonDecode(
                    File(
                      'test/screenshots/weekly_report_samples.json',
                    ).readAsStringSync(),
                  )
                  as Map)['good_week']
              as Map)
          .cast<String, dynamic>();
  Map<String, Object?> source(String ticker, String title) => {
    'ticker': ticker,
    'title': title,
    'source': 'Diario de ejemplo',
    'url': 'https://example.com/$ticker',
    'date': '2026-12-16',
  };
  return WeeklyReport.tryParse({
    ...raw,
    ...loc(<String, Object?>{
      'week': '2026-12-14',
      'change_pct': 1.2,
      'change_abs': 118.58,
      'value_end': 10000.0,
      'sp500_pct': .9,
      'comparison': 'similar',
      'daily': [
        for (final (day, p, s) in const [
          ('2026-12-11', 0.0, 0.0),
          ('2026-12-14', .5, .3),
          ('2026-12-15', .2, .4),
          ('2026-12-16', .7, .5),
          ('2026-12-17', 1.0, .6),
          ('2026-12-18', 1.2, .9),
        ])
          {'day': day, 'p': p, 's': s},
      ],
      'movers': [
        {
          'ticker': 'NVDA',
          'move_pct': 5.0,
          'contribution_pp': .6,
          'bought_this_week': false,
          'role': 'addedMost',
          'why': 'Subió en la semana en que presentó un chip nuevo.',
          'source': source('NVDA', 'Presentó un chip nuevo'),
        },
        {
          'ticker': 'KO',
          'move_pct': -1.8,
          'contribution_pp': -.2,
          'bought_this_week': false,
          'role': 'subtractedMost',
          'why': 'Aflojó en una semana en la que subió más la tecnología.',
          'source': null,
        },
      ],
      'news': [
        {
          'ticker': 'MSFT',
          'title': 'Microsoft suma más funciones de IA a sus programas',
          'source': 'Diario de ejemplo',
          'url': 'https://example.com/n',
          'date': '2026-12-16',
        },
      ],
      'investors': <Object?>[],
      'upcoming_earnings': <Object?>[],
      'reading':
          'Tu cartera subió parecido al mercado. Lo que más sumó fue NVDA.',
      'learn': {
        'concept': 'Qué es un reporte de resultados',
        'text':
            'Cada trimestre las empresas cuentan cuánto vendieron y ganaron. '
            'El precio puede moverse ese día.',
      },
    }),
  })!;
}

PortfolioDiagnosis _diagnosis() => PortfolioDiagnosisBuilder.build(
  DiagnosisInputs(
    valuations: _positions,
    sectorByTicker: const {
      'MSFT': 'Tecnología',
      'NVDA': 'Tecnología',
      'KO': 'Consumo defensivo',
    },
    funds: const {
      'VOO': FundLook(
        holdings: {'NVDA': 7.5},
        sectors: {'Tecnología': 33.33, 'Finanzas': 18, 'Salud': 14},
        expenseRatioPct: .07,
        stockPct: 100,
      ),
      'XLK': FundLook(
        holdings: {'NVDA': 11},
        sectors: {'Tecnología': 100},
        expenseRatioPct: .2,
        stockPct: 100,
      ),
      'BND': FundLook(expenseRatioPct: .03, stockPct: 0),
    },
    now: DateTime(2026, 12, 2),
  ),
);

/// Lo que Porty te marca al pie de "Hoy en tu cartera".
final _marks = [
  PortyInsight(
    kind: PortyInsightKind.allocationDrift,
    subject: 'plan',
    tone: PortyInsightTone.attention,
    score: 84,
    ticker: 'VOO',
    numbers: {'current': 30, 'target': 25},
  ),
  PortyInsight(
    kind: PortyInsightKind.goalAlmost,
    subject: 'g',
    tone: PortyInsightTone.good,
    score: 70,
    goalLabel: loc('Notebook'),
    numbers: {'pct': 93, 'left': 84},
  ),
  PortyInsight(
    kind: PortyInsightKind.alertNear,
    subject: 'a1',
    tone: PortyInsightTone.neutral,
    score: 60,
    ticker: 'NVDA',
    numbers: {'price': 198.2, 'target': 200, 'distance': .9},
  ),
];

// ------------------------------------------------------------- traer la cartera

final _note = loc('10 VOO, 2000 dólares en QQQ y 5 de NVDA');

/// Lee cualquier archivo, captura o texto en un segundo.
class _ImportClient implements StatementImportClient {
  Map<String, Object?> _row(String t, String n, num q, num? price) => {
    'ticker': t,
    'name': n,
    'quantity': q,
    if (price != null) 'purchase_price': price,
    if (price != null) 'purchase_date': '2026-03-16',
  };

  @override
  Future<StatementReadResult> readNote(String note) async {
    await Future<void>.delayed(const Duration(milliseconds: 550));
    return StatementReadResult.fromJson({
      'source': 'ai',
      'rows': [
        {'ticker': 'VOO', 'quantity': 10},
        {'ticker': 'QQQ', 'quantity': 0, 'amount': 2000},
        {'ticker': 'NVDA', 'quantity': 5},
      ],
    });
  }

  @override
  Future<StatementReadResult> read({
    required String filename,
    required Uint8List bytes,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 550));
    return StatementReadResult.fromJson({
      'source': filename.endsWith('.csv') ? 'csv' : 'ai',
      'rows': [
        _row('VOO', 'Vanguard S&P 500 ETF', 4.5, 611.62),
        _row('MSFT', 'Microsoft', 4, 401.79),
        _row('BND', 'Vanguard Total Bond Market ETF', 20, 73.53),
        _row('KO', 'Coca-Cola', 18, 74.45),
        _row('NVDA', 'NVIDIA', 6.4, 168.92),
      ],
    });
  }
}

class _AddOk implements PositionRepository {
  @override
  Future<Either<HttpError, Position>> addPosition({
    required String ticker,
    required double quantity,
    required double purchasePrice,
    required DateTime purchaseDate,
  }) async => Right(
    Position(
      id: ticker,
      ticker: ticker,
      quantity: quantity,
      purchasePrice: purchasePrice,
      purchaseDate: purchaseDate,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoClosed implements ClosedPositionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// El reconocedor de voz del teléfono: va mandando lo que "escucha".
class _Dictation extends ChatDictation {
  bool _on = false;
  @override
  bool get isListening => _on;

  @override
  Future<DictationFailure?> start({
    required String languageCode,
    required ValueChanged<String> onText,
  }) async {
    _on = true;
    notifyListeners();
    final words = _note.split(' ');
    Future<void> talk() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      for (var i = 1; i <= words.length && _on; i++) {
        onText(words.take(i).join(' '));
        await Future<void>.delayed(const Duration(milliseconds: 140));
      }
    }

    talk();
    return null;
  }

  @override
  Future<void> stop() async => cancel();

  @override
  Future<void> cancel() async {
    if (!_on) return;
    _on = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _on = false;
    super.dispose();
  }
}

/// eToro: sin conectar hasta que vuelve del navegador.
class _Etoro implements EtoroConnectionRepository, EtoroAuthLauncher {
  bool _done = false;

  @override
  Future<EtoroConnection> load() async =>
      _done
          ? EtoroConnection(
            status: EtoroConnectionStatus.connected,
            lastSyncAt: DateTime.now(),
            lastResult: EtoroImportResult(
              imported: 6,
              closedImported: 2,
              notImported: const [],
              closedNotImported: const [],
              possibleDuplicates: const [],
              syncedAt: DateTime.now(),
            ),
          )
          : EtoroConnection.notConnected;

  @override
  Future<Uri> startConnect() async => Uri.parse('https://example.com');

  @override
  Future<Uri?> authenticate(Uri url) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    _done = true;
    return Uri.parse('porty-etoro://ok?status=ok');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Binance implements BinanceRepository {
  @override
  Future<BinanceConnection> load() async => const BinanceConnection();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Snaptrade implements SnaptradeRepository {
  @override
  Future<SnaptradeConnection> load() async => const SnaptradeConnection();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _brokers() {
  final etoro = _Etoro();
  return _app(
    const ConnectBrokerScreen(),
    overrides: [
      etoroConnectionRepositoryProvider.overrideWithValue(etoro),
      etoroAuthLauncherProvider.overrideWithValue(etoro),
      binanceRepositoryProvider.overrideWithValue(_Binance()),
      snaptradeRepositoryProvider.overrideWithValue(_Snaptrade()),
    ],
    routes: [...EtoroRouter.getRoutes(), SnaptradeRouter.getRoute()],
  );
}

Widget _import(String file) {
  // El aviso de privacidad sale una sola vez: acá ya lo aceptó.
  SharedPreferences.setMockInitialValues({
    ImportAiNotice.prefsKey: ImportAiNotice.version,
  });
  Future<PickedStatement?> pick() async =>
      PickedStatement(name: loc(file), bytes: Uint8List(1));
  return _app(
    const StatementImportScreen(),
    overrides: [
      chatDictationProvider.overrideWith((ref) => _Dictation()),
      statementImportProvider.overrideWith(
        (ref) => StatementImportNotifier(
          client: _ImportClient(),
          pick: pick,
          pickScreenshot: pick,
          getCurrentPrice: GetCurrentPriceUseCase(quoteRepository: _Quotes()),
          addPosition: AddPositionUseCase(repository: _AddOk()),
          closePosition: ClosePositionUseCase(repository: _NoClosed()),
          held: () => const {},
          positionLimit: () => null,
        ),
      ),
    ],
  );
}

// ------------------------------------------------------------- tomas

typedef _Take =
    ({
      Future<Widget> Function(WidgetTester tester) app,
      Future<void> Function(_Recorder r) script,
    });

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<List<Override>> briefOverrides(
    WidgetTester tester, {
    Map<String, Object?>? bundle,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = _Store(bundle);
    final controller = DailyBriefController(
      aiAllowed: () => true,
      store: store,
      numbers: DailyBriefNumbersLoader(quotes: _Quotes()),
      writer: FakeDailyBriefWriter(
        writing: DailyBriefWriting(
          prose: DailyBriefProse(
            why: [
              BriefLine(
                ticker: 'NVDA',
                text: loc('Subió el día que presentó un chip nuevo.'),
                newsId: 'h1',
              ),
              BriefLine(
                ticker: 'MSFT',
                text: loc('Sumó funciones de IA a sus programas.'),
                newsId: 'h2',
              ),
            ],
          ),
          rounds: 1,
        ),
      ),
      userId: () => 'u',
      clock: briefNow,
      language: () => AppLanguage.code,
    );
    await controller.ensureFor(_briefHistory, _briefLots);
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      dailyBriefRepositoryProvider.overrideWithValue(store),
      dailyBriefControllerProvider.overrideWith((ref) => controller),
      newsFeedAvailableProvider.overrideWithValue(true),
      newsExplainClientProvider.overrideWithValue(_Explain()),
      newsHoldingWeightsProvider.overrideWithValue({
        for (final v in _positions) v.position.ticker: v.marketValue / 100,
      }),
      newsHoldingDayMovesProvider.overrideWithValue(const {'NVDA': 2.1}),
      newsPreferencesStoreProvider.overrideWithValue(
        FakeNewsPreferencesStore(),
      ),
      portyUnreadMessagesProvider.overrideWithValue(const []),
      portyTodayInsightsProvider.overrideWithValue(_marks),
    ];
  }

  Future<Widget> news(WidgetTester t, {List<ChatTurn>? chat}) async {
    final photos = [
      for (var i = 0; i < 5; i++) (await t.runAsync(() => _photo(i)))!,
    ];
    const order = ['h1', 'h2', 'h3', 'v1', 'v2'];
    NewsPhoto.debugProvider =
        (url) => MemoryImage(
          photos[math.max(0, order.indexWhere((id) => url.contains(id)))],
        );
    addTearDown(() => NewsPhoto.debugProvider = null);
    return _app(
      _tab(AppNavDestination.news, const NewsFeedScreen()),
      overrides: [
        ...await briefOverrides(t, bundle: _feed),
        if (chat != null) ..._chat(chat),
      ],
      routes: [_chatTab],
    );
  }

  /// Escribe [text] en el chat, manda y espera la respuesta con su tarjeta.
  Future<void> question(_Recorder r, String text, {double card = 0}) async {
    await r.hold(.5);
    r.mark('question');
    await r.type(find.byType(TextField), loc(text), each: .05);
    await r.hold(.2);
    await r.tap(find.byType(AssistantSendButton));
    await r.answered(after: card > 0 ? 1.6 : 3.2);
    if (card > 0) await r.showCard(card);
  }

  final takes = <String, _Take>{
    'diagnostico': (
      app:
          (_) async => _app(
            const PortfolioDiagnosisScreen(),
            overrides: [
              portfolioDiagnosisProvider.overrideWith(
                (ref) async => _diagnosis(),
              ),
              diagnosisBridgeEnabledProvider.overrideWith((ref) async => false),
            ],
          ),
      script: (r) async {
        await r.hold(5.5);
      },
    ),
    'noticias': (
      app: (t) async {
        _Explain.manual = true;
        return news(t);
      },
      script: (r) async {
        const from = Offset(300, 640);
        Future<void> next(String name, double hold) async {
          await r.swipe(from, -330, .2);
          await r.hold(.12);
          r.mark(name);
          await r.hold(hold);
        }

        await r.hold(.7);
        for (final (id, wait, read) in const [
          ('h3', .35, 1.2),
          ('h2', .25, .85),
          ('h1', .25, .85),
        ]) {
          await next(id, wait);
          _Explain.arrive(id);
          r.mark('${id}_resumen');
          await r.hold(read);
        }
        await next('video', .5);
        await next('mercado', .95);
        await next('tema', .95);
        await next('video2', .4);
        await next('fin', 1.4);
      },
    ),
    'noticias_chat': (
      app: (t) async {
        _Explain.manual = false;
        return news(
          t,
          chat: const [
            ChatTurn(
              'NVDA es el 12% de tu cartera, y además está adentro de VOO y '
              'de XLK. Por eso, si se mueve por esta noticia, lo vas a notar.',
              cards: [
                {
                  'component': 'QaConcentrationBar',
                  'title': 'Tu cartera',
                  'items': [
                    {'ticker': 'VOO', 'weightPct': 30},
                    {'ticker': 'MSFT', 'weightPct': 18},
                    {'ticker': 'BND', 'weightPct': 15},
                    {'ticker': 'KO', 'weightPct': 13},
                    {'ticker': 'NVDA', 'weightPct': 12, 'isHighlighted': true},
                  ],
                },
              ],
            ),
          ],
        );
      },
      script: (r) async {
        for (var i = 0; i < 3; i++) {
          await r.tester.drag(
            find.byKey(const Key('news-feed-pager')),
            const Offset(0, -500),
          );
          await r.tester.pump(const Duration(seconds: 1));
          await r.tester.pump(const Duration(seconds: 1));
        }
        await r.hold(.6);
        r.mark('ask');
        await r.tap(find.text(loc('¿Cómo me afecta?')).hitTestable());
        await r.answered();
      },
    ),
    'metas': (
      app: (_) async {
        final now = DateTime.now();
        final goals = _Goals([
          _goal('v', 'Viaje', 3000, months: 12, ago: 6, saved: 1500),
          _goal('n', 'Notebook', 1200, months: 10, ago: 9, saved: 1116),
          _goal(
            'e',
            'Fondo de emergencia',
            5000,
            months: 24,
            ago: 5,
            saved: 1150,
          ),
        ]);
        return _app(
          Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            bottomNavigationBar: AppBottomNavBar(
              current: AppNavDestination.goals,
              showNews: true,
              onSelect: (_) {},
            ),
            body: const GoalsScreen(),
          ),
          overrides: [
            ...contribOverrides(
              goals: goals,
              repo: FakeContributionsRepo(
                items: [
                  for (var i = 0; i < 6; i++)
                    contrib('c$i', 250, DateTime(now.year, now.month - i, 5)),
                ],
              ),
            ),
            goalHoldingsProvider.overrideWithValue(const {}),
            ..._chat(const [
              ChatTurn(
                'Llegás un mes antes. Te armé la cuenta para que veas cómo '
                'crece, y la podés ajustar acá mismo.',
                cards: [
                  {
                    'component': 'QaSavingsPlan',
                    'planId': '{{plan_id}}',
                    'focus': 'growth',
                  },
                ],
                calls: [
                  (
                    'get_goal_projection',
                    {'goal_id': 'g1', 'monthly_contribution': 300},
                  ),
                ],
              ),
            ]),
          ],
          routes: [GoalsRouter.getDetailRoute()],
        );
      },
      script: (r) async {
        await r.hold(1.2);
        await r.tap(find.text(loc('Viaje')));
        // Sin scroll: más abajo el plan nombra ETFs reales, y en un anuncio
        // no se muestran como sugerencia.
        await r.hold(1.2);
        await r.ask('¿Y si ahorro \$300 por mes?', typed: true, after: .5);
        await r.showCard(235, after: 1.5);
        await r.slide(find.byType(Slider).hitTestable().first, 50, .8);
        await r.hold(2);
      },
    ),
    'alertas': (
      app:
          (_) async => _app(
            _tab(AppNavDestination.assistant, const AssistantScreen()),
            overrides: [
              priceAlertsRepositoryProvider.overrideWithValue(_Alerts()),
              ..._chat(const [
                ChatTurn(
                  'Dale. Confirmá y te aviso cuando llegue, así no tenés que '
                  'estar mirando.',
                  cards: [
                    {
                      'component': 'QaActionProposal',
                      'proposalId': '{{proposal_id}}',
                    },
                  ],
                  calls: [
                    (
                      'propose_price_alert',
                      {'ticker': 'NVDA', 'condition': 'above', 'target': 200},
                    ),
                  ],
                ),
              ]),
            ],
          ),
      script: (r) async {
        await r.hold(.5);
        r.mark('question');
        await r.type(
          find.byType(TextField),
          loc('Avisame si NVDA llega a 200'),
          each: .05,
        );
        await r.hold(.2);
        await r.tap(find.byType(AssistantSendButton));
        await r.answered(after: .8);
        r.mark('confirm');
        await r.tap(find.text(loc('Crear alerta')).last);
        await r.hold(2);
      },
    ),
    // Preguntarle cualquier cosa directamente (video de presentación).
    'preg_cartera': (
      app:
          (_) async => _app(
            _tab(AppNavDestination.assistant, const AssistantScreen()),
            overrides: _chat(const [
              ChatTurn(
                'Viene en positivo desde que compraste. VOO es la que más pesa y KO, '
                'la única que está abajo.',
                cards: [
                  {'component': 'QaPositionsSnapshot'},
                ],
                calls: [],
              ),
            ]),
          ),
      script: (r) => question(r, '¿Cómo viene mi cartera?'),
    ),
    'preg_noticia': (
      app:
          (_) async => _app(
            _tab(AppNavDestination.assistant, const AssistantScreen()),
            overrides: _chat(const [
              ChatTurn(
                'Presentó un chip nuevo para inteligencia artificial. Es el 12% de tu '
                'cartera, así que te toca de cerca.',
                cards: [
                  {'component': 'QaNewsSummary', 'ticker': 'NVDA'},
                ],
                calls: [
                  (
                    'get_news',
                    {
                      'tickers': ['NVDA'],
                    },
                  ),
                ],
              ),
            ]),
          ),
      script: (r) => question(r, '¿Qué pasó con NVIDIA?'),
    ),
    'preg_empresa': (
      app:
          (_) async => _app(
            _tab(AppNavDestination.assistant, const AssistantScreen()),
            overrides: _chat(const [
              ChatTurn(
                'Te armé un resumen de Microsoft con lo más importante.',
                cards: [
                  {
                    'component': 'QaCompanyAnalysis',
                    'ticker': 'MSFT',
                    'summary':
                        'Vende programas y servicios en la nube a empresas de todo el mundo, y gana bien con lo que factura.',
                    'keyPoints': [
                      {
                        'tone': 'strength',
                        'text': 'Le quedan 36 de cada 100 dólares que vende.',
                      },
                      {
                        'tone': 'neutral',
                        'text': 'Paga un dividendo chico: 0,7% por año.',
                      },
                      {
                        'tone': 'watch',
                        'text':
                            'Está gastando mucho en inteligencia artificial.',
                      },
                    ],
                    'metrics': [
                      {
                        'key': 'pe_ttm',
                        'explanation': 'Pagás 32 veces lo que gana por año.',
                      },
                      {
                        'key': 'net_margin_ttm',
                        'explanation':
                            'De cada 100 dólares que vende, le quedan 36.',
                      },
                      {
                        'key': 'roe_ttm',
                        'explanation':
                            'Gana 33 dólares por cada 100 de sus accionistas.',
                      },
                    ],
                  },
                ],
                calls: [
                  (
                    'get_quote',
                    {
                      'tickers': ['MSFT'],
                    },
                  ),
                  (
                    'get_fundamentals',
                    {
                      'tickers': ['MSFT'],
                    },
                  ),
                  (
                    'get_earnings',
                    {
                      'tickers': ['MSFT'],
                    },
                  ),
                  (
                    'get_news',
                    {
                      'tickers': ['MSFT'],
                    },
                  ),
                ],
              ),
            ]),
          ),
      script: (r) => question(r, 'Analizame Microsoft', card: 330),
    ),
    'preg_comparar': (
      app:
          (_) async => _app(
            _tab(AppNavDestination.assistant, const AssistantScreen()),
            overrides: _chat(const [
              ChatTurn(
                'En el último año subieron las dos, y Microsoft un poco más que Apple.',
                cards: [
                  {
                    'component': 'QaCompareChart',
                    'tickers': ['AAPL', 'MSFT'],
                    'initialRange': '1Y',
                  },
                ],
                calls: [
                  (
                    'get_quote',
                    {
                      'tickers': ['AAPL', 'MSFT'],
                    },
                  ),
                ],
              ),
            ]),
          ),
      script: (r) => question(r, 'Comparame Apple y Microsoft'),
    ),
    'plan': (
      app:
          (_) async => _app(
            const AllocationScreen(),
            overrides: [
              allocationRepositoryProvider.overrideWithValue(_Plan()),
              goalHoldingsProvider.overrideWithValue({
                'VOO': 520.0,
                'BND': 250.0,
                'AAPL': 150.0,
                _cash: 80.0,
              }),
              ...chatOverrides(
                summary: _summaryOf([
                  _pos('VOO', 5200, 1.09, 7.8),
                  _pos('BND', 2500, 1.02, 33.3),
                  _pos('AAPL', 1500, 1.06, 6),
                  _pos(_cash, 800, 1, 800),
                ]),
                turns: const [
                  ChatTurn(
                    'Para acercarte a tu plan, sin vender nada: va a lo que '
                    'hoy está por debajo de lo que elegiste.',
                    cards: [
                      {'component': 'QaAllocationPlan'},
                    ],
                    calls: [
                      ('get_allocation_plan', {'contribution_usd': 500}),
                    ],
                  ),
                ],
              ),
            ],
          ),
      script: (r) async {
        await r.hold(2);
        await r.ask('¿Cómo reparto \$500 de aporte?', typed: true, after: .7);
        await r.showCard(312);
      },
    ),
    'semanal': (
      app:
          (_) async => weekly.reportApp(
            weekly.FixedWeeklyReportController(weekly.ready(_report())),
            openScreen: true,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: [_locale],
            locale: _locale,
            holdings: const {'NVDA': 1200, 'KO': 1300, 'MSFT': 1800},
            extraOverrides: [
              // Sin la vibración, que ya la pone `reportApp`.
              ...PaywallHarness(tier: SubscriptionTier.gold).overrides.skip(1),
              aiConsentOverride(),
              ..._chat(const [
                ChatTurn(
                  'Tu cartera subió 1.2%, un poco más que el S&P 500. NVDA fue '
                  'la que más sumó, y KO la más floja.',
                  cards: [
                    {
                      'component': 'QaTopMovers',
                      'periodLabel': 'esta semana',
                      'best': {'ticker': 'NVDA', 'changePct': 5.0},
                      'worst': {'ticker': 'KO', 'changePct': -1.8},
                    },
                  ],
                ),
              ]),
              companyBrandLoaderProvider.overrideWithValue(
                CompanyBrandLoader(_Brands()),
              ),
            ],
          ),
      script: (r) async {
        const from = Offset(300, 660);
        await r.hold(1.9);
        await r.swipe(from, -290, .6);
        await r.hold(1.1);
        await r.ask('Resumime la semana en dos líneas');
      },
    ),
    'brief': (
      app:
          (t) async => _app(
            _Home(now: DateTime(2026, 12, 2, 8, 5)),
            overrides: [
              ...await briefOverrides(t),
              ..._chat(const [
                ChatTurn(
                  'Te sumó: NVDA es el 12% de tu cartera y fue lo que más la '
                  'movió hoy. Mirá cómo viene.',
                  cards: [
                    {
                      'component': 'QaPriceChart',
                      'ticker': 'NVDA',
                      'initialRange': '1M',
                      'currentPrice': 187.5,
                      'weightPct': 12,
                    },
                  ],
                  calls: [
                    (
                      'get_quote',
                      {
                        'tickers': ['NVDA'],
                      },
                    ),
                  ],
                ),
              ]),
            ],
            routes: [_chatTab],
          ),
      script: (r) async {
        await r.hold(1);
        await r.tap(find.byType(DailyBriefTodayCard));
        await r.hold(2);
        r.mark('ask');
        await r.tap(find.textContaining(loc('¿Cómo me afecta?')).first);
        await r.answered();
      },
    ),
    'proactivo': (
      app:
          (t) async => _app(
            _Home(now: DateTime(2026, 12, 2, 18, 30), marks: _marks.length),
            overrides: [
              ...await briefOverrides(t),
              ...contribOverrides(
                goals: _Goals([
                  _goal('n', 'Notebook', 1200, months: 10, ago: 9, saved: 1116),
                ]),
                repo: FakeContributionsRepo(items: const []),
              ),
              goalHoldingsProvider.overrideWithValue(const {}),
              ..._chat(const [
                ChatTurn(
                  '¡Muy poco! Ya juntaste el 93% y vas a tiempo: con tu '
                  'próximo aporte llegás.',
                  cards: [
                    {'component': 'QaGoalStatus', 'goal': 'Notebook'},
                  ],
                ),
              ]),
            ],
          ),
      script: (r) async {
        await r.hold(1);
        await r.tap(find.byType(DailyBriefTodayCard));
        await r.hold(1.8);
        r.mark('ask');
        await r.tap(find.textContaining(loc('Te falta poco para')).first);
        await r.answered(after: .4);
        await r.showCard(110);
      },
    ),
    // Traer la cartera: las seis maneras.
    'etoro': (
      app: (_) async => _brokers(),
      script: (r) async {
        await r.hold(.5);
        await r.tap(find.text('eToro').last);
        await r.hold(.75);
        await r.tap(find.text(loc('Conectar eToro')));
        await r.hold(2.6);
      },
    ),
    'otrobroker': (
      app: (_) async => _brokers(),
      script: (r) async {
        await r.hold(.55);
        await r.tap(find.text(loc('Otro bróker')));
        await r.hold(2.4);
      },
    ),
    'captura': (
      app: (_) async => _import('captura.png'),
      script: (r) async {
        await r.hold(.6);
        await r.tap(find.text(loc('Una captura de pantalla')));
        await r.hold(3.4);
      },
    ),
    'archivo': (
      app: (_) async => _import('posiciones.csv'),
      script: (r) async {
        await r.hold(.5);
        await r.tap(find.text(loc('Un archivo de tu bróker')));
        await r.hold(1.75);
        await r.tap(find.text(loc('Importar 5 posiciones')));
        await r.hold(2.2);
      },
    ),
    'voz': (
      app: (_) async => _import(''),
      script: (r) async {
        await r.hold(.3);
        await r.tap(find.text(loc('Escribilo o decilo')));
        await r.hold(.5);
        await r.tap(find.byType(AssistantMicButton));
        await r.hold(1.75);
        await r.tap(find.text(loc('Que lo lea Porty')));
        await r.hold(2.6);
      },
    ),
    'manual': (
      app:
          (_) async => _app(
            const AddPositionScreen(),
            overrides: [quoteRepositoryProvider.overrideWithValue(_Quotes())],
          ),
      script: (r) async {
        final fields = find.byType(TextFormField);
        await r.hold(.35);
        await r.type(fields.at(0), 'NVDA', each: .09);
        await r.tester.testTextInput.receiveAction(TextInputAction.next);
        await r.hold(.75);
        await r.type(fields.at(2), '10', each: .15);
        await r.hold(2.2);
      },
    ),
  };

  for (final MapEntry(key: name, value: take) in takes.entries) {
    testWidgets(
      'rec_$name',
      (tester) async {
        await tester.runAsync(_loadAssets);
        await tester.runAsync(_Brands.load);
        tester.view.physicalSize = _size * _dpr;
        tester.view.devicePixelRatio = _dpr;
        const padding = FakeViewPadding(top: 47 * _dpr, bottom: 34 * _dpr);
        tester.view.padding = padding;
        tester.view.viewPadding = padding;
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

        final r = _Recorder(tester, name);
        await tester.pumpWidget(r.wrap(await take.app(tester)));
        // Fuentes y datos: la pantalla ya cargada (el semanal no espera, para
        // que se vea su entrada).
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)),
          );
          await tester.pump(
            Duration(milliseconds: name == 'semanal' ? 1 : 1000),
          );
        }
        await r.start();
        await take.script(r);
        await r.stop();
        // Deja vencer los timers de la app antes de desmontar.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      },
      skip: !_enabled,
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }
}
