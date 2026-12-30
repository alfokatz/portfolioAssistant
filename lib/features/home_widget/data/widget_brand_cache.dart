import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:portfolio_assistant/domain/entities/company_brand.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_brand.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nombres y logos chicos de las posiciones que nombra el widget, en las
/// preferencias PRIVADAS de la app: el refresco de fondo los reusa sin red.
/// Se borra al cerrar sesión.
class WidgetBrandCache {
  const WidgetBrandCache(this._prefs);

  static const key = 'widget_brands_v1';

  /// Un logo casi no cambia; lo que faltó se vuelve a intentar pronto.
  static const ttl = Duration(days: 30);
  static const missingTtl = Duration(hours: 6);
  static const maxEntries = 40;

  final SharedPreferences _prefs;

  Map<String, Map<String, Object?>> _entries() {
    final raw = _prefs.getString(key);
    if (raw == null) return {};
    try {
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          if (e.value is Map)
            '${e.key}': (e.value as Map).cast<String, Object?>(),
      };
    } catch (_) {
      return {};
    }
  }

  /// Por ticker en mayúsculas.
  Map<String, WidgetBrand> read() => {
    for (final e in _entries().entries)
      e.key: WidgetBrand(
        name: e.value['name'] is String ? e.value['name']! as String : null,
        logo: e.value['logo'] is String ? e.value['logo']! as String : null,
      ),
  };

  /// Los de [tickers] que faltan o vencieron.
  List<String> missing(Iterable<String> tickers, DateTime now) {
    final entries = _entries();
    return [
      for (final t in {for (final t in tickers) t.toUpperCase()})
        if (!_fresh(entries[t], now)) t,
    ];
  }

  static bool _fresh(Map<String, Object?>? e, DateTime now) {
    final at = e?['at'];
    if (e == null || at is! int) return false;
    final complete = e['name'] != null && e['logo'] != null;
    final age = now.millisecondsSinceEpoch - at;
    return age >= 0 && age < (complete ? ttl : missingTtl).inMilliseconds;
  }

  Future<void> write(Map<String, WidgetBrand> brands, DateTime now) async {
    final entries = _entries();
    for (final e in brands.entries) {
      final previous = entries.remove(e.key);
      // Lo que se sabía no se pierde porque hoy falló la descarga.
      entries[e.key] = {
        'name': e.value.name ?? previous?['name'],
        'logo': e.value.logo ?? previous?['logo'],
        'at': now.millisecondsSinceEpoch,
      };
    }
    while (entries.length > maxEntries) {
      entries.remove(entries.keys.first);
    }
    await _prefs.setString(key, jsonEncode(entries));
  }

  Future<void> clear() => _prefs.remove(key);
}

/// Busca los nombres y logos que faltan. Es un adorno: nunca lanza.
class WidgetBrandLoader {
  WidgetBrandLoader({
    required this.loadBrand,
    required this.loadBytes,
    Future<Uint8List?> Function(Uint8List bytes)? shrink,
  }) : _shrink = shrink ?? shrinkLogo;

  final Future<CompanyBrand> Function(String ticker) loadBrand;
  final Future<Uint8List?> Function(String url) loadBytes;
  final Future<Uint8List?> Function(Uint8List bytes) _shrink;

  /// Lado del logo en píxeles (24 pt a 3x).
  static const logoPixels = 72;

  /// Un logo chico pesa ~5 KB; más que esto no entra al snapshot.
  static const maxLogoBytes = 16 * 1024;

  Future<Map<String, WidgetBrand>> load(List<String> tickers) async {
    final brands = await Future.wait([for (final t in tickers) _one(t)]);
    return {
      for (var i = 0; i < tickers.length; i++)
        if (brands[i] case final brand?) tickers[i]: brand,
    };
  }

  Future<WidgetBrand?> _one(String ticker) async {
    try {
      final brand = await loadBrand(ticker);
      return WidgetBrand(
        name: WidgetBrand.shortName(brand.name),
        logo: await _logo(brand.logoUrl),
      );
    } catch (_) {
      return null;
    }
  }

  Future<String?> _logo(String? url) async {
    if (url == null || !url.startsWith('https://')) return null;
    try {
      final bytes = await loadBytes(url);
      if (bytes == null || bytes.isEmpty) return null;
      final small = await _shrink(bytes);
      if (small == null || small.length > maxLogoBytes) return null;
      return base64Encode(small);
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> shrinkLogo(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: logoPixels,
    );
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    codec.dispose();
    return data?.buffer.asUint8List();
  }
}
