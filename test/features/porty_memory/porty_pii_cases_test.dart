// Recorre los casos compartidos de limpieza de datos personales
// (supabase/functions/tests/fixtures/porty_pii_cases.json, los mismos que usa
// el test de Deno de `porty-episode`) contra la limpieza local de la app
// (PortyPiiScrubber, que no es de este test: solo se lee). Mismos marcadores
// que el servidor: [email] [phone] [account] [id] [card].
// Correr con: flutter test test/features/porty_memory/porty_pii_cases_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/utils/pii_scrubber.dart';

/// Casos donde la limpieza de la app todavía NO coincide con la del
/// servidor. El test exige que sigan fallando: si alguien arregla el
/// scrubber, el test avisa que hay que sacar el caso de esta lista. Hoy no
/// queda ninguno: el scrubber de la app es el port de `pii.ts` y usa los
/// mismos marcadores.
const _knownGaps = <String>{};

void main() {
  final fixture =
      jsonDecode(
            File(
              'supabase/functions/tests/fixtures/porty_pii_cases.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final scrub = (fixture['scrub'] as List).cast<Map<String, dynamic>>();
  final untouched = (fixture['untouched'] as List).cast<Map<String, dynamic>>();

  test('the fixture has cases', () {
    expect(scrub, isNotEmpty);
    expect(untouched, isNotEmpty);
  });

  group('PortyPiiScrubber against the shared cases', () {
    for (final c in scrub) {
      final name = c['name'] as String;
      test('scrubs: $name', () {
        final out = PortyPiiScrubber.clean(c['input'] as String);
        final matches = out == c['expected'];
        if (_knownGaps.contains(name)) {
          expect(matches, isFalse, reason: 'ya coincide: sacalo de _knownGaps');
        } else {
          expect(out, c['expected']);
        }
      });
    }

    for (final c in untouched) {
      final name = c['name'] as String;
      test('leaves untouched: $name', () {
        final input = c['input'] as String;
        final out = PortyPiiScrubber.clean(input);
        if (_knownGaps.contains(name)) {
          expect(
            out,
            isNot(input),
            reason: 'ya coincide: sacalo de _knownGaps',
          );
        } else {
          expect(out, input);
        }
      });
    }
  });
}
