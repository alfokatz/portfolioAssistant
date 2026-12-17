// Textos de la tanda 3a (rayos X, dividendos, simulación, "qué se publicó",
// aviso de importación): palabras que no pueden aparecer (O1/T5) y mismos
// {placeholders} en español e inglés.
// Correr: flutter test test/branding/ola3a_texts_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, String> _load(String file) =>
    (jsonDecode(File('assets/translations/$file.json').readAsStringSync())
            as Map<String, dynamic>)
        .map((k, v) => MapEntry(k, '$v'));

bool _isOla3a(String key) =>
    key.startsWith('xray_') ||
    key.startsWith('costs_') ||
    key.startsWith('why_moved_') ||
    key.startsWith('sim_') ||
    key.startsWith('div_') ||
    key.startsWith('import_ai_notice') ||
    key.startsWith('import_chat_') ||
    key == 'push_big_move' ||
    key == 'next_step_ask_dividends' ||
    key == 'next_step_ask_dividends_chip' ||
    key == 'assistant_advice_disclaimer';

Set<String> _placeholders(String text) => {
  for (final m in RegExp(r'\{(\w+)\}').allMatches(text)) m.group(1)!,
};

void main() {
  final es = _load('es-ES');
  final en = _load('en-US');
  final keys = es.keys.where(_isOla3a).toList();

  test('the batch keys exist in both languages', () {
    expect(keys.length, greaterThan(60));
    expect(en.keys.where(_isOla3a).toSet(), keys.toSet());
  });

  test(
    'no batch text says "real", "de verdad", passive income or "se hace cargo"',
    () {
      final banned = RegExp(
        r'\breal(es)?\b|de verdad|ingreso pasivo|passive income|se hace cargo|\breal\b',
        caseSensitive: false,
      );
      final offenders = [
        for (final k in keys)
          if (banned.hasMatch(es[k]!) || banned.hasMatch(en[k]!)) k,
      ];
      expect(offenders, isEmpty);
    },
  );

  test('batch texts keep the same placeholders in es and en', () {
    for (final k in keys) {
      expect(_placeholders(es[k]!), _placeholders(en[k]!), reason: k);
    }
  });

  test('the advice disclaimer no longer says "sugerencia"', () {
    expect(es['assistant_advice_disclaimer'], isNot(contains('ugerencia')));
    expect(en['assistant_advice_disclaimer'], isNot(contains('uggestion')));
  });

  test(
    'the import notice says OpenAI, 30 days and that we do not store it',
    () {
      expect(
        es['import_ai_notice'],
        allOf(contains('OpenAI'), contains('30 días')),
      );
      expect(
        en['import_ai_notice'],
        allOf(contains('OpenAI'), contains('30 days')),
      );
      expect(
        es['import_intro_point_privacy'],
        isNot(contains('No guardo el archivo')),
      );
    },
  );
}
