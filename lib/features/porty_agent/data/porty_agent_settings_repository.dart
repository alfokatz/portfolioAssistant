import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

sealed class PortyAgentSettingsFailure implements Exception {
  const PortyAgentSettingsFailure();
}

/// Sin sesión o sin Supabase.
class PortyAgentSettingsUnavailable extends PortyAgentSettingsFailure {
  const PortyAgentSettingsUnavailable();
}

/// La base rechazó o no contestó.
class PortyAgentSettingsRequestFailed extends PortyAgentSettingsFailure {
  const PortyAgentSettingsRequestFailed();
}

/// `porty_agent_settings` en Supabase (RLS: cada usuario la suya). Una fila
/// por usuario; se crea al primer upsert (la base pone los defaults).
class PortyAgentSettingsRepository {
  PortyAgentSettingsRepository({
    required SupabaseClient? Function() client,
    String? Function()? userId,
    DateTime Function()? clock,
  }) : _client = client,
       _userId = userId,
       _clock = clock ?? DateTime.now;

  final SupabaseClient? Function() _client;
  final String? Function()? _userId;
  final DateTime Function() _clock;

  static const _table = 'porty_agent_settings';

  SupabaseClient? get _signedIn {
    final client = _client();
    if (client == null) return null;
    final id = _userId != null ? _userId() : client.auth.currentUser?.id;
    return id == null ? null : client;
  }

  String get _uid => _userId?.call() ?? _client()!.auth.currentUser!.id;

  /// La fila del usuario; `null` sin sesión o si todavía no existe.
  Future<PortyAgentSettings?> fetch() async {
    final client = _signedIn;
    if (client == null) return null;
    try {
      final row = await client.from(_table).select().eq('user_id', _uid).maybeSingle();
      return row == null
          ? null
          : PortyAgentSettings.fromRow(Map<String, dynamic>.from(row));
    } catch (_) {
      // PostgrestException o falla de red.
      throw const PortyAgentSettingsRequestFailed();
    }
  }

  /// La app la llama al abrir: el servidor agenda los avisos en la hora
  /// local del usuario.
  Future<void> syncTimezone(String timezone) => _upsert({'timezone': timezone});

  /// El idioma de la app ('es' | 'en'): en ese escribe el servidor.
  Future<void> setLanguage(String code) => _upsert({'language': code});

  Future<void> setRememberConversations(bool value) =>
      _upsert({'remember_conversations': value});

  /// El usuario tocó "Entendido" en el aviso de primer uso (S1/S7). Hasta
  /// acá el servidor no recibe nada.
  Future<void> acknowledgeRememberNotice({
    int version = PortyAgentSettings.currentRememberNoticeVersion,
  }) => _upsert({
    'remember_notice_version': version,
    'remember_notice_at': _clock().toUtc().toIso8601String(),
  });

  /// El permiso de OpenAI: las tareas del servidor no llaman al modelo sin él.
  Future<void> setAiConsent(bool value) => _upsert({'ai_consent': value});

  Future<void> setHeartbeatEnabled(bool value) =>
      _upsert({'heartbeat_enabled': value});

  Future<void> setProactivePush(bool value) =>
      _upsert({'proactive_push': value});

  /// Estilo de respuesta. Siempre manda las **cuatro** columnas: con todas en
  /// `null` vuelve a "que decida Porty". No manda `style_source` ni
  /// `style_updated_at`: los fija el servidor (trigger).
  Future<void> setStyle({
    PortyAnswerLength? length,
    PortyAnswerLevel? level,
    PortyAnswerTone? tone,
    String? notes,
  }) {
    final trimmed = notes?.trim();
    return _upsert({
      'answer_length': length?.wire,
      'answer_level': level?.wire,
      'answer_tone': tone?.wire,
      'style_notes':
          trimmed == null || trimmed.isEmpty
              ? null
              : (trimmed.length > PortyAgentSettings.maxStyleNotes
                  ? trimmed.substring(0, PortyAgentSettings.maxStyleNotes)
                  : trimmed),
    });
  }

  /// Upsert parcial: solo las columnas que se pasan (el resto queda como
  /// está o toma el default de la base).
  Future<void> _upsert(Map<String, Object?> changes) async {
    final client = _signedIn;
    if (client == null) throw const PortyAgentSettingsUnavailable();
    try {
      await client.from(_table).upsert({
        'user_id': _uid,
        ...changes,
        'updated_at': _clock().toUtc().toIso8601String(),
      }, onConflict: 'user_id');
    } catch (_) {
      // PostgrestException o falla de red.
      throw const PortyAgentSettingsRequestFailed();
    }
  }
}

final portyAgentSettingsRepositoryProvider =
    Provider<PortyAgentSettingsRepository>(
      (ref) => PortyAgentSettingsRepository(
        // Sin Supabase inicializado (tests de otras pantallas): sin sesión.
        client: () {
          try {
            return ref.read(supabaseClientProvider);
          } catch (_) {
            return null;
          }
        },
      ),
    );
