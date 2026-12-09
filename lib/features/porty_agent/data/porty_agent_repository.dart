import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agenda_contract.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

sealed class PortyAgentFailure implements Exception {
  const PortyAgentFailure();
}

/// Sin sesión o sin Supabase.
class PortyAgentUnavailable extends PortyAgentFailure {
  const PortyAgentUnavailable();
}

/// La base rechazó o no contestó.
class PortyAgentRequestFailed extends PortyAgentFailure {
  const PortyAgentRequestFailed();
}

/// Tope de pedidos activos del plan (`porty_schedule_limit_reached`): la
/// pantalla ofrece el paywall (`PaywallSource.followupLimit`).
class PortyAgentLimitReached extends PortyAgentFailure {
  const PortyAgentLimitReached();
}

/// El flag `porty_followups` está apagado para este usuario
/// (`porty_followups_disabled`).
class PortyAgentDisabled extends PortyAgentFailure {
  const PortyAgentDisabled();
}

/// El flag `porty_heartbeat` está apagado para este usuario
/// (`porty_heartbeat_disabled`).
class PortyHeartbeatDisabled extends PortyAgentFailure {
  const PortyHeartbeatDisabled();
}

/// El plan no incluye el heartbeat (`PlanFeature.portyHeartbeat`): la
/// pantalla ofrece el paywall (`PaywallSource.heartbeat`).
class PortyHeartbeatLocked extends PortyAgentFailure {
  const PortyHeartbeatLocked();
}

/// Tope fijo de ítems vigilados (`porty_watch_limit_reached`). Sin paywall.
class PortyWatchLimitReached extends PortyAgentFailure {
  const PortyWatchLimitReached([
    this.limit = PortyAgendaContract.maxWatchItems,
  ]);
  final int limit;
}

/// `porty_watch_invalid`: [reason] es la pista del servidor
/// (`invalid_threshold`, `ticker_required`, `goal_not_found`...).
class PortyWatchInvalid extends PortyAgentFailure {
  const PortyWatchInvalid(this.reason);
  final String? reason;
}

/// Ya vigila lo mismo (mismo `check_kind` y `params`).
class PortyWatchAlreadyExists extends PortyAgentFailure {
  const PortyWatchAlreadyExists();
}

/// Los pedidos agendados (`porty_schedules`) y los mensajes de Porty
/// (`porty_messages`). RLS: cada usuario lo suyo; los mensajes solo se
/// leen y se marcan por RPC.
///
/// API para quien crea pedidos desde otro lado (el chat): [createSchedule],
/// [pauseSchedule], [resumeSchedule], [cancelSchedule], [listSchedules]. Las
/// fallas son [PortyAgentFailure]: `limitReached` y `disabled` se distinguen
/// del resto.
class PortyAgentRepository {
  PortyAgentRepository({
    required SupabaseClient? Function() client,
    String? Function()? userId,
    DateTime Function()? clock,
  }) : _client = client,
       _userId = userId,
       _clock = clock ?? DateTime.now;

  final SupabaseClient? Function() _client;
  final String? Function()? _userId;
  final DateTime Function() _clock;

  /// Cuántos mensajes se traen para la bandeja.
  static const messagesPageSize = 30;

  SupabaseClient? get _signedIn {
    final client = _client();
    if (client == null) return null;
    final id = _userId != null ? _userId() : client.auth.currentUser?.id;
    return id == null ? null : client;
  }

  /// Pedidos activos, pausados o fallidos; los más nuevos primero. Sin
  /// sesión, nada.
  Future<List<PortySchedule>> listSchedules() async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final rows = await client
          .from(PortyAgendaContract.schedulesTable)
          .select()
          .inFilter('status', PortyAgendaContract.listedStatuses)
          .order('created_at', ascending: false);
      return [
        for (final r in rows)
          if (PortySchedule.fromRow(Map<String, dynamic>.from(r)) case final s?)
            s,
      ];
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  /// Crea el pedido. El servidor pone el tope por plan y el flag:
  /// [PortyAgentLimitReached] / [PortyAgentDisabled].
  Future<PortySchedule> createSchedule(PortyScheduleDraft draft) async {
    final client = _signedIn;
    if (client == null) throw const PortyAgentUnavailable();
    try {
      final row = await client.rpc(
        PortyAgendaContract.createScheduleRpc,
        params: {'p': draft.toRow()},
      );
      final saved = PortySchedule.fromRow(
        Map<String, dynamic>.from(row as Map),
      );
      if (saved != null) return saved;
    } on PostgrestException catch (e) {
      throw _map(e);
    } catch (_) {
      // Falla de red.
    }
    throw const PortyAgentRequestFailed();
  }

  Future<void> pauseSchedule(String id) => _setStatus(id, 'pause');

  /// Reanuda (de pausa o fallido): el servidor vuelve a chequear tope y
  /// plan. Con el plan al tope, [PortyAgentLimitReached].
  Future<void> resumeSchedule(String id) => _setStatus(id, 'resume');

  /// Lo cancela (queda registrado, no se lista).
  Future<void> cancelSchedule(String id) => _setStatus(id, 'cancel');

  /// Lo borra del todo ("Borrar" en la pantalla; también el inverso de
  /// "crear" para deshacer).
  Future<void> deleteSchedule(String id) async {
    final client = _signedIn;
    if (client == null) throw const PortyAgentUnavailable();
    try {
      await client
          .from(PortyAgendaContract.schedulesTable)
          .delete()
          .eq('id', id);
    } on PostgrestException catch (e) {
      throw _map(e);
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  /// Cambia la hora (`HH:mm`, hora del usuario); el servidor recalcula.
  Future<void> setLocalTime(String id, String localTime) =>
      _rpc(PortyAgendaContract.updateScheduleRpc, {
        'p_id': id,
        'p': {'local_time': localTime},
      });

  Future<void> _setStatus(String id, String action) =>
      _rpc(PortyAgendaContract.setStatusRpc, {'p_id': id, 'p_action': action});

  Future<void> _rpc(String fn, Map<String, Object?> params) async {
    final client = _signedIn;
    if (client == null) throw const PortyAgentUnavailable();
    try {
      await client.rpc(fn, params: params);
    } on PostgrestException catch (e) {
      throw _map(e);
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  /// Mensajes sin sacar de la bandeja ni vencer, los más nuevos primero.
  Future<List<PortyMessage>> listMessages({
    int limit = messagesPageSize,
  }) async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final rows = await client
          .from(PortyAgendaContract.messagesTable)
          .select(PortyAgendaContract.messageColumns)
          .isFilter('dismissed_at', null)
          .gt('expires_at', _clock().toUtc().toIso8601String())
          .order('created_at', ascending: false)
          .limit(limit);
      return [
        for (final r in rows)
          if (PortyMessage.fromRow(Map<String, dynamic>.from(r)) case final m?)
            m,
      ];
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  /// Un mensaje por id (viene de un push). `null` si no existe o venció.
  Future<PortyMessage?> getMessage(String id) async {
    final client = _signedIn;
    if (client == null) throw const PortyAgentUnavailable();
    try {
      final row =
          await client
              .from(PortyAgendaContract.messagesTable)
              .select(PortyAgendaContract.messageColumns)
              .eq('id', id)
              .maybeSingle();
      return row == null
          ? null
          : PortyMessage.fromRow(Map<String, dynamic>.from(row));
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  Future<void> markMessage(String id, PortyMessageAction action) async {
    final client = _signedIn;
    if (client == null) throw const PortyAgentUnavailable();
    try {
      await client.rpc(
        PortyAgendaContract.markMessageRpc,
        params: {'p_id': id, 'p_action': action.wire},
      );
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  // --- Lo que Porty vigila (F4b) ---

  /// Los ítems, los más viejos primero (los sembrados arriba). Sin sesión,
  /// nada. Columnas explícitas: `last_signal` y `params_key` no tienen grant.
  Future<List<PortyWatchItem>> listWatchItems() async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final rows = await client
          .from(PortyAgendaContract.watchTable)
          .select(PortyAgendaContract.watchColumns)
          .order('created_at', ascending: true);
      return [
        for (final r in rows)
          if (PortyWatchItem.fromRow(Map<String, dynamic>.from(r))
              case final i?)
            i,
      ];
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  /// Alta directa. [PortyHeartbeatDisabled], [PortyWatchLimitReached],
  /// [PortyWatchInvalid] o [PortyWatchAlreadyExists].
  Future<PortyWatchItem> addWatchItem(PortyWatchDraft draft) async {
    final client = _signedIn;
    if (client == null) throw const PortyAgentUnavailable();
    try {
      final row =
          await client
              .from(PortyAgendaContract.watchTable)
              .insert(draft.toRow())
              .select(PortyAgendaContract.watchColumns)
              .single();
      final saved = PortyWatchItem.fromRow(Map<String, dynamic>.from(row));
      if (saved != null) return saved;
    } on PostgrestException catch (e) {
      throw _mapWatch(e);
    } catch (_) {
      // Falla de red.
    }
    throw const PortyAgentRequestFailed();
  }

  Future<void> removeWatchItem(String id) =>
      _watchWrite((t) => t.delete().eq('id', id));

  /// Prende o apaga un ítem (solo `enabled` y `cooldown_days` se editan).
  Future<void> setWatchEnabled(String id, bool enabled) =>
      _watchWrite((t) => t.update({'enabled': enabled}).eq('id', id));

  Future<void> _watchWrite(
    Future<void> Function(SupabaseQueryBuilder table) call,
  ) async {
    final client = _signedIn;
    if (client == null) throw const PortyAgentUnavailable();
    try {
      await call(client.from(PortyAgendaContract.watchTable));
    } on PostgrestException catch (e) {
      throw _mapWatch(e);
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  PortyAgentFailure _mapWatch(PostgrestException e) {
    final text = '${e.message} ${e.details ?? ''} ${e.hint ?? ''}';
    if (e.code == PortyAgendaContract.uniqueViolationCode) {
      return const PortyWatchAlreadyExists();
    }
    if (text.contains(PortyAgendaContract.heartbeatDisabledError)) {
      return const PortyHeartbeatDisabled();
    }
    if (text.contains(PortyAgendaContract.watchLimitError)) {
      return PortyWatchLimitReached(_limitFrom(e.details));
    }
    if (text.contains(PortyAgendaContract.watchInvalidError)) {
      final hint = e.hint?.trim();
      return PortyWatchInvalid(hint == null || hint.isEmpty ? null : hint);
    }
    return const PortyAgentRequestFailed();
  }

  static int _limitFrom(Object? details) {
    try {
      final v = details is String ? jsonDecode(details) : details;
      final n = v is Map ? v['limit'] : null;
      if (n is num && n > 0) return n.toInt();
    } catch (_) {}
    return PortyAgendaContract.maxWatchItems;
  }

  PortyAgentFailure _map(PostgrestException e) {
    final text = '${e.message} ${e.details ?? ''} ${e.hint ?? ''}';
    if (text.contains(PortyAgendaContract.limitReachedError)) {
      return const PortyAgentLimitReached();
    }
    if (text.contains(PortyAgendaContract.disabledError)) {
      return const PortyAgentDisabled();
    }
    return const PortyAgentRequestFailed();
  }
}

final portyAgentRepositoryProvider = Provider<PortyAgentRepository>(
  (ref) => PortyAgentRepository(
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
