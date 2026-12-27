// Grabaciones de la app real para los videos de marketing
// (tools/marketing/hyperframes): monta las pantallas de verdad, las maneja con
// toques y scroll, y guarda cada cuadro a 60 fps en un .mp4 (con ffmpeg).
// Pantallas, textos y animaciones son los de la app; lo único de ejemplo son
// los datos (cartera, precios y noticias inventados, con nombres que no son de
// ninguna empresa). No corre en la suite normal:
//
//   RUN_RECORDINGS=1 RECORDINGS_OUT=build/recordings \
//     flutter test test/screenshots/marketing_recordings_test.dart
//   (una toma: --name 'rec_metas'; todas en paralelo:
//    tools/marketing/hyperframes/serie-funciones/grabar.sh)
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
import 'package:portfolio_assistant/features/notifications/view/create_price_alert_sheet.dart';
import 'package:portfolio_assistant/features/notifications/view/price_alerts_screen.dart';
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

final _out = Platform.environment['RECORDINGS_OUT'] ?? 'build/recordings';
final _enabled = Platform.environment['RUN_RECORDINGS'] == '1';

const _size = Size(402, 874);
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
        ...'-vf crop=1004:2184:0:0 -c:v libx264 -crf 12 -preset fast'.split(' '),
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
    await g.up(
      timeStamp: Duration(microseconds: (n + 1) * 1000000 ~/ _fps),
    );
    for (var i = 6; i >= 0; i--) {
      _touch.value = i == 0 ? null : (from + Offset(0, y), i / 7);
      await frame();
    }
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
        ..drawCircle(at, r, Paint()..color = Color.fromRGBO(47, 52, 55, .22 * k))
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
  final es =
      jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
          as Map<String, dynamic>;
  // Dos textos de "Traé tu cartera" traen un ejemplo con activos reales; en
  // un anuncio va el mismo ejemplo con los inventados.
  for (final key in const [
    'statement_import_way_write_body',
    'statement_import_note_hint',
  ]) {
    es[key] = (es[key] as String)
        .replaceAll('VOO', 'MUNDO')
        .replaceAll('QQQ', 'TECNO')
        .replaceAll('NVDA', 'CHIPS');
  }
  Localization.load(const Locale('es', 'ES'), translations: Translations(es));
  await initializeDateFormatting('es_ES');
  await initializeDateFormatting('es_419');
  Intl.defaultLocale = 'es_419'; // como MyApp en español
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
        CompanyBrandLoader(_NoBrands()),
      ),
      ...PaywallHarness(tier: SubscriptionTier.gold).overrides,
      ...overrides,
    ],
    child: MaterialApp.router(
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
  _pos('MUNDO', 3000, 1.09, 30),
  _pos('SOFT', 1800, 1.12, 12),
  _pos('BONOS', 1500, 1.02, 15),
  _pos('CAFE', 1300, .97, 26),
  _pos('CHIPS', 1200, 1.11, 10),
  _pos('TECNO', 1200, 1.06, 8),
];

/// Un mes de historia tranquila que termina en [value].
List<PortfolioHistoryPoint> _month(double value) => [
  for (var i = 0; i <= 30; i++)
    PortfolioHistoryPoint(
      date: DateTime(2026, 11, 24).add(Duration(days: i)),
      totalValue:
          value *
          (1 -
              .014 * (30 - i) / 30 +
              (i == 30 ? 0 : .0035 * math.sin(i * .55) + .0015 * math.sin(i))),
      totalCostBasis: value * .94,
    ),
];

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
              HomeAppBar(firstName: 'Sofi', now: now),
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
    ('MUNDO', .2),
    ('SOFT', .9),
    ('BONOS', .1),
    ('CAFE', -.8),
    ('CHIPS', 2.1),
    ('TECNO', .6),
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
      'CHIPS',
      'Una empresa de chips presentó un producto nuevo',
    ),
    _article(
      'h2',
      'SOFT',
      'La empresa de software publicó sus resultados del trimestre',
    ),
    _article('h3', 'MUNDO', 'Qué cambió en el índice que sigue el fondo'),
  ],
  'topics': <Object?>[],
  'videos': <Object?>[],
  'sources': <String, Object?>{},
};

class _Store extends FakeDailyBriefStore {
  _Store()
    : super(
        claims: const [BriefClaimGranted(courtesy: false, attempt: 1)],
        bundleBody: _bundle,
      );
}

class _Explain extends NewsExplainClient {
  @override
  Future<NewsExplanation?> explain(NewsExplainRequest request) async =>
      NewsExplanation(
        summary:
            request.title.contains('índice')
                ? 'La nota cuenta que entraron y salieron empresas del '
                    'índice que sigue el fondo. El fondo se ajusta solo: no '
                    'tenés que hacer nada para que lo refleje.'
                : 'La nota cuenta que la empresa publicó cuánto vendió y ganó '
                    'en el trimestre. Esos días el precio puede moverse, '
                    'porque cambia lo que el mercado espera.',
      );
}

/// Fotos de ejemplo: un degradé con un ícono (nunca fotos de notas reales).
Future<Uint8List> _photo(int seed) async {
  final (colors, icon) =
      [
        (const [Color(0xFF3F6472), Color(0xFF8FB0B8)], Icons.memory_rounded),
        (const [Color(0xFF6B4E71), Color(0xFFC9A6B8)], Icons.code_rounded),
        (const [Color(0xFF3F5E47), Color(0xFFA9C2A6)], Icons.public_rounded),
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
    label: label,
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
    lastPrice: 112.4,
  );

  @override
  Future<List<PriceAlert>> list() async => [
    PriceAlert(
      id: 'a',
      symbol: 'CAFE',
      condition: PriceAlertCondition.below,
      target: 47,
      status: PriceAlertStatus.active,
      createdAt: DateTime(2026, 11, 20),
      lastPrice: 50,
    ),
  ];

  @override
  Future<PriceAlert> create(PriceAlertDraft draft) async => _of(draft);
}

class _Plan implements AllocationRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<AllocationPlan?> load() async => const AllocationPlan(
    targets: {'ACCIONES': 40, 'BONOS': 30, 'MUNDO': 20, 'EFECTIVO': 10},
  );
}

class _NoBrands implements CompanyBrandRepository {
  @override
  Future<CompanyBrand?> getBrand(String ticker) async => null;
}

class _Quotes extends FakeQuotes {
  _Quotes() : super(_briefCandles);
  @override
  Future<Either<HttpError, double>> getCurrentPrice(String ticker) async =>
      const Right(112.4);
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
        'ticker': 'CHIPS',
        'move_pct': 5.0,
        'contribution_pp': .6,
        'bought_this_week': false,
        'role': 'addedMost',
        'why': 'Subió en la semana en que presentó un producto nuevo.',
        'source': source('CHIPS', 'Presentó un producto nuevo'),
      },
      {
        'ticker': 'CAFE',
        'move_pct': -1.8,
        'contribution_pp': -.2,
        'bought_this_week': false,
        'role': 'subtractedMost',
        'why': 'No encontramos una noticia que lo explique.',
        'source': null,
      },
    ],
    'news': [
      {
        'ticker': 'SOFT',
        'title': 'La empresa de software publicó sus resultados',
        'source': 'Diario de ejemplo',
        'url': 'https://example.com/n',
        'date': '2026-12-16',
      },
    ],
    'investors': <Object?>[],
    'upcoming_earnings': [
      {
        'ticker': 'SOFT',
        'date': '2026-12-22',
        'timing': 'Después del cierre',
        'eps': 1.1,
      },
    ],
    'reading':
        'Tu cartera subió parecido al mercado. Lo que más sumó fue CHIPS.',
    'learn': {
      'concept': 'Qué es un reporte de resultados',
      'text':
          'Cada trimestre las empresas cuentan cuánto vendieron y ganaron. '
          'El precio puede moverse ese día.',
    },
  })!;
}

PortfolioDiagnosis _diagnosis() => PortfolioDiagnosisBuilder.build(
  DiagnosisInputs(
    valuations: _positions,
    sectorByTicker: const {
      'SOFT': 'Tecnología',
      'CHIPS': 'Tecnología',
      'CAFE': 'Consumo defensivo',
    },
    funds: const {
      'MUNDO': FundLook(
        holdings: {'CHIPS': 10},
        sectors: {'Tecnología': 33.33, 'Finanzas': 18, 'Salud': 14},
        expenseRatioPct: .07,
        stockPct: 100,
      ),
      'TECNO': FundLook(
        holdings: {'CHIPS': 25},
        sectors: {'Tecnología': 100},
        expenseRatioPct: .2,
        stockPct: 100,
      ),
      'BONOS': FundLook(expenseRatioPct: .03, stockPct: 0),
    },
    now: DateTime(2026, 12, 2),
  ),
);

/// Lo que Porty te marca al pie de "Hoy en tu cartera".
const _marks = [
  PortyInsight(
    kind: PortyInsightKind.allocationDrift,
    subject: 'plan',
    tone: PortyInsightTone.attention,
    score: 84,
    ticker: 'ACCIONES',
    numbers: {'current': 52, 'target': 40},
  ),
  PortyInsight(
    kind: PortyInsightKind.goalAlmost,
    subject: 'g',
    tone: PortyInsightTone.good,
    score: 70,
    goalLabel: 'Notebook',
    numbers: {'pct': 93, 'left': 84},
  ),
  PortyInsight(
    kind: PortyInsightKind.alertNear,
    subject: 'a1',
    tone: PortyInsightTone.neutral,
    score: 60,
    ticker: 'CHIPS',
    numbers: {'price': 118.9, 'target': 120, 'distance': .9},
  ),
];

// ------------------------------------------------------------- traer la cartera

const _note = '10 MUNDO, 2000 dólares en TECNO y 5 de CHIPS';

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
        {'ticker': 'MUNDO', 'quantity': 10},
        {'ticker': 'TECNO', 'quantity': 0, 'amount': 2000},
        {'ticker': 'CHIPS', 'quantity': 5},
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
        _row('MUNDO', 'Fondo mundial', 30, 91.74),
        _row('SOFT', 'Empresa de software', 12, 133.93),
        _row('BONOS', 'Fondo de bonos', 15, 98.04),
        _row('CAFE', 'Empresa de café', 26, 51.55),
        _row('CHIPS', 'Empresa de chips', 10, 108.11),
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
      PickedStatement(name: file, bytes: Uint8List(1));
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

  Future<List<Override>> briefOverrides(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = _Store();
    final controller = DailyBriefController(
      store: store,
      numbers: DailyBriefNumbersLoader(quotes: _Quotes()),
      writer: FakeDailyBriefWriter(
        writing: const DailyBriefWriting(
          prose: DailyBriefProse(
            why: [
              BriefLine(
                ticker: 'CHIPS',
                text: 'Subió el día que presentó un producto nuevo.',
                newsId: 'h1',
              ),
              BriefLine(
                ticker: 'SOFT',
                text: 'Publicó sus resultados del trimestre.',
                newsId: 'h2',
              ),
            ],
          ),
          rounds: 1,
        ),
      ),
      userId: () => 'u',
      clock: briefNow,
      language: () => 'es',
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
      newsHoldingDayMovesProvider.overrideWithValue(const {'CHIPS': 2.1}),
      newsPreferencesStoreProvider.overrideWithValue(FakeNewsPreferencesStore()),
      portyUnreadMessagesProvider.overrideWithValue(const []),
      portyTodayInsightsProvider.overrideWithValue(_marks),
    ];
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
        final photos = [
          for (var i = 0; i < 3; i++) (await t.runAsync(() => _photo(i)))!,
        ];
        NewsPhoto.debugProvider =
            (url) => MemoryImage(
              photos[url.contains('h2')
                  ? 1
                  : url.contains('h3')
                  ? 2
                  : 0],
            );
        addTearDown(() => NewsPhoto.debugProvider = null);
        return _app(
          Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            bottomNavigationBar: AppBottomNavBar(
              current: AppNavDestination.news,
              showNews: true,
              onSelect: (_) {},
            ),
            body: const NewsFeedScreen(),
          ),
          overrides: await briefOverrides(t),
        );
      },
      script: (r) async {
        const from = Offset(300, 640);
        await r.hold(1.2);
        await r.swipe(from, -330, .28);
        await r.hold(2.3);
        await r.swipe(from, -330, .28);
        await r.hold(2.4);
      },
    ),
    'metas': (
      app: (_) async {
        final now = DateTime.now();
        final goals = _Goals([
          _goal('v', 'Viaje', 3000, months: 12, ago: 6, saved: 1500),
          _goal('n', 'Notebook', 1200, months: 10, ago: 9, saved: 1116),
          _goal('e', 'Fondo de emergencia', 5000, months: 24, ago: 5, saved: 1150),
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
          ],
          routes: [GoalsRouter.getDetailRoute()],
        );
      },
      script: (r) async {
        await r.hold(1.7);
        await r.tap(find.text('Viaje'));
        // Sin scroll: más abajo el plan nombra ETFs reales, y en un anuncio
        // no se muestran como sugerencia.
        await r.hold(3.6);
      },
    ),
    'alertas': (
      app:
          (_) async => _app(
            const PriceAlertsScreen(),
            overrides: [
              priceAlertsRepositoryProvider.overrideWithValue(_Alerts()),
            ],
          ),
      script: (r) async {
        final screen = find.byType(PriceAlertsScreen);
        await r.hold(.4);
        // La app llega acá desde el buscador o desde la posición.
        final sheet = CreatePriceAlertSheet.show(
          r.tester.element(screen),
          (r.tester.state(screen) as ConsumerState).ref,
          symbol: 'CHIPS',
          currentPrice: 112.4,
        );
        await r.hold(1);
        final input = find.byKey(const Key('price_alert_input'));
        await r.tap(input);
        await r.tester.enterText(input, '');
        await r.hold(.25);
        await r.type(input, '120');
        await r.hold(.7);
        await r.tap(find.text('Crear alerta'));
        await sheet;
        await r.hold(2.4);
      },
    ),
    'plan': (
      app:
          (_) async => _app(
            const AllocationScreen(),
            overrides: [
              allocationRepositoryProvider.overrideWithValue(_Plan()),
              goalHoldingsProvider.overrideWithValue(const {
                'ACCIONES': 520.0,
                'BONOS': 250.0,
                'MUNDO': 150.0,
                'EFECTIVO': 80.0,
              }),
            ],
          ),
      script: (r) async {
        await r.hold(2);
        await r.tap(find.text('Calcular dónde ponerla'));
        await r.hold(.6);
        await r.type(find.byType(TextField), '300');
        await r.hold(3);
      },
    ),
    'semanal': (
      app:
          (_) async => weekly.reportApp(
            weekly.FixedWeeklyReportController(weekly.ready(_report())),
            openScreen: true,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: const [Locale('es', 'ES')],
            locale: const Locale('es', 'ES'),
            holdings: const {'CHIPS': 1200, 'CAFE': 1300, 'SOFT': 1800},
            extraOverrides: [
              companyBrandLoaderProvider.overrideWithValue(
                CompanyBrandLoader(_NoBrands()),
              ),
            ],
          ),
      script: (r) async {
        const from = Offset(300, 660);
        await r.hold(2);
        await r.swipe(from, -290, .7);
        await r.hold(1.1);
        await r.swipe(from, -290, .7);
        await r.hold(2.2);
      },
    ),
    'brief': (
      app:
          (t) async => _app(
            _Home(now: DateTime(2026, 12, 2, 8, 5)),
            overrides: await briefOverrides(t),
          ),
      script: (r) async {
        await r.hold(1.3);
        await r.tap(find.byType(DailyBriefTodayCard));
        await r.hold(3.8);
      },
    ),
    'proactivo': (
      app:
          (t) async => _app(
            _Home(now: DateTime(2026, 12, 2, 18, 30), marks: _marks.length),
            overrides: await briefOverrides(t),
          ),
      script: (r) async {
        await r.hold(1.2);
        await r.tap(find.byType(DailyBriefTodayCard));
        await r.hold(3.8);
      },
    ),
    // Traer la cartera: las seis maneras.
    'etoro': (
      app: (_) async => _brokers(),
      script: (r) async {
        await r.hold(.5);
        await r.tap(find.text('eToro').last);
        await r.hold(.75);
        await r.tap(find.text('Conectar eToro'));
        await r.hold(2.6);
      },
    ),
    'otrobroker': (
      app: (_) async => _brokers(),
      script: (r) async {
        await r.hold(.55);
        await r.tap(find.text('Otro bróker'));
        await r.hold(2.4);
      },
    ),
    'captura': (
      app: (_) async => _import('captura.png'),
      script: (r) async {
        await r.hold(.6);
        await r.tap(find.text('Una captura de pantalla'));
        await r.hold(3.4);
      },
    ),
    'archivo': (
      app: (_) async => _import('posiciones.csv'),
      script: (r) async {
        await r.hold(.5);
        await r.tap(find.text('Un archivo de tu bróker'));
        await r.hold(1.75);
        await r.tap(find.text('Importar 5 posiciones'));
        await r.hold(2.2);
      },
    ),
    'voz': (
      app: (_) async => _import(''),
      script: (r) async {
        await r.hold(.3);
        await r.tap(find.text('Escribilo o decilo'));
        await r.hold(.5);
        await r.tap(find.byType(AssistantMicButton));
        await r.hold(1.75);
        await r.tap(find.text('Que lo lea Porty'));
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
        await r.type(fields.at(0), 'CHIPS', each: .09);
        await r.tester.testTextInput.receiveAction(TextInputAction.next);
        await r.hold(.75);
        await r.type(fields.at(2), '10', each: .15);
        await r.hold(2.2);
      },
    ),
  };

  for (final MapEntry(key: name, value: take) in takes.entries) {
    testWidgets('rec_$name', (tester) async {
      await tester.runAsync(_loadAssets);
      tester.view.physicalSize = _size * _dpr;
      tester.view.devicePixelRatio = _dpr;
      const padding = FakeViewPadding(top: 47 * _dpr, bottom: 34 * _dpr);
      tester.view.padding = padding;
      tester.view.viewPadding = padding;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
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
    }, skip: !_enabled, timeout: const Timeout(Duration(minutes: 10)));
  }
}
