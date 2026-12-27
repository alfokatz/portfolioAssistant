import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/config/legal/legal_links.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';

void main() {
  tearDown(() => AppLanguage.set('es'));

  test('the legal pages open in the language of the app', () {
    AppLanguage.set('en');
    expect(LegalLinks.terms, 'https://portyassistant.com/en/app/terms');
    expect(LegalLinks.privacy, 'https://portyassistant.com/en/app/privacy');

    AppLanguage.set('es');
    expect(LegalLinks.terms, 'https://portyassistant.com/app/terminos');
    expect(LegalLinks.privacy, 'https://portyassistant.com/app/privacidad');
  });
}
