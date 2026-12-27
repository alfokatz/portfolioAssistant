import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/ai_consent/providers/ai_consent_provider.dart';

/// El permiso de OpenAI ya decidido, para tests que no lo prueban.
Override aiConsentOverride([AiConsent value = AiConsent.granted]) =>
    aiConsentProvider.overrideWith((ref) {
      final notifier = AiConsentNotifier(userId: 'user');
      if (value == AiConsent.granted) notifier.grant();
      if (value == AiConsent.declined) notifier.decline();
      return notifier;
    });
