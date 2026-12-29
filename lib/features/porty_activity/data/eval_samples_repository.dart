import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_eval_sample.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

sealed class EvalSamplesFailure implements Exception {
  const EvalSamplesFailure();
}

/// Sin sesión o sin Supabase.
class EvalSamplesUnavailable extends EvalSamplesFailure {
  const EvalSamplesUnavailable();
}

/// La base rechazó o no contestó.
class EvalSamplesRequestFailed extends EvalSamplesFailure {
  const EvalSamplesRequestFailed();
}

/// `porty_eval_samples` en Supabase, solo las que el usuario mandó
/// (`source = 'chat_consented'`). RLS: insert, select y delete propios;
/// retención de 90 días. Subir una muestra **solo** se hace cuando el usuario
/// elige un motivo de "No era eso", con el aviso a la vista.
class EvalSamplesRepository {
  EvalSamplesRepository({
    required SupabaseClient? Function() client,
    String? Function()? userId,
  }) : _client = client,
       _userId = userId;

  final SupabaseClient? Function() _client;
  final String? Function()? _userId;

  static const _table = 'porty_eval_samples';
  static const _source = 'chat_consented';

  String? get _uid =>
      _userId != null ? _userId() : _client()?.auth.currentUser?.id;

  SupabaseClient? get _signedIn {
    final client = _client();
    return client == null || _uid == null ? null : client;
  }

  /// Las que mandó, las más recientes primero. Sin sesión, nada.
  Future<List<PortyEvalSample>> list() async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final rows = await client
          .from(_table)
          .select(
            'id, turn_id, language, question, answer, reason, '
            'consent_version, consented_at, created_at',
          )
          .eq('source', _source)
          .order('created_at', ascending: false);
      return [
        for (final r in rows) PortyEvalSample.fromRow(Map<String, dynamic>.from(r)),
      ].whereType<PortyEvalSample>().toList();
    } catch (_) {
      // PostgrestException o falla de red.
      throw const EvalSamplesRequestFailed();
    }
  }

  /// Sube la muestra consentida. El borrador ya trae versión y fecha del
  /// consentimiento.
  Future<void> submit(PortyEvalSampleDraft draft) async {
    final client = _signedIn;
    if (client == null) throw const EvalSamplesUnavailable();
    try {
      await client.from(_table).insert(draft.toJson(_uid!));
    } on PostgrestException catch (e) {
      // Ya estaba (único por turno): llegó en un intento anterior.
      if (e.code == '23505') return;
      throw const EvalSamplesRequestFailed();
    } catch (_) {
      // PostgrestException o falla de red.
      throw const EvalSamplesRequestFailed();
    }
  }

  Future<void> delete(String id) async {
    final client = _signedIn;
    if (client == null) throw const EvalSamplesUnavailable();
    try {
      await client.from(_table).delete().eq('id', id).eq('source', _source);
    } catch (_) {
      // PostgrestException o falla de red.
      throw const EvalSamplesRequestFailed();
    }
  }

  /// "Deshacer" debajo de la respuesta: borra la de ese turno.
  Future<void> deleteTurn(String turnId) async {
    final client = _signedIn;
    if (client == null) throw const EvalSamplesUnavailable();
    try {
      await client
          .from(_table)
          .delete()
          .eq('turn_id', turnId)
          .eq('source', _source);
    } catch (_) {
      // PostgrestException o falla de red.
      throw const EvalSamplesRequestFailed();
    }
  }

  Future<void> deleteAll() async {
    final client = _signedIn;
    if (client == null) throw const EvalSamplesUnavailable();
    try {
      await client
          .from(_table)
          .delete()
          .eq('user_id', _uid!)
          .eq('source', _source);
    } catch (_) {
      // PostgrestException o falla de red.
      throw const EvalSamplesRequestFailed();
    }
  }
}

final evalSamplesRepositoryProvider = Provider<EvalSamplesRepository>(
  (ref) => EvalSamplesRepository(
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
