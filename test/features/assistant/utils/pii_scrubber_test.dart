// Limpieza local de datos personales antes de mandar una muestra.
// Correr: flutter test test/features/assistant/utils/pii_scrubber_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/utils/pii_scrubber.dart';

void main() {
  group('PortyPiiScrubber.clean', () {
    test('hides mails, accounts, documents, cards and phones', () {
      expect(PortyPiiScrubber.clean('escribime a ana.perez@mail.com'), 'escribime a [email]');
      expect(PortyPiiScrubber.clean('CBU 0170099220000067797370 ok'), 'CBU [account] ok');
      expect(PortyPiiScrubber.clean('mi CUIT es 20-12345678-6'), 'mi CUIT es [id]');
      expect(PortyPiiScrubber.clean('DNI 30.123.456'), 'DNI [id]');
      expect(PortyPiiScrubber.clean('tarjeta 4111 1111 1111 1111'), 'tarjeta [card]');
      expect(PortyPiiScrubber.clean('llamame al +54 9 11 5555-1234'), 'llamame al [phone]');
      expect(PortyPiiScrubber.clean('11 5555 1234'), '[phone]');
    });

    test('closes the gaps found against the shared cases', () {
      expect(PortyPiiScrubber.clean('my phone: 5551234567'), 'my phone: [phone]');
      expect(
        PortyPiiScrubber.clean('CVU 0000 0031 0000 0123 4567 89'),
        'CVU [account]',
      );
      expect(PortyPiiScrubber.clean('mi DNI es 12.345.678'), 'mi DNI es [id]');
      // Dígito verificador inválido: no es un CUIT, no se toca.
      const invalid = 'Cuit 20-12345678-9 no es válido';
      expect(PortyPiiScrubber.clean(invalid), invalid);
    });

    test('keeps year periods and ISO dates', () {
      const text = 'Entre 2025-2026 y el 2024-12-09 aporto 5000 por mes';
      expect(PortyPiiScrubber.clean(text), text);
    });

    test('leaves money, percentages and prices alone', () {
      const text = 'Tu cartera vale US\$ 12.450,30, subió 3,2 % y MELI cerró a 1720.5';
      expect(PortyPiiScrubber.clean(text), text);
    });
  });
}
