// Nombre corto de las empresas y caché de nombres/logos del widget.
// Correr: flutter test test/features/home_widget/domain/widget_brand_test.dart
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/company_brand.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_brand_cache.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_brand.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shortName drops the legal form and falls back when too long', () {
    expect(WidgetBrand.shortName('Netflix Inc'), 'Netflix');
    expect(WidgetBrand.shortName('Alphabet Inc. Class A'), 'Alphabet');
    expect(WidgetBrand.shortName('Eli Lilly and Co'), 'Eli Lilly and');
    expect(WidgetBrand.shortName('Costco Wholesale Corporation'), isNotNull);
    expect(WidgetBrand.shortName('Taiwan Semiconductor Manufacturing'), isNull);
    expect(WidgetBrand.shortName(''), isNull);
    expect(WidgetBrand.shortName(null), isNull);
  });

  test('cache: asks only what is missing and keeps what it knew', () async {
    SharedPreferences.setMockInitialValues({});
    final cache = WidgetBrandCache(await SharedPreferences.getInstance());
    final now = DateTime(2026, 12, 30);
    expect(cache.missing(['nflx', 'NFLX'], now), ['NFLX']);
    await cache.write({
      'NFLX': const WidgetBrand(name: 'Netflix', logo: 'cG5n'),
      'VOO': const WidgetBrand(name: 'VOO'),
    }, now);
    expect(cache.missing(['NFLX', 'VOO'], now), isEmpty);
    // Sin logo se reintenta pronto; completo, al mes.
    final later = now.add(const Duration(hours: 7));
    expect(cache.missing(['NFLX', 'VOO'], later), ['VOO']);
    expect(cache.missing(['NFLX'], now.add(const Duration(days: 31))), [
      'NFLX',
    ]);
    await cache.write({'NFLX': const WidgetBrand()}, later);
    expect(cache.read()['NFLX']!.logo, 'cG5n');
    await cache.clear();
    expect(cache.read(), isEmpty);
  });

  test('loader never throws and keeps the name when the logo fails', () async {
    final loader = WidgetBrandLoader(
      loadBrand: (t) async {
        if (t == 'BAD') throw StateError('x');
        return CompanyBrand(
          ticker: t,
          name: 'Netflix Inc',
          logoUrl: 'https://e.com/$t.png',
        );
      },
      loadBytes:
          (url) async =>
              url.contains('OK')
                  ? Uint8List.fromList([1, 2])
                  : throw StateError('x'),
      shrink: (b) async => b,
    );
    final brands = await loader.load(['OK', 'NOLOGO', 'BAD']);
    expect(brands.keys, ['OK', 'NOLOGO']);
    expect(brands['OK']!.logo, isNotNull);
    expect(brands['NOLOGO']!.name, 'Netflix');
    expect(brands['NOLOGO']!.logo, isNull);
  });
}
