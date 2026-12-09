// Recorre los casos compartidos de limpieza de datos personales
// (supabase/functions/tests/fixtures/porty_pii_cases.json, los mismos que usa
// el test de Deno de `porty-episode`) contra la limpieza local de la app
// (PortyPiiScrubber, que no es de este test: solo se lee).
// Correr con: flutter test test/features/porty_memory/porty_pii_cases_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/utils/pii_scrubber.dart';

/// El scrubber de la app usa otros marcadores que el servidor: se
/// normalizan a los del fixture para comparar.
const _markers = {
  '[mail]': '[email]',
  '[cuenta]': '[account]',
  '[documento]': '[id]',
  '[teléfono]': '[phone]',
  '[tarjeta]': '[card]',
};

String _normalize(String text) {
  var out = text;
  _markers.forEach((local, server) => out = out.replaceAll(local, server));
  return out;
}

/// Casos donde la limpieza de la app todavía NO coincide con la del
/// servidor. El test exige que sigan fallando: si alguien arregla el
/// scrubber, el test avisa que hay que sacar el caso de esta lista.
/// Se reportaron al dueño del scrubber (porty-assistant-dev).
const _knownGaps = <String>{
  // "my phone: 5551234567": sin separadores no lo toma como teléfono.
  'teléfono en inglés',
  // "CVU 0000 0031 0000 0123 4567 89": lo tapa como tarjeta y deja 6 dígitos.
  'CVU con espacios',
  // "mi DNI es 12.345.678": el patrón exige la palabra pegada al número.
  'DNI con puntos',
  // "Cuit 20-12345678-9": el servidor valida el dígito verificador y la app no.
  'CUIT con dígito verificador inválido',
};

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
        final out = _normalize(PortyPiiScrubber.clean(c['input'] as String));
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
