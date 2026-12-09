import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

sealed class PortyActivityFailure implements Exception {
  const PortyActivityFailure();
}

/// Sin sesión o sin Supabase.
class PortyActivityUnavailable extends PortyActivityFailure {
  const PortyActivityUnavailable();
}

/// La base rechazó o no contestó.
class PortyActivityRequestFailed extends PortyActivityFailure {
  const PortyActivityRequestFailed();
}

/// `porty_actions` en Supabase: el registro de lo que Porty hizo. RLS: cada
/// usuario ve e inserta lo suyo; no hay update ni delete directos (el estado
/// cambia por `porty_action_mark_undone`).
class PortyActivityRepository {
  PortyActivityRepository({
    required SupabaseClient? Function() client,
    String? Function()? userId,
  }) : _client = client,
       _userId = userId;

  final SupabaseClient? Function() _client;
  final String? Function()? _userId;

  static const _table = 'porty_actions';
  static const _view = 'porty_activity';

  /// Columnas de la vista que usa la app (nunca `select()` a secas).
  static const _viewColumns =
      'id, at, source, kind, label_key, label_args, status, reason, '
      'undoable, undo_until';

  /// Cuántas se traen (la retención es de 365 días).
  static const pageSize = 100;

  SupabaseClient? get _signedIn {
    final client = _client();
    if (client == null) return null;
    final id = _userId != null ? _userId() : client.auth.currentUser?.id;
    return id == null ? null : client;
  }

  /// Las más recientes primero. Sin sesión, nada.
  Future<List<PortyActionRecord>> list({int limit = pageSize}) async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final rows = await client
          .from(_table)
          .select()
          .order('created_at', ascending: false)
          .limit(limit);
      return [
        for (final r in rows)
          PortyActionRecord.fromRow(Map<String, dynamic>.from(r)),
      ].whereType<PortyActionRecord>().toList();
    } catch (_) {
      // PostgrestException o falla de red.
      throw const PortyActivityRequestFailed();
    }
  }

  /// Lo que Porty hizo: acciones del chat y corridas de fondo juntas, de la
  /// vista `porty_activity` (RLS filtra por usuario). Las más recientes
  /// primero. Sin sesión, nada.
  Future<List<PortyActivityItem>> listActivity({int limit = pageSize}) async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final rows = await client
          .from(_view)
          .select(_viewColumns)
          .order('at', ascending: false)
          .limit(limit);
      return [
        for (final r in rows)
          PortyActivityItem.fromRow(Map<String, dynamic>.from(r)),
      ].whereType<PortyActivityItem>().toList();
    } catch (_) {
      throw const PortyActivityRequestFailed();
    }
  }

  /// La acción completa (con su inverso) para deshacerla desde la lista, que
  /// solo trae la vista. `null` si no está.
  Future<PortyActionRecord?> actionById(String id) async {
    final client = _signedIn;
    if (client == null) throw const PortyActivityUnavailable();
    try {
      final row = await client.from(_table).select().eq('id', id).maybeSingle();
      return row == null
          ? null
          : PortyActionRecord.fromRow(Map<String, dynamic>.from(row));
    } catch (_) {
      throw const PortyActivityRequestFailed();
    }
  }

  /// Registra una acción ya ejecutada. Es idempotente por `proposal_id`:
  /// si ya estaba (un reintento), devuelve la que existe.
  Future<PortyActionRecord> insert(PortyActionDraft draft) async {
    final client = _signedIn;
    if (client == null) throw const PortyActivityUnavailable();
    try {
      final row =
          await client.from(_table).insert(draft.toJson()).select().single();
      final record = PortyActionRecord.fromRow(Map<String, dynamic>.from(row));
      if (record != null) return record;
    } on PostgrestException catch (e) {
      // unique (user_id, proposal_id): ya se registró.
      if (e.code == '23505') {
        final existing = await _byProposal(client, draft.proposalId);
        if (existing != null) return existing;
      }
    } catch (_) {
      // Falla de red.
    }
    throw const PortyActivityRequestFailed();
  }

  Future<PortyActionRecord?> _byProposal(
    SupabaseClient client,
    String proposalId,
  ) async {
    try {
      final row =
          await client
              .from(_table)
              .select()
              .eq('proposal_id', proposalId)
              .maybeSingle();
      return row == null
          ? null
          : PortyActionRecord.fromRow(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }

  /// Anota cómo terminó el deshacer: `ok` = quedó deshecha; `false` =
  /// `undo_failed` (ya no se ofrece de nuevo). La base solo lo acepta sobre
  /// filas propias vigentes y dentro de la ventana.
  Future<void> markUndone(String id, {required bool ok}) async {
    final client = _signedIn;
    if (client == null) throw const PortyActivityUnavailable();
    try {
      await client.rpc(
        'porty_action_mark_undone',
        params: {'p_id': id, 'p_ok': ok},
      );
    } catch (_) {
      // PostgrestException o falla de red.
      throw const PortyActivityRequestFailed();
    }
  }
}

final portyActivityRepositoryProvider = Provider<PortyActivityRepository>(
  (ref) => PortyActivityRepository(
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
