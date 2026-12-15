// Screenshots del brief diario como historias: portada, un activo con nota,
// un activo sin nota, el detalle de un activo, seguidos, mercado, "Atento a"
// y cierre, en claro y oscuro, iPhone SE y Pro; y la portada y un activo en
// inglés. No corre en la suite normal (escribe PNGs):
//
//   RUN_SCREENSHOTS=1 SCREENSHOTS_OUT=/tmp/shots \
//     flutter test test/screenshots/daily_brief_screenshots_test.dart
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
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_format.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_stories.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_pages.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_holdings_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_background_gradient.dart';

import '../features/daily_brief/fakes/daily_brief_fakes.dart';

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

BriefStoryActions _noop() => BriefStoryActions(
  canCompare: true,
  feedAvailable: true,
  onRead: (_, _) {},
  onAskAffects: (_, {source, ticker}) {},
  onCompare: (_, {required held, url}) {},
  onAskPorty: () {},
  onTeaser: () {},
  onOpenTopic: (_) {},
  onSeeAll: () {},
  onFeedback: (_, _) {},
);

/// Las pantallas del brief de ejemplo (`richStoriesBrief`): índice de la
/// pantalla y si se abre el detalle.
const _screens = <String, (int, bool)>{
  'cover': (0, false),
  'asset_note': (1, false),
  'asset_plain': (2, false),
  'asset_detail': (1, true),
  'watch': (4, false),
  'market': (5, false),
  'heads': (6, false),
  'close': (7, false),
};

void main() {
  Map<String, dynamic> read(String file) =>
      jsonDecode(File('assets/translations/$file.json').readAsStringSync())
          as Map<String, dynamic>;

  setUpAll(() async {
    if (!_enabled) return;
    PortyAvatar.ambientMotion = false;
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('es_ES');
    await initializeDateFormatting('en_US');
    await _loadFonts();
  });

  for (final MapEntry(key: device, value: spec) in _devices.entries) {
    for (final brightness in Brightness.values) {
      for (final lang in ['es', 'en']) {
        for (final MapEntry(key: screen, value: (index, detail))
            in _screens.entries) {
          // El inglés se revisa en iPhone SE, claro: la portada, un activo con
          // nota y el cierre.
          if (lang == 'en' &&
              (device != 'se' ||
                  brightness != Brightness.light ||
                  !{'cover', 'asset_note', 'close'}.contains(screen))) {
            continue;
          }
          final id = 'brief_${screen}_${device}_${brightness.name}_$lang';
          testWidgets(id, (tester) async {
            final (size, dpr) = spec;
            tester.view.physicalSize = size * dpr;
            tester.view.devicePixelRatio = dpr;
            tester.view.padding = const FakeViewPadding(top: 47 * 2);
            tester.view.viewPadding = const FakeViewPadding(top: 47 * 2);
            tester.platformDispatcher.platformBrightnessTestValue = brightness;
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearPlatformBrightnessTestValue,
            );
            final locale =
                lang == 'es'
                    ? const Locale('es', 'ES')
                    : const Locale('en', 'US');
            Localization.load(
              locale,
              translations: Translations(
                read(lang == 'es' ? 'es-ES' : 'en-US'),
              ),
            );
            Intl.defaultLocale = locale.toString();

            final container = ProviderContainer();
            final theme = container.read(
              brightness == Brightness.light
                  ? themeDataLightProvider
                  : themeDataDarkProvider,
            );
            container.dispose();

            final handle = tester.ensureSemantics();
            final boundary = GlobalKey();
            await tester.pumpWidget(
              RepaintBoundary(
                key: boundary,
                child: ProviderScope(
                  overrides: [
                    newsHoldingWeightsProvider.overrideWithValue(const {}),
                  ],
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: theme,
                    localizationsDelegates:
                        GlobalMaterialLocalizations.delegates,
                    supportedLocales: [locale],
                    locale: locale,
                    builder:
                        (context, child) => Stack(
                          children: [
                            const Positioned.fill(
                              child: AppBackgroundGradient(),
                            ),
                            child!,
                          ],
                        ),
                    home: Builder(
                      builder: (context) {
                        final brief = richStoriesBrief();
                        return Scaffold(
                          appBar: AppBar(
                            centerTitle: true,
                            title: Text(
                              '${DailyBriefFormat.weekdayDay(context, DateTime(2026, 11, 26))} · 2 min',
                              style: Theme.of(
                                context,
                              ).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.color
                                    ?.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                          body: DailyBriefStories(
                            brief: brief,
                            actions: _noop(),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            // Se llega a la pantalla por los segmentos, como lo haría el dedo.
            final segments = find.bySemanticsLabel(
              RegExp('^(Pantalla|Screen) '),
            );
            if (index > 0) {
              await tester.tap(segments.at(index));
              await tester.pumpAndSettle();
            }
            if (detail) {
              await tester.tap(
                find.text(lang == 'es' ? 'Ver detalle' : 'See details'),
              );
              await tester.pumpAndSettle();
            }
            await _capture(tester, boundary, id, dpr);
            handle.dispose();
          }, skip: !_enabled);
        }
      }
    }
  }
}
