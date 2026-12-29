// Screenshots de las tarjetas de datos del chat con Porty: lo que tenés
// adentro de tus fondos (empresas, sectores, costos) y dividendos
// estimados, en claro y oscuro, iPhone SE y Pro, con fuentes y textos
// reales. No corre en la suite normal:
//
//   RUN_SCREENSHOTS=1 SCREENSHOTS_OUT=/tmp/shots \
//     flutter test test/screenshots/porty_data_cards_screenshots_test.dart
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
import 'package:intl/date_symbol_data_local.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/dividends/domain/dividend_estimate.dart';
import 'package:portfolio_assistant/features/dividends/view/widgets/dividend_estimate_view.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';
import 'package:portfolio_assistant/features/assistant/catalog/assistant_catalog.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_tokens.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_xray.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/view/widgets/portfolio_xray_view.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_background_gradient.dart';

import '../helpers/genui_test_helpers.dart';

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

PositionValuation _pos(String t, double value, double qty) =>
    PortfolioCalculator.valuate(
      position: Position(
        id: t,
        ticker: t,
        quantity: qty,
        purchasePrice: value / qty,
        purchaseDate: DateTime(2025, 1, 2),
      ),
      currentPrice: value / qty,
    );

final _now = DateTime(2026, 12, 15);

final _valuations = [
  _pos('VOO', 6600, 10.89),
  _pos('AMZN', 1300, 6),
  _pos('META', 1050, 1.58),
  _pos('GOOG', 770, 4),
  _pos('NFLX', 630, 10.67),
  _pos('MA', 595, 0.93),
  _pos('NVDA', 590, 3.3),
  _pos('VGT', 1100, 6.67),
  _pos('EWZ', 585, 20.39),
  _pos('DUOL', 230, 1.1),
];

PortfolioXray get _xray => PortfolioXrayBuilder.build(
  XrayInputs(
    valuations: _valuations,
    funds: const {
      'VOO': FundLook(
        holdings: {
          'NVDA': 7.6,
          'AAPL': 7.7,
          'MSFT': 6.5,
          'AMZN': 3.6,
          'META': 2.1,
          'GOOG': 2.0,
          'AVGO': 2.4,
          'TSLA': 1.9,
          'BRK.B': 1.6,
          'JPM': 1.4,
        },
        sectors: {
          'Tecnología': 33,
          'Finanzas': 13,
          'Salud': 10,
          'Consumo cíclico': 10,
          'Comunicaciones': 9,
          'Industriales': 8,
          'Energía': 3,
          'Servicios públicos': 2.5,
        },
        expenseRatioPct: 0.03,
        stockPct: 100,
      ),
      'VGT': FundLook(
        holdings: {'AAPL': 17.7, 'NVDA': 16.9, 'MSFT': 13.5, 'AVGO': 4.1},
        sectors: {'Tecnología': 100},
        expenseRatioPct: 0.09,
        stockPct: 100,
      ),
      'EWZ': FundLook(
        holdings: {'NU': 10, 'VALE': 9.5, 'PETR4': 8},
        sectors: {'Finanzas': 35, 'Energía': 20, 'Materiales': 15},
        expenseRatioPct: 0.59,
        stockPct: 100,
      ),
    },
    sectorByTicker: const {
      'AMZN': 'Consumo cíclico',
      'META': 'Comunicaciones',
      'GOOG': 'Comunicaciones',
      'NFLX': 'Comunicaciones',
      'MA': 'Finanzas',
      'NVDA': 'Tecnología',
      'DUOL': 'Tecnología',
    },
    now: _now,
  ),
);

DividendEstimate get _dividends => DividendEstimateBuilder.build(
  DividendInputs(
    valuations: _valuations,
    byTicker: {
      for (final (t, ps) in [
        ('VOO', 6.96),
        ('EWZ', 0.90),
        ('META', 2.10),
        ('MA', 3.48),
        ('VGT', 0.44),
        ('GOOG', 0.82),
        ('NVDA', 0.04),
      ])
        t: {
          'status': 'ok',
          'currency': 'USD',
          'dividend_per_share_ttm': ps,
          if (t == 'MA') 'ex_dividend_date': '2027-01-08',
        },
      'AMZN': {'status': 'ok', 'currency': 'USD'},
      'NFLX': {'status': 'ok', 'currency': 'USD'},
      'DUOL': {'status': 'ok', 'currency': 'USD'},
    },
    today: _now,
  ),
);

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 60, 20, 40),
      child: Container(
        padding: const EdgeInsets.all(AppDimens.cardPadding),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppDimens.radiusLg),
          border: Border.all(color: context.customColors.border),
        ),
        child: child,
      ),
    ),
  );
}

/// Una card del catálogo con datos de ejemplo.
Widget _catalogCard(Map<String, Object?> component) {
  final catalog = AssistantCatalog.build();
  final item = catalog.items.firstWhere(
    (i) => i.name == component['component'],
  );
  return Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 60, 20, 40),
      child: Builder(
        builder: (context) {
          QaColors.resolve(Theme.of(context).brightness);
          return item.widgetBuilder(
            catalogContextFor(
              buildContext: context,
              component: component,
              catalog: catalog,
            ),
          );
        },
      ),
    ),
  );
}

final Map<String, Widget Function()> _scenes = {
  // Textos largos: el caso que se veía en columnas finitas.
  'info_list':
      () => _catalogCard(const {
        'id': 'l',
        'component': 'QaInfoList',
        'title': 'Diversificación de la cartera',
        'rows': [
          {
            'title': 'Exposición a empresas',
            'detail':
                'Hay solapamientos entre tus acciones y VOO/VGT, por ejemplo '
                'NVDA aparece en ambos fondos y también la tenés directamente.',
            'value': 'NVDA: 8,2 % total',
            'ticker': 'NVDA',
          },
          {
            'title': 'Sectores principales',
            'detail':
                'Tecnología, comunicaciones y consumo cíclico reúnen buena '
                'parte de la exposición sectorial.',
            'value': '28,6 % · 22,6 % · 17,9 %',
          },
          {
            'title': 'Costos estimados',
            'detail': 'Costo anual estimado de los fondos que tenés.',
            'value': 'US\$ 6,50',
          },
        ],
        'footnote':
            'La diversificación reduce la dependencia de una sola inversión, '
            'pero no elimina el riesgo.',
      }),
  'info_list_alerts':
      () => _catalogCard(const {
        'id': 'l',
        'component': 'QaInfoList',
        'title': 'Tus alertas',
        'icon': 'alert',
        'rows': [
          {
            'title': 'VOO sube a \$750',
            'detail': 'Una vez',
            'value': 'Activa',
            'tone': 'positive',
            'ticker': 'VOO',
          },
          {'title': 'NVDA baja a \$150', 'value': 'Activa', 'ticker': 'NVDA'},
        ],
      }),
  'xray_companies': () => _Card(child: PortfolioXrayView(xray: _xray)),
  'xray_sectors':
      () => _Card(
        child: PortfolioXrayView(xray: _xray, initialTab: XrayTab.sectors),
      ),
  'xray_costs':
      () => _Card(
        child: PortfolioXrayView(xray: _xray, initialTab: XrayTab.costs),
      ),
  'dividends': () => _Card(child: DividendEstimateView(estimate: _dividends)),
};

Widget _app(Brightness brightness, Widget home) {
  final container = ProviderContainer();
  final theme = container.read(
    brightness == Brightness.light
        ? themeDataLightProvider
        : themeDataDarkProvider,
  );
  container.dispose();
  return ProviderScope(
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
      home: home,
    ),
  );
}

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    PortyAvatar.ambientMotion = false;
    GoogleFonts.config.allowRuntimeFetching = false;
    final es =
        jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
            as Map<String, dynamic>;
    Localization.load(const Locale('es', 'ES'), translations: Translations(es));
    await initializeDateFormatting('es_ES');
    await _loadFonts();
  });

  for (final MapEntry(key: name, value: build) in _scenes.entries) {
    for (final MapEntry(key: device, value: (size, dpr)) in _devices.entries) {
      for (final brightness in Brightness.values) {
        final id = 'cards_${name}_${device}_${brightness.name}';
        testWidgets(id, (tester) async {
          // Alto de sobra: la tarjeta entera en una captura.
          tester.view.physicalSize = Size(size.width, 1500) * dpr;
          tester.view.devicePixelRatio = dpr;
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(tester.view.reset);
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final boundary = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(key: boundary, child: _app(brightness, build())),
          );
          for (var i = 0; i < 3; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 200)),
            );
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
