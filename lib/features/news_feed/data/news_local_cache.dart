import 'dart:convert';

import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lo último que mostró Noticias, guardado en el teléfono: el feed (la
/// respuesta cruda del servidor) y los resúmenes de Porty ya leídos. Sirve
/// para abrir la pestaña con contenido al instante; lo nuevo se busca atrás.
///
/// La clave lleva el id del usuario: otra cuenta en el mismo teléfono nunca
/// ve las noticias (ni, por ellas, la cartera) de la anterior. Un dato roto
/// se ignora.
class NewsLocalCache {
  NewsLocalCache({
    required SharedPreferences? preferences,
    required String? userId,
    DateTime Function()? clock,
  }) : _prefs = preferences,
       _userId = userId,
       _clock = clock ?? DateTime.now;

  final SharedPreferences? _prefs;
  final String? _userId;
  final DateTime Function() _clock;

  static const _version = 1;

  /// Más viejo que esto no se muestra: el feed es de las últimas 48 h.
  static const maxFeedAge = Duration(hours: 48);

  /// Lo mismo que dura un resumen en el servidor.
  static const maxExplanationAge = Duration(days: 7);
  static const maxExplanations = 60;

  String _feedKey(String lang) => 'news_feed_v${_version}_${_userId}_$lang';
  String get _explainKey => 'news_explain_v${_version}_$_userId';

  bool _closed = false;

  /// Desde acá no lee ni escribe más (se cerró la sesión).
  void close() => _closed = true;

  bool get _off => _closed || _prefs == null || (_userId ?? '').isEmpty;

  /// El feed guardado en [lang], ya sin las notas vencidas; `null` si no hay.
  Map<String, Object?>? readFeed(String lang) {
    if (_off) return null;
    try {
      final raw = _prefs!.getString(_feedKey(lang));
      if (raw == null) return null;
      final json = (jsonDecode(raw) as Map).cast<String, Object?>();
      final at = DateTime.parse(json['saved_at']! as String);
      final now = _clock();
      if (now.difference(at) > maxFeedAge) return null;
      final body = (json['body']! as Map).cast<String, Object?>();
      final saved = body['mine'];
      final mine = freshNewsItems(saved, now);
      // Vencieron todas: no es "no hay noticias", es que hay que buscarlas.
      if (mine.isEmpty && saved is List && saved.isNotEmpty) return null;
      return {...body, 'mine': mine};
    } catch (_) {
      return null;
    }
  }

  void writeFeed(String lang, Map<String, Object?> body) {
    if (_off) return;
    try {
      _prefs!.setString(
        _feedKey(lang),
        jsonEncode({'saved_at': _clock().toIso8601String(), 'body': body}),
      );
    } catch (_) {}
  }

  Map<String, Object?> _explanations() {
    if (_off) return {};
    try {
      final raw = _prefs!.getString(_explainKey);
      if (raw == null) return {};
      return (jsonDecode(raw) as Map).cast<String, Object?>();
    } catch (_) {
      return {};
    }
  }

  static String _noteKey(String url, String lang) => '$lang|$url';

  bool _alive(Object? entry) {
    if (entry is! Map) return false;
    final at = DateTime.tryParse('${entry['at']}');
    return at != null && _clock().difference(at) <= maxExplanationAge;
  }

  NewsExplanation? readExplanation(String url, String lang) {
    final entry = _explanations()[_noteKey(url, lang)];
    return _alive(entry) ? NewsExplanation.tryParse(entry) : null;
  }

  /// Lo que pasó en cada nota de [urls], en pocas palabras (para el widget).
  Map<String, String> readShorts(Iterable<String> urls, String lang) {
    final all = _explanations();
    return {
      for (final url in urls)
        if (all[_noteKey(url, lang)] case final entry? when _alive(entry))
          if (NewsExplanation.tryParse(entry)?.short case final short?)
            url: short,
    };
  }

  void writeExplanation(String url, String lang, NewsExplanation value) {
    if (_off) return;
    try {
      final all = _explanations()..removeWhere((_, e) => !_alive(e));
      // El mapa guarda el orden de llegada: lo más viejo sale primero.
      all.remove(_noteKey(url, lang));
      while (all.length >= maxExplanations) {
        all.remove(all.keys.first);
      }
      all[_noteKey(url, lang)] = {
        'at': _clock().toIso8601String(),
        'status': 'ok',
        'summary': value.summary,
        'points': value.points,
        if (value.short != null) 'short': value.short,
      };
      _prefs!.setString(_explainKey, jsonEncode(all));
    } catch (_) {}
  }
}

/// Las notas de [raw] que todavía son actuales: prensa de las últimas 48 h y
/// comunicados de la SEC de 2 semanas (lo más viejo que manda el servidor).
List<Object?> freshNewsItems(Object? raw, DateTime now) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map)
        if (switch (DateTime.tryParse('${item['published_at']}')) {
          final at? =>
            now.difference(at) <=
                (item['source_kind'] == 'filing'
                    ? const Duration(days: 14)
                    : const Duration(hours: 48)),
          _ => true,
        })
          item,
];

/// Lo nuevo del servidor sin perder lo que ya se mostraba: si no pudo
/// consultar "lo tuyo" o todavía está buscando, quedan las notas de antes que
/// siguen siendo actuales. Si pudo consultar, manda lo nuevo (también cuando
/// no hay nada, y siempre que el plan no vea las notas).
Map<String, Object?> mergeNewsFeed(
  Map<String, Object?>? previous,
  Map<String, Object?> next,
  DateTime now,
) {
  if (previous == null || next['locked'] != null) return next;
  final mine = next['mine'] is List ? next['mine']! as List : const [];
  final status = next['mine_status'];
  final searching = next['searching'];
  final pending = {
    if (searching is Map && searching['tickers'] is List)
      for (final t in searching['tickers'] as List) '$t'.toUpperCase(),
  };
  final blank =
      mine.isEmpty && (status == 'unavailable' || status == 'searching');
  if (!blank && pending.isEmpty) return next;
  final urls = {
    for (final item in mine)
      if (item is Map) item['url'],
  };
  final kept = [
    for (final item in freshNewsItems(previous['mine'], now))
      if (item is Map && !urls.contains(item['url']))
        if (blank || pending.contains('${item['ticker']}'.toUpperCase())) item,
  ];
  if (kept.isEmpty) return next;
  return {
    ...next,
    'mine': [...mine, ...kept],
    'mine_status': 'ok',
  };
}

/// ¿Vale la pena guardar este feed? No uno a medio buscar ni uno que no se
/// pudo consultar: pisaría el último bueno.
bool isKeepableNewsFeed(Map<String, Object?> body) {
  if (body['locked'] != null) return true;
  final mine = body['mine'];
  if (mine is List && mine.isNotEmpty) return true;
  return body['mine_status'] == 'empty' && body['searching'] == null;
}
