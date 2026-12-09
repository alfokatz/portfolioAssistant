// Limpieza local de datos personales antes de mandar una muestra.
// Correr: flutter test test/features/assistant/utils/pii_scrubber_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/utils/pii_scrubber.dart';

void main() {
  group('PortyPiiScrubber.clean', () {
    test('hides mails, accounts, documents, cards and phones', () {
      expect(PortyPiiScrubber.clean('escribime a ana.perez@mail.com'), 'escribime a [mail]');
      expect(PortyPiiScrubber.clean('CBU 0170099220000067797370 ok'), 'CBU [cuenta] ok');
      expect(PortyPiiScrubber.clean('mi CUIT es 20-12345678-3'), 'mi CUIT es [documento]');
      expect(PortyPiiScrubber.clean('DNI 30.123.456'), 'DNI [documento]');
      expect(PortyPiiScrubber.clean('tarjeta 4111 1111 1111 1111'), 'tarjeta [tarjeta]');
      expect(PortyPiiScrubber.clean('llamame al +54 9 11 5555-1234'), 'llamame al [teléfono]');
      expect(PortyPiiScrubber.clean('11 5555 1234'), '[teléfono]');
    });

    test('leaves money, percentages and prices alone', () {
      const text = 'Tu cartera vale US\$ 12.450,30, subió 3,2 % y MELI cerró a 1720.5';
      expect(PortyPiiScrubber.clean(text), text);
    });
  });
}
