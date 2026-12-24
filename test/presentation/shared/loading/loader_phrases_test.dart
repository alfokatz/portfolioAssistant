import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';

void main() {
  Map<String, dynamic> load(String file) =>
      jsonDecode(File('assets/translations/$file').readAsStringSync())
          as Map<String, dynamic>;

  test('every loader phrase is translated in Spanish and English', () {
    for (final file in ['es-ES.json', 'en-US.json']) {
      final strings = load(file);
      for (final set in LoaderPhrases.values) {
        expect(set.keys.length, greaterThanOrEqualTo(2), reason: set.name);
        for (final key in set.keys) {
          final value = strings[key];
          expect(value, isA<String>(), reason: '$key en $file');
          expect((value as String).trim(), isNotEmpty, reason: key);
        }
      }
    }
  });
}
