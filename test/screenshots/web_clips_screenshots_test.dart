// La app real, en movimiento, para la web (porty-web): los clips del
// recorrido y las tarjetas del chat, en español y en inglés, con una sola
// cartera de demo (la de Martín, $12,480). Pantallas, animaciones y turnos del
// chat de verdad; lo único falso es el modelo y los datos. No corre en la
// suite normal. Necesita ffmpeg:
//
//   RUN_SCREENSHOTS=1 WEB_LANG=es SCREENSHOTS_OUT=/tmp/web \
//     flutter test test/screenshots/web_clips_screenshots_test.dart
//
// Deja <out>/<lang>/<clip>.mkv (804 × 1608, 30 fps) y <out>/<lang>/<card>.png.
// WEB_LOGOS=<carpeta con TICKER.png> pinta los logos de las empresas (como
// Finnhub en la app; los ETF quedan con iniciales, igual que en la app).
// WEB_PHOTOS=<carpeta con NVDA.png, AAPL.png> son las fotos de las notas.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/domain/entities/closed_position.dart';
import 'package:portfolio_assistant/domain/entities/company_brand.dart';
import 'package:portfolio_assistant/domain/entities/earnings_calendar_entry.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/entities/subscription_status.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/repositories/closed_position_repository.dart';
import 'package:portfolio_assistant/domain/repositories/company_brand_repository.dart';
import 'package:portfolio_assistant/domain/repositories/investor_profile_repository.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/repositories/subscription_repository.dart';
import 'package:portfolio_assistant/domain/subscription/ai_usage_tracker.dart';
import 'package:portfolio_assistant/domain/use_cases/delete_positions_by_ticker_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_benchmark_comparison_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_closed_positions_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_portfolio_history_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_portfolio_summary_use_case.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/assistant/catalog/assistant_catalog.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_evidence_scope.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_tokens.dart';
import 'package:portfolio_assistant/features/assistant/catalog/widgets/qa_card_shell.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/yahoo_company_profile_client.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/savings_plan_calculator.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_deps.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_openai_service.dart';
import 'package:portfolio_assistant/features/assistant/services/company_brand_loader.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/services/price_chart_data_loader.dart';
import 'package:portfolio_assistant/features/assistant/view/assistant_screen.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_composer_field.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_data_card.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_numbers_loader.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_writer.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_today_card.dart';
import 'package:portfolio_assistant/features/display_currency/providers/display_currency_provider.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/ai_proxy_client.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/goals/data/goals_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/goals/view/goals_screen.dart';
import 'package:portfolio_assistant/features/investor_profile/providers/investor_profile_provider.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_holdings_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_feed_screen.dart';
import 'package:portfolio_assistant/features/news_preferences/data/news_preferences_repository.dart';
import 'package:portfolio_assistant/features/notifications/data/price_alerts_repository.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/providers/portfolio_diagnosis_provider.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/view/portfolio_diagnosis_screen.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insight.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_messages_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/view/porty_inbox_section.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/revenue_cat_provider.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/services/revenue_cat_service.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/flows/home/models/chart_time_range.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/home_app_bar.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/home_section_tabs.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/portfolio_hero_section.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/positions_section.dart';
import 'package:portfolio_assistant/presentation/flows/home/utils/home_chart_utils.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_background_gradient.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_bottom_nav_bar.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/news_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/assistant/fakes/assistant_fakes.dart';
import '../features/daily_brief/fakes/daily_brief_fakes.dart'
    hide lots, candles, history;
import '../features/news_preferences/fakes/news_preferences_fakes.dart';
import '../features/subscription/paywall_test_harness.dart';
import '../helpers/ai_consent_override.dart';
import '../helpers/genui_test_helpers.dart';

final _out = Platform.environment['SCREENSHOTS_OUT'] ?? 'build/screenshots';
final _enabled = Platform.environment['RUN_SCREENSHOTS'] == '1';
final _en = Platform.environment['WEB_LANG'] == 'en';
final _dir = '$_out/${_en ? 'en' : 'es'}${_device == null ? '' : '-$_device'}';
final _logos = Platform.environment['WEB_LOGOS'];
final _photos = Platform.environment['WEB_PHOTOS'];

/// El texto del idioma que se está grabando.
String _t(String es, String en) => _en ? en : es;

/// `WEB_HERO=light|dark`: en vez de grabar, saca la foto de la portada de la web
/// (`hero_<tema>_*.png`) en ese tema.
final _hero = Platform.environment['WEB_HERO'];

/// `WEB_THEME=dark`: graba los clips con la app en oscuro (la web muestra unos u
/// otros según el tema del sistema).
final _dark = (_hero ?? Platform.environment['WEB_THEME']) == 'dark';

/// `STORE_DEVICE=iphone|ipad`: en vez de grabar, saca las fotos de las mismas
/// escenas (`foto_*.png`) en los tamaños de App Store.
final _device = Platform.environment['STORE_DEVICE'];

// Sin dispositivo, un teléfono 1:2: la proporción de los clips de la web.
final (Size, double, double) _screen = switch (_device) {
  'iphone' => (const Size(440, 956), 3.0, 40.0),
  // Un iPad de 10,5": 3:4 como el de 13", pero el texto se lee en la lámina.
  'ipad' => (const Size(834, 1112), 2.0, 24.0),
  _ => (const Size(402, 804), 2.0, 10.0),
};
final _size = _screen.$1;
final _dpr = _screen.$2;
final _top = _screen.$3;
final _now = DateTime(2026, 11, 26, 9);

/// Recorta la línea de la fecha del encabezado de Inicio.
class _WithoutDate extends CustomClipper<Path> {
  const _WithoutDate();

  @override
  Path getClip(Size size) =>
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRect(const Rect.fromLTRB(0, 0, 300, 28));

  @override
  bool shouldReclip(_WithoutDate oldClipper) => false;
}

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
      jsonDecode(
            File(
              'assets/translations/${_en ? 'en-US' : 'es-ES'}.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  Localization.load(
    Locale(_en ? 'en' : 'es', _en ? 'US' : 'ES'),
    translations: Translations(es),
  );
  // Igual que `MyApp.build`.
  Intl.defaultLocale = _en ? 'en_US' : 'es_419';
  AppLanguage.set(_en ? 'en' : 'es');
  await initializeDateFormatting();
}

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = _size * _dpr;
  tester.view.devicePixelRatio = _dpr;
  tester.view.padding = FakeViewPadding(top: _top * _dpr);
  tester.view.viewPadding = FakeViewPadding(top: _top * _dpr);
  tester.platformDispatcher.platformBrightnessTestValue =
      _dark ? Brightness.dark : Brightness.light;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

/// La app como en el teléfono: tema claro real, español y el halo de fondo
/// que el shell pinta detrás de todas las pantallas.
Widget _app({required Widget home, ProviderContainer? container}) {
  final themes = ProviderContainer();
  final theme = themes.read(
    _dark ? themeDataDarkProvider : themeDataLightProvider,
  );
  themes.dispose();
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: [Locale(_en ? 'en' : 'es', _en ? 'US' : 'ES')],
    locale: Locale(_en ? 'en' : 'es', _en ? 'US' : 'ES'),
    builder:
        (context, child) => Stack(
          children: [
            const Positioned.fill(child: AppBackgroundGradient()),
            child!,
          ],
        ),
    home: home,
  );
  return container == null
      ? ProviderScope(
        overrides: [
          companyBrandLoaderProvider.overrideWithValue(
            CompanyBrandLoader(_Brands()),
          ),
        ],
        child: app,
      )
      : UncontrolledProviderScope(container: container, child: app);
}

Future<void> _settle(WidgetTester tester, {int rounds = 30}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() async {});
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundary,
  String id,
) async {
  final render =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image =
      (await tester.runAsync(() => render.toImage(pixelRatio: _dpr)))!;
  final bytes =
      (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.png),
      ))!;
  File('$_dir/$id.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes.buffer.asUint8List());
}

// ------------------------------------------------------------ cartera demo

/// [value] es el valor de la posición; [qty] acciones a value / qty cada una.
PositionValuation _pos(
  String ticker,
  double value, {
  double gain = 1,
  double qty = 1,
}) => PortfolioCalculator.valuate(
  position: Position(
    id: ticker,
    ticker: ticker,
    quantity: qty,
    purchasePrice: value / gain / qty,
    purchaseDate: DateTime(2025, 2, 3),
  ),
  currentPrice: value / qty,
);

/// Cartera de demo (inicio y chat): $12,480 en total.
final _homePositions = [
  _pos('VOO', 4680, gain: 1.18, qty: 8),
  _pos('NVDA', 3150, gain: 1.42, qty: 18),
  _pos('AAPL', 2050, gain: 1.09, qty: 8),
  _pos('MSFT', 1600, gain: 0.97, qty: 3),
  _pos('KO', 1000, gain: 1.05, qty: 14),
];

PortfolioSummary _summary(List<PositionValuation> valuations) {
  final value = valuations.fold(0.0, (s, v) => s + v.marketValue);
  final cost = valuations.fold(
    0.0,
    (s, v) => s + v.position.purchasePrice * v.position.quantity,
  );
  return PortfolioSummary(
    totalValue: value,
    totalCostBasis: cost,
    totalPnlAbsolute: value - cost,
    totalPnlPercent: (value - cost) / cost * 100,
    valuations: valuations,
  );
}

/// Los días de bolsa del 26/10 al 25/11/2026 (la demo es el 26, temprano).
final _tradingDays = [
  for (var i = 0; i <= 30; i++)
    if (DateTime(2026, 10, 26 + i).weekday <= DateTime.friday)
      DateTime(2026, 10, 26 + i),
];

/// Cierres de esos días: un paseo al azar con un factor común de mercado y la
/// volatilidad de cada una, atado al precio de hoy. Todos los gráficos de la
/// demo (total, precio, comparación, mini gráficos) salen de acá.
const _closes = <String, List<double>>{
  'VOO': [
    578.64,
    576.05,
    570.65,
    566.66,
    566.3,
    557.22,
    564.72,
    564.43,
    566.54,
    566.54,
    569.45,
    568.34,
    571.0,
    573.64,
    575.81,
    574.27,
    578.76,
    579.36,
    580.87,
    582.39,
    586.92,
    582.6,
    585.0,
  ],
  'NVDA': [
    169.57,
    170.65,
    168.75,
    164.76,
    167.45,
    164.97,
    168.93,
    166.71,
    166.87,
    165.45,
    170.5,
    167.94,
    170.76,
    167.0,
    168.45,
    170.47,
    172.37,
    168.86,
    168.78,
    170.37,
    171.99,
    169.2,
    175.0,
  ],
  'AAPL': [
    261.48,
    259.63,
    256.48,
    251.93,
    251.73,
    249.06,
    252.94,
    250.18,
    250.32,
    252.82,
    250.82,
    250.84,
    250.23,
    252.5,
    252.97,
    254.04,
    257.2,
    256.63,
    257.59,
    257.03,
    260.16,
    257.5,
    256.25,
  ],
  'MSFT': [
    525.97,
    520.16,
    514.6,
    517.62,
    520.62,
    514.54,
    518.94,
    513.33,
    516.92,
    518.47,
    515.81,
    515.39,
    522.46,
    525.77,
    528.01,
    529.11,
    535.13,
    539.3,
    539.33,
    541.73,
    540.08,
    531.5,
    533.33,
  ],
  'KO': [
    71.0,
    70.95,
    70.75,
    70.41,
    70.05,
    70.25,
    70.52,
    70.06,
    69.45,
    69.94,
    69.87,
    69.13,
    68.78,
    69.01,
    69.54,
    70.15,
    70.56,
    70.5,
    70.39,
    70.64,
    71.24,
    71.2,
    71.43,
  ],
};

/// El total de la cartera en esos días: la suma de las cinco posiciones.
List<PortfolioHistoryPoint> _monthHistory(double cost) => [
  for (final (i, day) in _tradingDays.indexed)
    PortfolioHistoryPoint(
      date: day,
      totalValue: _homePositions.fold(
        0,
        (s, v) => s + v.position.quantity * _closes[v.position.ticker]![i],
      ),
      totalCostBasis: cost,
    ),
];

// ----------------------------------------------------------- diagnóstico

List<PriceCandle> _sp(double start, double end) {
  final from = DateTime(2025, 1, 1);
  final days = _now.difference(from).inDays;
  return [
    for (var i = 0; i <= days; i++)
      PriceCandle(
        date: from.add(Duration(days: i)),
        close: start + (end - start) * i / days,
      ),
  ];
}

// ------------------------------------------------------------------ chat

String _textOf(Map m) {
  final content = m['content'];
  if (content is String) return content;
  return (content as List).map((c) => (c as Map)['text'] ?? '').join();
}

String _surfaceIdOf(Map<String, dynamic> body) {
  final messages = (body['messages'] as List).cast<Map>();
  final lastUser = messages.lastWhere((m) => m['role'] == 'user');
  return RegExp(
    r'SURFACE_ID[^:]*: (\S+)',
  ).firstMatch(_textOf(lastUser))!.group(1)!;
}

/// Una pregunta a Porty: las tools que llamaría el modelo (corren de verdad)
/// y la respuesta. En [cards], "{{clave}}" se reemplaza por ese campo del
/// resultado de la última tool que lo trae (proposal_id, plan_id…).
class _Chat {
  const _Chat(
    this.id,
    this.question,
    this.text,
    this.cards, {
    this.calls = const [],
  });

  final String id;
  final String question;
  final List<(String, Map<String, Object?>)> calls;

  /// Sin cifras: las muestran las cards, y el chequeo de la app borra las
  /// que no salen de los datos del turno.
  final String text;
  final List<Map<String, Object?>> cards;
}

/// Un turno del chat. Los textos no llevan cifras: las ponen las tarjetas.
final _chats = <String, _Chat>{
  for (final c in [
    _Chat(
      'avisos',
      _t('Avisame si NVDA baja de 150', 'Let me know if NVDA drops below 150'),
      _t(
        'Dale, te aviso apenas NVDA cruce ese precio. Confirmá la alerta.',
        "Sure, I'll let you know as soon as NVDA crosses that price. Just "
            'confirm the alert.',
      ),
      const [
        {'component': 'QaActionProposal', 'proposalId': '{{proposal_id}}'},
      ],
      calls: const [
        (
          'propose_price_alert',
          {'ticker': 'NVDA', 'condition': 'below', 'target': 150},
        ),
      ],
    ),
    _Chat(
      'fondos',
      _t('¿Qué tengo adentro de mis fondos?', "What's inside my funds?"),
      _t(
        'Miré las empresas más grandes de tu fondo y las sumé a lo que tenés '
            'directo.',
        'I looked at the largest companies in your fund and added them to '
            'what you own directly.',
      ),
      const [],
      calls: const [('get_portfolio_xray', {})],
    ),
    _Chat(
      'metas',
      _t(
        'Quiero juntar 4.000 dólares para viajar a Japón',
        'I want to save 4,000 dollars for a trip to Japan',
      ),
      _t(
        'Te armé un plan para llegar a tiempo. Si te parece bien, lo guardo '
            'en tus metas.',
        "Here's a plan to get there on time. If it looks good, I'll save it "
            'to your goals.',
      ),
      const [
        {'component': 'QaSavingsPlan', 'planId': '{{plan_id}}'},
      ],
      calls: [
        (
          'get_goal_projection',
          {
            'target_amount': 4000,
            'target_date': _t('2027-12-30', '2027-12-30'),
            'goal_label': _t('Viaje a Japón', 'Trip to Japan'),
            'goal_type': 'purchase',
          },
        ),
      ],
    ),
    _Chat(
      'noticia',
      // La que manda la pantalla Noticias con "¿Cómo me afecta?".
      _t(
        '¿Cómo me afecta esta noticia de MSFT: $_msftTitle?',
        'How does this MSFT news affect me: $_msftTitle?',
      ),
      _t(
        'A MSFT la tenés por dos lados: directa y adentro de VOO. Es una '
            'inversión a varios años, así que en tu cartera lo que se nota '
            'ahora es cómo reacciona la acción.',
        'You own MSFT in two ways: directly and inside VOO. It is an '
            'investment over several years, so what you notice in your '
            'portfolio right now is how the stock reacts.',
      ),
      const [
        {'component': 'QaPriceChart', 'ticker': 'MSFT', 'initialRange': '1M'},
      ],
      calls: const [
        (
          'get_quote',
          {
            'tickers': ['MSFT'],
          },
        ),
      ],
    ),
    _Chat(
      'hoy',
      _t('¿Por qué subí hoy?', 'Why am I up today?'),
      _t(
        'Sobre todo por NVDA, que subió el día que presentó resultados. El '
            'resto de tu cartera casi no se movió.',
        'Mostly because of NVDA, which rose the day it reported earnings. The '
            'rest of your portfolio barely moved.',
      ),
      [
        {
          'component': 'QaTopMovers',
          'periodLabel': _t('hoy', 'today'),
          'best': const {'ticker': 'NVDA', 'changePct': 3.4},
          'worst': const {'ticker': 'AAPL', 'changePct': -0.5},
        },
      ],
    ),
    _Chat(
      'concentrado',
      _t('¿Estoy muy concentrado?', 'Am I too concentrated?'),
      _t(
        'Entre VOO y NVDA tenés más de la mitad de tu cartera. VOO ya está '
            'repartido en muchas empresas, así que el peso fuerte es NVDA.',
        'VOO and NVDA add up to more than half of your portfolio. VOO is '
            'already spread across many companies, so the heavy one is NVDA.',
      ),
      const [_concentration],
    ),
    _Chat(
      'comparar',
      _t('Comparame NVDA con el S&P 500', 'Compare NVDA with the S&P 500'),
      _t(
        'En el último mes a NVDA le fue mejor que a VOO, el fondo que sigue '
            'al S&P 500, con más subas y bajas en el camino.',
        'Over the last month NVDA did better than VOO, the fund that tracks '
            'the S&P 500, with more ups and downs along the way.',
      ),
      const [
        {
          'component': 'QaCompareChart',
          'tickers': ['NVDA', 'VOO'],
          'initialRange': '1M',
        },
      ],
      calls: const [
        (
          'get_quote',
          {
            'tickers': ['NVDA', 'VOO'],
          },
        ),
      ],
    ),
    _Chat(
      'dividendos',
      _t('¿Cuánto me dan en dividendos?', 'How much do I get in dividends?'),
      _t(
        'Lo estimé con lo que pagó cada una en los últimos 12 meses. Los '
            'dividendos pueden cambiar.',
        'I estimated it from what each one paid over the last 12 months. '
            'Dividends can change.',
      ),
      const [],
      calls: const [('get_dividend_estimate', {})],
    ),
  ])
    c.id: c,
};

const _concentration = <String, Object?>{
  'component': 'QaConcentrationBar',
  'items': [
    {'ticker': 'VOO', 'weightPct': 37.5, 'isHighlighted': false},
    {'ticker': 'NVDA', 'weightPct': 25.2, 'isHighlighted': true},
    {'ticker': 'AAPL', 'weightPct': 16.4, 'isHighlighted': false},
    {'ticker': 'MSFT', 'weightPct': 12.8, 'isHighlighted': false},
    {'ticker': 'KO', 'weightPct': 8.0, 'isHighlighted': false},
  ],
};

final _msftTitle = _t(
  'Microsoft va a construir más centros de datos',
  'Microsoft will build more data centers',
);

final _nvdaTitle = _t(
  'Nvidia presentó sus resultados del trimestre',
  'Nvidia reports its quarterly results',
);

/// Lo que vio el modelo de las tools del turno, para llenar "{{clave}}".
Map<String, Object?> _toolResults(Map<String, dynamic> body) {
  final out = <String, Object?>{};
  for (final m in (body['messages'] as List).cast<Map>()) {
    if (m['role'] != 'tool') continue;
    final decoded = jsonDecode(_textOf(m));
    if (decoded is Map) out.addAll(decoded.cast<String, Object?>());
  }
  return out;
}

Map<String, Object?> Function(Map<String, dynamic>) _answerStep(_Chat chat) => (
  body,
) {
  final id = _surfaceIdOf(body);
  final results = _toolResults(body);
  Object? fill(Object? v) => switch (v) {
    String s when s.startsWith('{{') => results[s.substring(2, s.length - 2)],
    Map m => {for (final e in m.entries) e.key: fill(e.value)},
    List l => [for (final x in l) fill(x)],
    _ => v,
  };
  final cards = [
    for (final (i, c) in chat.cards.indexed)
      {...(fill(c)! as Map), 'id': 'c$i'},
  ];
  final update = jsonEncode({
    'version': 'v0.9',
    'updateComponents': {
      'surfaceId': id,
      'components': [
        {
          'id': 'root',
          'component': 'Column',
          'children': ['t', for (final c in cards) c['id']],
        },
        {'id': 't', 'component': 'QaAnswerText', 'text': chat.text},
        ...cards,
      ],
    },
  });
  return textReply(
    '{"version":"v0.9","createSurface":{"surfaceId":"$id",'
    '"catalogId":"https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"}}\n'
    '$update',
  );
};

const _profiles = {
  'NVDA': YahooCompanyProfile(sector: 'Technology'),
  'AAPL': YahooCompanyProfile(sector: 'Technology'),
  'MSFT': YahooCompanyProfile(sector: 'Technology'),
  'KO': YahooCompanyProfile(sector: 'Consumer Defensive'),
};

Map<String, dynamic> _stock(String name, double yearly) => {
  'quoteType': {'quoteType': 'EQUITY', 'longName': name},
  'summaryDetail': {
    'currency': 'USD',
    'trailingAnnualDividendRate': {'raw': yearly},
  },
};

/// El fondo y las acciones de la cartera de demo, como los manda Yahoo.
final _yahoo = <String, Map<String, dynamic>>{
  'NVDA': _stock('NVIDIA Corp', 0.04),
  'AAPL': _stock('Apple Inc', 1.03),
  'MSFT': _stock('Microsoft Corp', 3.40),
  'KO': _stock('Coca-Cola Co', 2.02),
  'VOO': {
    'quoteType': {'quoteType': 'ETF', 'longName': 'Vanguard S&P 500 ETF'},
    'topHoldings': {
      'stockPosition': {'raw': 0.995},
      'holdings': [
        for (final (symbol, name, pct) in const [
          ('NVDA', 'NVIDIA Corp', 0.072),
          ('AAPL', 'Apple Inc', 0.066),
          ('MSFT', 'Microsoft Corp', 0.061),
          ('AMZN', 'Amazon.com Inc', 0.038),
          ('GOOGL', 'Alphabet Inc', 0.036),
          ('META', 'Meta Platforms Inc', 0.024),
        ])
          {
            'symbol': symbol,
            'holdingName': name,
            'holdingPercent': {'raw': pct},
          },
      ],
      'sectorWeightings': [
        for (final (s, p) in const [
          ('technology', 0.33),
          ('financial_services', 0.13),
          ('communication_services', 0.10),
          ('consumer_cyclical', 0.10),
          ('healthcare', 0.10),
          ('industrials', 0.08),
          ('consumer_defensive', 0.05),
        ])
          {
            s: {'raw': p},
          },
      ],
    },
    'fundProfile': {
      'family': 'Vanguard',
      'categoryName': 'Large Blend',
      'feesExpensesInvestment': {
        'annualReportExpenseRatio': {'raw': 0.0003},
      },
    },
    'summaryDetail': {
      'currency': 'USD',
      'yield': {'raw': 0.0118},
      'trailingAnnualDividendRate': {'raw': 6.96},
    },
  },
};

ProviderContainer _chatContainer(ScriptedOpenAi api) {
  final subscriptions = _GoldSubscription();
  final tracker = AiUsageTracker(repository: subscriptions);
  return ProviderContainer(
    overrides: [
      homeProvider.overrideWith((ref) => _LoadedHome(ref)),
      portyXrayEnabledProvider.overrideWith((_) async => true),
      portyDividendsEnabledProvider.overrideWith((_) async => true),
      priceChartDataLoaderProvider.overrideWithValue(_DemoPrices()),
      aiConsentOverride(),
      getClosedPositionsUseCaseProvider.overrideWithValue(_NoClosedPositions()),
      aiUsageTrackerProvider.overrideWithValue(tracker),
      revenueCatServiceProvider.overrideWithValue(_UnusedRevenueCat()),
      subscriptionProvider.overrideWith(
        (ref) => SubscriptionNotifier(
          tracker: tracker,
          authService: _Session(),
          revenueCat: _UnusedRevenueCat(),
        ),
      ),
      investorProfileProvider.overrideWith(
        (ref) => InvestorProfileNotifier(
          repository: _FreshProfileRepository(),
          authService: _Session(),
        ),
      ),
      portyHapticsServiceProvider.overrideWithValue(
        PortyHapticsService(enabled: false, performer: (_) async {}),
      ),
      companyBrandLoaderProvider.overrideWithValue(
        CompanyBrandLoader(_Brands()),
      ),
      priceAlertsRepositoryProvider.overrideWithValue(_Alerts()),
      assistantDepsProvider.overrideWithValue(
        AssistantDeps(
          createService:
              () => AssistantOpenAiService(
                proxy: AiProxyConfig.fixed(
                  Uri.parse('https://proxy.test'),
                  'jwt-test',
                ),
                model: 'gpt-4.1-mini',
                httpClient: api.client,
              ),
          createData:
              () => fakeDataSources(
                quotes: _DemoQuotes(),
                yahoo: FakeYahooProxy(results: _yahoo),
                profiles: FakeProfileClient(_profiles),
                // El mismo reporte que trae el ejemplo de QaEarningsCalendar.
                earnings: FakeEarningsCalendarRepository(
                  next: EarningsCalendarEntry(
                    ticker: 'NVDA',
                    reportDate: DateTime(2026, 11, 13),
                    fiscalQuarter: 3,
                    fiscalYear: 2026,
                    epsEstimate: 1.28,
                    hour: 'amc',
                  ),
                ),
              ),
        ),
      ),
    ],
  );
}

// --------------------------------------------------------------- grabación

/// Graba la pantalla cuadro por cuadro, a 30 fps, con el reloj del test.
class _Recorder {
  _Recorder(this.tester, this.boundary, this.ffmpeg);

  static const _frame = Duration(microseconds: 33333);

  final WidgetTester tester;
  final GlobalKey boundary;

  /// Null cuando solo se sacan fotos.
  final Process? ffmpeg;

  static Future<_Recorder> start(
    WidgetTester tester,
    GlobalKey boundary,
    String id,
  ) async {
    Directory(_dir).createSync(recursive: true);
    if (_device != null) return _Recorder(tester, boundary, null);
    final p =
        (await tester.runAsync(
          () => Process.start('ffmpeg', [
            '-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgba', //
            '-s', '804x1608', '-framerate', '30', '-i', '-', //
            '-c:v', 'libx264rgb', '-qp', '0', '-preset', 'ultrafast',
            '$_dir/$id.mkv',
          ]),
        ))!;
    unawaited(stderr.addStream(p.stderr));
    return _Recorder(tester, boundary, p);
  }

  Future<void> hold(double seconds, {void Function(int frame)? each}) async {
    final n = (seconds * 30).round();
    for (var i = 0; i < n; i++) {
      each?.call(i);
      await tester.runAsync(() async {});
      await tester.pump(_frame);
      final ffmpeg = this.ffmpeg;
      if (ffmpeg == null) continue;
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: _dpr);
        final data = await image.toByteData();
        image.dispose();
        ffmpeg.stdin.add(data!.buffer.asUint8List());
        await ffmpeg.stdin.flush();
      });
    }
  }

  /// Desplaza [scrollable] de a poco, como con el dedo.
  Future<void> scroll(Finder scrollable, double by, double seconds) async {
    final position = tester.state<ScrollableState>(scrollable).position;
    final to = (position.pixels + by).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    unawaited(
      position.animateTo(
        to,
        duration: Duration(milliseconds: (seconds * 1000).round()),
        curve: Curves.easeInOutCubic,
      ),
    );
    await hold(seconds + 0.1);
  }

  /// La foto de este momento, solo con `STORE_DEVICE`.
  Future<void> still(String id) async {
    if (_device != null) await _capture(tester, boundary, 'foto_$id');
  }

  Future<void> stop() async {
    final ffmpeg = this.ffmpeg;
    if (ffmpeg == null) return;
    await tester.runAsync(() async {
      await ffmpeg.stdin.close();
      expect(await ffmpeg.exitCode, 0);
    });
  }
}

Future<GlobalKey> _open(WidgetTester tester, Widget app) async {
  final boundary = GlobalKey();
  await tester.pumpWidget(RepaintBoundary(key: boundary, child: app));
  return boundary;
}

/// Los logos y las fotos, ya decodificados antes de grabar.
Future<void> _loadImages(WidgetTester tester) async {
  _imageBytes.clear();
  for (final dir in [_logos, _photos]) {
    if (dir == null) continue;
    for (final f in Directory(dir).listSync().whereType<File>()) {
      _imageBytes[f.uri.pathSegments.last] = f.readAsBytesSync();
    }
  }
  HttpOverrides.global = _LocalImages();
  NewsPhoto.debugProvider =
      (url) =>
          MemoryImage(_imageBytes['foto-${Uri.parse(url).pathSegments.last}']!);
  addTearDown(() => NewsPhoto.debugProvider = null);
}

/// Decodifica los logos antes de grabar, para que no aparezcan de a uno.
Future<void> _warmLogos(WidgetTester tester) async {
  final context = tester.element(find.byType(Scaffold).first);
  await tester.runAsync(() async {
    for (final t in ['NVDA', 'AAPL', 'MSFT', 'KO']) {
      if (_logos == null) return;
      await precacheImage(NetworkImage('http://logos.test/$t'), context);
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
}

Future<(GlobalKey, ProviderContainer)> _openChat(
  WidgetTester tester,
  _Chat chat,
) async {
  final api = ScriptedOpenAi([
    for (final (i, (name, args)) in chat.calls.indexed)
      (_) => toolCallsReply([('call_$i', name, args)]),
    _answerStep(chat),
  ]);
  final container = _chatContainer(api);
  addTearDown(container.dispose);
  final boundary = await _open(
    tester,
    _app(
      container: container,
      home: Scaffold(
        extendBody: true,
        backgroundColor: Colors.transparent,
        bottomNavigationBar: _nav(AppNavDestination.assistant),
        body: const AssistantScreen(),
      ),
    ),
  );
  await _warmLogos(tester);
  await _settle(tester, rounds: 12);
  return (boundary, container);
}

/// Dónde quedó la tarjeta, como recorte de ffmpeg (ancho:alto:x:y).
void _saveCrop(WidgetTester tester, Finder card, String id) {
  // La caja dibujada, sin el margen que la separa de lo de arriba.
  final box = find.descendant(
    of: card.last,
    matching: find.byType(DecoratedBox),
  );
  final r = tester.getRect(box.first);
  final px = [r.width, r.height, r.left, r.top].map((v) => (v * _dpr).round());
  File('$_dir/$id.txt').writeAsStringSync(px.join(':'));
}

Widget _nav(AppNavDestination current) =>
    AppBottomNavBar(current: current, showNews: true, onSelect: (_) {});

/// Escribe la pregunta letra por letra, la manda y espera la respuesta.
Future<void> _ask(WidgetTester tester, _Recorder rec, _Chat chat) async {
  final field = find.byType(TextField);
  await rec.hold(0.5);
  final q = chat.question;
  final frames = math.max(24, (q.length * 0.9).round());
  await tester.showKeyboard(field);
  for (var i = 1; i <= frames; i++) {
    final text = q.substring(0, (q.length * i / frames).round());
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
    await rec.hold(1 / 30);
  }
  await rec.hold(0.25);
  await tester.tap(find.byType(AssistantSendButton));
  FocusManager.instance.primaryFocus?.unfocus();
}

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    PortyAvatar.ambientMotion = false;
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> prepare(WidgetTester tester) async {
    await tester.runAsync(_loadAssets);
    await _loadImages(tester);
    _phoneView(tester);
  }

  /// [then] sigue grabando cuando la respuesta ya está completa.
  void chatClip(
    String id,
    Future<void> Function(WidgetTester tester, _Recorder rec) then, {
    double answer = 4,
    bool typed = true,
  }) {
    testWidgets('clip_$id', (tester) async {
      await prepare(tester);
      final (boundary, _) = await _openChat(tester, _chats[id]!);
      final rec = await _Recorder.start(tester, boundary, 'clip_$id');
      if (typed) {
        await _ask(tester, rec, _chats[id]!);
      } else {
        await tester.enterText(find.byType(TextField), _chats[id]!.question);
        await tester.pump();
        await tester.tap(find.byType(AssistantSendButton));
        FocusManager.instance.primaryFocus?.unfocus();
      }
      await rec.hold(answer);
      await then(tester, rec);
      if (id != 'avisos') await rec.still(id);
      await rec.stop();
      await _capture(tester, boundary, 'clip_$id');
      await _settle(tester, rounds: 20);
    }, skip: !_enabled);
  }

  chatClip('avisos', (tester, rec) async {
    await rec.still('avisos');
    await rec.hold(1.2);
    // La confirma y queda creada.
    final press = await tester.startGesture(
      tester.getCenter(find.text(_t('Crear alerta', 'Create alert')).last),
    );
    await rec.hold(0.25);
    await press.up();
    await rec.hold(3.4);
  });
  chatClip('concentrado', (tester, rec) => rec.hold(1.5));

  chatClip('fondos', (tester, rec) async {
    await rec.hold(1.4);
    await tester.tap(find.text(_t('Sectores', 'Sectors')));
    await rec.hold(2);
    await tester.tap(find.text(_t('Costos', 'Costs')));
    await rec.hold(1.8);
  });

  chatClip('metas', (tester, rec) => rec.hold(2));
  // Llega desde Noticias: la pregunta ya sale mandada.
  chatClip('noticia', (tester, rec) => rec.hold(1.8), typed: false);

  // Las tarjetas de "Y le preguntás lo que quieras": el turno completo en una
  // pantalla alta; se recorta la tarjeta (su lugar queda en <id>.json).
  for (final id in ['hoy', 'concentrado', 'comparar', 'dividendos']) {
    testWidgets('card_$id', (tester) async {
      await prepare(tester);
      // "Concentración moderada" entra entera en un Pro Max.
      tester.view.physicalSize = const Size(440, 1200) * _dpr;
      final (boundary, _) = await _openChat(tester, _chats[id]!);
      await tester.enterText(find.byType(TextField), _chats[id]!.question);
      await tester.pump();
      await tester.tap(find.byType(AssistantSendButton));
      await _settle(tester, rounds: 120);
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(tester, rounds: 10);
      await _capture(tester, boundary, 'card_$id');
      _saveCrop(
        tester,
        id == 'dividendos'
            ? find.byType(PortyDataCardView)
            : find.byType(QaCardShell),
        'card_$id',
      );
    }, skip: !_enabled);
  }

  testWidgets('card_semana', (tester) async {
    await prepare(tester);
    tester.view.physicalSize = const Size(390, 900) * _dpr;
    final catalog = AssistantCatalog.build();
    final item = catalog.items.firstWhere((i) => i.name == 'QaWeeklyReport');
    final container = _chatContainer(ScriptedOpenAi([]));
    addTearDown(container.dispose);
    QaColors.resolve(_dark ? Brightness.dark : Brightness.light);
    final component =
        componentsMatching(
          parseExampleComponents(item.exampleData.first()),
          item.name,
        ).first;
    final boundary = await _open(
      tester,
      _app(
        container: container,
        home: Scaffold(
          body: QaEvidenceScope(
            lookup: (_) => ValueNotifier(TurnEvidence(calls: [_week])),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Builder(
                builder:
                    (context) => item.widgetBuilder(
                      catalogContextFor(
                        buildContext: context,
                        component: component,
                        catalog: catalog,
                      ),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
    await _warmLogos(tester);
    await _settle(tester, rounds: 60);
    await _capture(tester, boundary, 'card_semana');
    _saveCrop(tester, find.byType(QaCardShell), 'card_semana');
  }, skip: !_enabled);

  testWidgets('clip_diagnostico', (tester) async {
    await prepare(tester);
    final done = Completer<PortfolioDiagnosis>();
    final container = ProviderContainer(
      overrides: [
        ..._shell(await SharedPreferences.getInstance()),
        portfolioDiagnosisProvider.overrideWith((ref) => done.future),
      ],
    );
    addTearDown(container.dispose);
    final boundary = await _open(
      tester,
      _app(container: container, home: const PortfolioDiagnosisScreen()),
    );
    await _warmLogos(tester);
    await _settle(tester, rounds: 3);
    if (_hero != null) {
      done.complete(_demoDiagnosis());
      await _settle(tester, rounds: 60);
      await _capture(tester, boundary, 'hero_${_hero}_diagnostico');
      return;
    }
    final rec = await _Recorder.start(tester, boundary, 'clip_diagnostico');
    await rec.hold(0.7);
    done.complete(_demoDiagnosis());
    await rec.hold(5);
    await rec.still('diagnostico');
    await rec.stop();
    await _capture(tester, boundary, 'clip_diagnostico');
  }, skip: !_enabled);

  testWidgets('clip_inicio', (tester) async {
    await prepare(tester);
    final summary = _summary(_homePositions);
    final history = _monthHistory(summary.totalCostBasis);
    final period = HomeChartUtils.periodPnlFromHistory(history);
    final container = ProviderContainer(
      overrides: [
        ..._shell(await SharedPreferences.getInstance()),
        dailyBriefControllerProvider.overrideWith((ref) => _brief()),
        homeProvider.overrideWith((ref) => _LoadedHome(ref)),
        portyAllInsightsProvider.overrideWithValue(_insights),
        portyUnreadMessagesProvider.overrideWithValue(const <PortyMessage>[]),
        goalHoldingsProvider.overrideWithValue(const {}),
      ],
    );
    addTearDown(container.dispose);
    final boundary = await _open(
      tester,
      _app(
        container: container,
        home: Scaffold(
          extendBody: true,
          backgroundColor: Colors.transparent,
          bottomNavigationBar: _nav(AppNavDestination.home),
          body: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Sin la fecha: en la web, una fecha vieja envejece la captura.
                  ClipPath(
                    key: const Key('sin-fecha'),
                    clipper: const _WithoutDate(),
                    child: HomeAppBar(
                      firstName: _t('Martín', 'Martin'),
                      now: _now,
                    ),
                  ),
                  Consumer(
                    builder:
                        (context, ref, _) => PortfolioHeroSection(
                          summary: summary,
                          history: history,
                          periodPnlAbsolute: period.absolute,
                          periodPnlPercent: period.percent,
                          selectedRange: ChartTimeRange.m1,
                          onRangeSelected: (_) {},
                          money: ref.watch(displayMoneyProvider),
                        ),
                  ),
                  const SizedBox(height: AppDimens.sectionGap),
                  DailyBriefTodayCard(
                    history: _dayHistory,
                    lots: [for (final v in _homePositions) v.position],
                    footer: const PortyInboxEmbedded(),
                    footerCount: 2,
                  ),
                  HomeSectionTabs(
                    selected: HomeSection.assets,
                    onSelected: (_) {},
                  ),
                  const SizedBox(height: 16),
                  PositionsSection(valuations: summary.valuations),
                  const SizedBox(height: 120),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await _warmLogos(tester);
    await _settle(tester, rounds: 40);
    if (_hero != null) {
      await _capture(tester, boundary, 'hero_${_hero}_inicio');
      return;
    }
    final rec = await _Recorder.start(tester, boundary, 'clip_inicio');
    await rec.hold(1.6);
    await rec.still('inicio');
    await rec.scroll(find.byType(Scrollable).first, 250, 1.1);
    await rec.hold(0.9);
    await rec.scroll(find.byType(Scrollable).first, -250, 0.8);
    await rec.hold(0.3);
    await tester.tap(
      find.text(_t('Hoy en tu cartera', 'Today in your portfolio')),
    );
    await rec.hold(3.6);
    await rec.still('brief');
    await rec.stop();
    await _capture(tester, boundary, 'clip_inicio');
  }, skip: !_enabled);

  testWidgets('clip_feed', (tester) async {
    await prepare(tester);
    final feed = _news(bundleFixture('bundle_feed_premium'));
    final brief = _news(bundleFixture('bundle_brief_full'));
    final store = _FeedStore({
      'brief': brief,
      'feed': feed,
      'topic': bundleFixture('bundle_topic'),
      'market': bundleFixture('bundle_market'),
    }, bundleBody: brief);
    final controller = DailyBriefController(
      store: store,
      numbers: DailyBriefNumbersLoader(quotes: FakeQuotes(_dayCandles)),
      writer: FakeDailyBriefWriter(),
      userId: () => 'u',
      aiAllowed: () => true,
      clock: briefNow,
      language: () => _en ? 'en' : 'es',
    );
    await controller.ensureFor(_dayHistory, [
      for (final v in _homePositions) v.position,
    ]);
    final container = ProviderContainer(
      overrides: [
        ..._shell(await SharedPreferences.getInstance()),
        dailyBriefRepositoryProvider.overrideWithValue(store),
        dailyBriefControllerProvider.overrideWith((ref) => controller),
        newsExplainClientProvider.overrideWithValue(_Explain()),
        newsHoldingWeightsProvider.overrideWithValue(const {
          'NVDA': 25.2,
          'AAPL': 16.4,
          'MSFT': 12.8,
        }),
        newsHoldingDayMovesProvider.overrideWithValue(const {
          'NVDA': 3.4,
          'AAPL': -0.5,
          'MSFT': 0.3,
        }),
        newsPreferencesStoreProvider.overrideWithValue(
          FakeNewsPreferencesStore(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final boundary = await _open(
      tester,
      _app(
        container: container,
        home: Scaffold(
          extendBody: true,
          backgroundColor: Colors.transparent,
          bottomNavigationBar: _nav(AppNavDestination.news),
          body: const NewsFeedScreen(),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(seconds: 1));
    }
    final pager =
        tester
            .widget<PageView>(find.byKey(const Key('news-feed-pager')))
            .controller!;
    // Todas las notas ya cargadas, para que no aparezcan de a pedazos.
    for (final page in [1, 2, 3, 0]) {
      pager.jumpToPage(page);
      for (var i = 0; i < 2; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(seconds: 1));
      }
    }
    // La portada, tres notas para abajo y "¿Cómo me afecta?" en la última.
    final rec = await _Recorder.start(tester, boundary, 'clip_feed');
    await rec.hold(2.4);
    for (final (page, seconds) in [(1, 2.6), (2, 1.8), (3, 2.4)]) {
      unawaited(
        pager.animateToPage(
          page,
          duration: const Duration(milliseconds: 550),
          curve: Curves.easeInOutCubic,
        ),
      );
      await rec.hold(seconds + 0.55);
      if (page == 1) await rec.still('noticias');
    }
    // El dedo sobre el botón, justo antes de pasar al chat.
    await tester.startGesture(
      tester.getCenter(
        find
            .text(_t('¿Cómo me afecta?', 'How does it affect me?'))
            .hitTestable(),
      ),
    );
    await rec.hold(0.3);
    await rec.stop();
    await _capture(tester, boundary, 'clip_feed');
  }, skip: !_enabled);

  testWidgets('clip_mis_metas', (tester) async {
    await prepare(tester);
    final container = ProviderContainer(
      overrides: [
        ..._shell(await SharedPreferences.getInstance()),
        goalsProvider.overrideWith((ref) => GoalsNotifier(_Goals())),
        goalHoldingsProvider.overrideWithValue(const {}),
      ],
    );
    addTearDown(container.dispose);
    final boundary = await _open(
      tester,
      _app(
        container: container,
        home: Scaffold(
          extendBody: true,
          backgroundColor: Colors.transparent,
          bottomNavigationBar: _nav(AppNavDestination.goals),
          body: const GoalsScreen(),
        ),
      ),
    );
    await _warmLogos(tester);
    final rec = await _Recorder.start(tester, boundary, 'clip_mis_metas');
    await rec.hold(3.2);
    await rec.still('metas');
    await rec.stop();
    await _capture(tester, boundary, 'clip_mis_metas');
    await _settle(tester, rounds: 10);
  }, skip: !_enabled);
}

// ----------------------------------------------------------------- fakes

class _GoldSubscription implements SubscriptionRepository {
  var _used = 40;

  @override
  Future<SubscriptionStatus> fetchStatus() async => SubscriptionStatus(
    tier: SubscriptionTier.gold,
    queriesUsed: _used,
    queriesLimit: 1000,
    month: '2026-10',
  );

  @override
  Future<bool> consumeQuota(int weight) async {
    _used += weight;
    return true;
  }
}

/// Precios de la cartera de demo (los mismos del inicio) y un año de
/// historia que termina en ellos, con el cambio del último mes indicado.
class _DemoQuotes implements QuoteRepository {
  static const _prices = {
    // ticker: (precio, cambio del último mes en %)
    'VOO': (585.0, 1.1),
    'NVDA': (175.0, 3.2),
    'AAPL': (256.25, -2.0),
    'MSFT': (533.33, 1.4),
    'KO': (71.43, 0.6),
    'QQQ': (612.0, 2.1),
  };

  (double, double) _of(String ticker) => _prices[ticker] ?? (100.0, 0.0);

  @override
  Future<Either<HttpError, double>> getCurrentPrice(String ticker) async =>
      Right(_of(ticker).$1);

  @override
  Future<Either<HttpError, List<PriceCandle>>> getHistoricalDaily(
    String ticker,
  ) async {
    final (price, month) = _of(ticker);
    final monthAgo = price / (1 + month / 100);
    final end = DateTime(_now.year, _now.month, _now.day);
    return Right([
      for (var i = 0; i < 400; i++)
        PriceCandle(
          date: end.subtract(Duration(days: 399 - i)),
          // Plano con ondas hasta hace un mes; después, derecho al precio.
          close:
              i < 370
                  ? monthAgo * (0.9 + 0.1 * i / 370)
                  : monthAgo + (price - monthAgo) * (i - 369) / 30,
        ),
    ]);
  }

  @override
  Future<List<PriceCandle>> getIntradayCandles(String ticker) async => const [];
}

class _Alerts extends PriceAlertsRepository {
  _Alerts() : super(client: () => null);

  @override
  Future<List<PriceAlert>> list() async => const [];

  @override
  Future<PriceAlert> create(PriceAlertDraft draft) async => PriceAlert(
    id: 'a',
    symbol: draft.symbol,
    condition: draft.condition,
    target: draft.target,
    referencePrice: draft.referencePrice,
    repeatDaily: draft.repeatDaily,
    status: PriceAlertStatus.active,
    createdAt: _now,
    lastPrice: draft.referencePrice,
  );
}

class _Brands implements CompanyBrandRepository {
  @override
  Future<CompanyBrand?> getBrand(String ticker) async {
    final dir = _logos;
    if (dir == null || !File('$dir/$ticker.png').existsSync()) return null;
    return CompanyBrand(ticker: ticker, logoUrl: 'http://logos.test/$ticker');
  }
}

class _Session implements SupabaseAuthService {
  @override
  Session? get currentSession => Session(
    accessToken: 'token',
    tokenType: 'bearer',
    user: const User(
      id: 'user',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Unused {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('unexpected call: ${invocation.memberName}');
}

class _UnusedRevenueCat extends _Unused implements RevenueCatService {
  @override
  void Function() listenStoreTier(void Function(SubscriptionTier tier) _) =>
      () {};
}

class _UnusedSummaryUseCase extends _Unused
    implements GetPortfolioSummaryUseCase {}

class _UnusedHistoryUseCase extends _Unused
    implements GetPortfolioHistoryUseCase {}

class _UnusedBenchmarkUseCase extends _Unused
    implements GetBenchmarkComparisonUseCase {}

class _UnusedDeleteUseCase extends _Unused
    implements DeletePositionsByTickerUseCase {}

class _UnusedClosedRepository extends _Unused
    implements ClosedPositionRepository {}

/// Perfil vigente: la respuesta lleva solo el disclaimer.
class _FreshProfileRepository extends _Unused
    implements InvestorProfileRepository {
  @override
  Future<InvestorProfile?> fetch() async => InvestorProfile(
    risk: RiskTolerance.moderate,
    horizon: InvestmentHorizon.long,
    objective: InvestmentObjective.growth,
    updatedAt: DateTime.now(),
  );
}

class _NoClosedPositions extends GetClosedPositionsUseCase {
  _NoClosedPositions() : super(repository: _UnusedClosedRepository());

  @override
  Future<Either<HttpError, List<ClosedPosition>>> call({void params}) async =>
      const Right([]);
}

/// El chat lee la cartera de la Home: la misma de demo del anuncio 2.
class _LoadedHome extends HomeProvider {
  _LoadedHome(Ref ref)
    : super(
        ref: ref,
        getPortfolioSummaryUseCase: _UnusedSummaryUseCase(),
        getPortfolioHistoryUseCase: _UnusedHistoryUseCase(),
        getBenchmarkComparisonUseCase: _UnusedBenchmarkUseCase(),
        deletePositionsByTickerUseCase: _UnusedDeleteUseCase(),
        getClosedPositionsUseCase: _NoClosedPositions(),
      ) {
    state = HomeState(summary: _summary(_homePositions));
  }
}

// ------------------------------------------------- datos de la cartera demo

/// Lo que comparten las pantallas fuera del chat.
List<Override> _shell(SharedPreferences prefs) => [
  ...PaywallHarness(
    tier: SubscriptionTier.gold,
    used: 40,
    limit: 1000,
  ).overrides,
  sharedPreferencesProvider.overrideWithValue(prefs),
  newsFeedAvailableProvider.overrideWithValue(true),
  diagnosisSeenProvider.overrideWith((ref) => _Seen()),
  companyBrandLoaderProvider.overrideWithValue(CompanyBrandLoader(_Brands())),
];

class _Seen extends StateNotifier<bool> implements DiagnosisSeenNotifier {
  _Seen() : super(true);

  @override
  Future<void> markSeen() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Ayer y hoy: NVDA +3,4 %, VOO +0,4 %, AAPL −0,5 %; el total, +1,0 %.
final _yesterday = _closes.map((t, c) => MapEntry(t, c[c.length - 2]));

final _dayCandles = {
  for (final v in _homePositions)
    v.position.ticker: [
      PriceCandle(
        date: DateTime(2026, 11, 24),
        close: _yesterday[v.position.ticker]!,
      ),
      PriceCandle(date: DateTime(2026, 11, 25), close: v.currentPrice),
    ],
};

final _dayHistory = [
  for (final i in [0, 1])
    PortfolioHistoryPoint(
      date: DateTime(2026, 11, 24 + i),
      totalValue: _homePositions.fold(
        0,
        (s, v) =>
            s + v.position.quantity * _dayCandles[v.position.ticker]![i].close,
      ),
      totalCostBasis: 10500,
    ),
];

const _insights = [
  PortyInsight(
    kind: PortyInsightKind.concentration,
    subject: 'NVDA',
    tone: PortyInsightTone.neutral,
    score: 70,
    ticker: 'NVDA',
    numbers: {'weight': 25.2},
  ),
  PortyInsight(
    kind: PortyInsightKind.alertNear,
    subject: 'a1',
    tone: PortyInsightTone.neutral,
    score: 60,
    ticker: 'NVDA',
    numbers: {'price': 175, 'target': 178, 'distance': 1.7},
  ),
];

/// La semana del hero: 293 dólares sobre la misma cartera (2,4 %).
final _week = ToolCallRecord(
  name: 'get_weekly_report',
  args: const {},
  result: {
    'status': 'ok',
    'report': {
      'week': '2026-11-23',
      'change_pct': 2.4,
      'change_abs': 293.0,
      'sp500_pct': 1.1,
      'movers': [
        {
          'ticker': 'NVDA',
          'move_pct': 8.2,
          'why': _t(
            'Subió después de presentar sus resultados.',
            'Rose after reporting its earnings.',
          ),
        },
        {'ticker': 'AAPL', 'move_pct': -1.2},
        {'ticker': 'VOO', 'move_pct': 1.1},
      ],
      'reading': _t(
        'Una semana buena: NVDA empujó casi toda la suba y el resto acompañó '
            'al mercado.',
        'A good week: NVDA drove most of the gain and the rest moved with the '
            'market.',
      ),
    },
  },
);

/// Los sectores van en español: es el valor canónico de la app, que los
/// muestra en el idioma del usuario (`SectorDisplayName`).
PortfolioDiagnosis _demoDiagnosis() => PortfolioDiagnosisBuilder.build(
  DiagnosisInputs(
    valuations: _homePositions,
    lots: _homePositions,
    sectorByTicker: const {
      'NVDA': 'Tecnología',
      'AAPL': 'Tecnología',
      'MSFT': 'Tecnología',
      'KO': 'Consumo defensivo',
    },
    funds: const {
      'VOO': FundLook(
        holdings: {'NVDA': 7.2, 'AAPL': 6.6, 'MSFT': 6.1},
        sectors: {'Tecnología': 33, 'Finanzas': 13, 'Salud': 10},
        expenseRatioPct: 0.03,
        stockPct: 99.5,
      ),
    },
    sp500: _sp(100, 112),
    now: _now,
  ),
);

const _outletEs = 'Diario Mercados';
const _outletEn = 'Market Daily';

Map<String, Object?> _news(Map<String, Object?> source) {
  final body = (jsonDecode(jsonEncode(source)) as Map).cast<String, Object?>();
  final outlet = _t(_outletEs, _outletEn);
  final mine = (body['mine'] as List? ?? const []).cast<Map>();
  final apple = mine.where((a) => a['ticker'] == 'AAPL').firstOrNull;
  if (apple != null) {
    body['mine'] = [
      ...mine,
      {
        ...apple,
        'id': 'msft',
        'ticker': 'MSFT',
        'url': 'https://example.com/microsoft-centros-de-datos',
      },
    ];
  }
  for (final a in (body['mine'] as List? ?? const []).cast<Map>()) {
    a['source'] = outlet;
    a['domain'] = 'example.com';
    a['lang'] = _en ? 'en' : 'es';
    a['image_url'] = 'https://example.com/${a['ticker']}.png';
    a['title'] =
        a['ticker'] == 'NVDA'
            ? _nvdaTitle
            : a['ticker'] == 'MSFT'
            ? _msftTitle
            : _t(
              'Apple mostró una nueva línea de productos',
              'Apple shows a new line of products',
            );
  }
  for (final s in (body['sources'] as Map? ?? const {}).values.cast<Map>()) {
    s['source'] = outlet;
    s.remove('image_url');
  }
  body['holding_videos'] = <Object?>[];
  return body;
}

class _FeedStore extends FakeDailyBriefStore {
  _FeedStore(this.bodies, {super.bundleBody})
    : super(claims: const [BriefClaimGranted(courtesy: false, attempt: 1)]);

  final Map<String, Map<String, Object?>> bodies;

  @override
  Future<Map<String, Object?>> bundle(
    String scope, {
    required String day,
    required String lang,
    String? topic,
  }) async => bodies[scope] ?? bodies['brief']!;
}

class _Explain extends NewsExplainClient {
  @override
  Future<NewsExplanation?> explain(NewsExplainRequest request) async =>
      NewsExplanation(
        summary:
            request.ticker == 'NVDA'
                ? _t(
                  'La empresa publicó sus números del trimestre y actualizó su '
                      'previsión para el año. En estos días la acción suele '
                      'moverse más, porque cambia lo que el mercado espera '
                      'de ella.',
                  'The company published its quarterly numbers and updated its '
                      'outlook for the year. The stock tends to move more on '
                      'days like this, because it changes what the market '
                      'expects.',
                )
                : request.ticker == 'MSFT'
                ? _t(
                  'La empresa va a invertir más en los edificios donde '
                      'funciona su nube. Gasta más ahora para poder vender '
                      'más servicios en los próximos años.',
                  'The company will invest more in the buildings that run its '
                      'cloud. It spends more now so it can sell more services '
                      'in the coming years.',
                )
                : _t(
                  'La empresa presentó los productos que va a vender el año '
                      'que viene. Importa porque la mayor parte de lo que gana '
                      'viene de vender equipos.',
                  'The company showed the products it will sell next year. It '
                      'matters because most of what it earns comes from '
                      'selling devices.',
                ),
      );
}

DailyBriefController _brief() => DailyBriefController(
  store: FakeDailyBriefStore(
    claims: const [BriefClaimGranted(courtesy: false, attempt: 1)],
    bundleBody: _news(bundleFixture('bundle_brief_full')),
  ),
  numbers: DailyBriefNumbersLoader(quotes: FakeQuotes(_dayCandles)),
  writer: FakeDailyBriefWriter(
    writing: DailyBriefWriting(
      prose: DailyBriefProse(
        why: [
          BriefLine(
            ticker: 'NVDA',
            text: _t(
              'Subió el día que presentó resultados.',
              'Rose the day it reported earnings.',
            ),
            newsId: 'h1',
          ),
        ],
        held: const [],
        connections: const {},
      ),
      rounds: 1,
    ),
  ),
  userId: () => 'u',
  aiAllowed: () => true,
  clock: briefNow,
  language: () => _en ? 'en' : 'es',
  retryDelay: const Duration(milliseconds: 10),
);

/// Cuatro metas en camino.
class _Goals extends GoalsRepository {
  _Goals() : super(client: () => null);

  static UserGoal _goal(
    String id,
    String label,
    double target,
    double saved,
    int months,
  ) {
    final start = DateTime.now();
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
          currentAmount: saved,
          risk: RiskTolerance.moderate,
          startDate: start,
        ),
      ),
      status: GoalStatus.active,
      createdAt: start,
      externalSavings: saved,
    );
  }

  @override
  Future<List<UserGoal>> list() async => [
    _goal('a', _t('Viaje a Japón', 'Trip to Japan'), 4000, 900, 13),
    _goal('b', _t('Fondo de emergencia', 'Emergency fund'), 6000, 3200, 16),
    _goal('c', _t('Auto', 'Car'), 15000, 5400, 36),
    _goal('d', _t('Computadora nueva', 'New laptop'), 1800, 900, 7),
  ];
}

/// Los precios de `_closes`; en 1D, el recorrido de ayer a hoy.
class _DemoPrices implements PriceChartDataLoader {
  @override
  Future<List<PriceCandle>?> load(String ticker, PriceChartRange range) async {
    final closes = _closes[ticker]!;
    if (range == PriceChartRange.day) {
      return _intraday(closes, ticker.codeUnitAt(0));
    }
    final from = range == PriceChartRange.week ? closes.length - 6 : 0;
    return [
      for (var i = from; i < closes.length; i++)
        PriceCandle(date: _tradingDays[i], close: closes[i]),
    ];
  }

  List<PriceCandle> _intraday(List<double> closes, int seed) {
    final random = math.Random(seed);
    final start = closes[closes.length - 2];
    const n = 40;
    final walk = [0.0];
    for (var i = 1; i < n; i++) {
      walk.add(walk.last + (random.nextDouble() - .5) * start * .004);
    }
    final gap = closes.last - start - walk.last;
    return [
      for (var i = 0; i < n; i++)
        PriceCandle(
          date: DateTime(2026, 11, 25, 9, 30 + i * 10),
          close: start + walk[i] + gap * i / (n - 1),
        ),
    ];
  }
}

final _imageBytes = <String, Uint8List>{};

/// flutter_test corta la red: los logos salen de `WEB_LOGOS`.
class _LocalImages extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _LogoClient();
}

class _LogoClient extends _Unused implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _LogoRequest(url);
}

class _LogoRequest extends _Unused implements HttpClientRequest {
  _LogoRequest(this.url);

  final Uri url;

  @override
  HttpHeaders get headers => _LogoHeaders();

  @override
  Future<HttpClientResponse> close() async =>
      _LogoResponse(_imageBytes['${url.pathSegments.last}.png']!);
}

class _LogoHeaders extends _Unused implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _LogoResponse extends _Unused implements HttpClientResponse {
  _LogoResponse(this.bytes);

  final Uint8List bytes;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}
