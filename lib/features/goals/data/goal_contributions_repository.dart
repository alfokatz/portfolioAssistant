import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Por qué falló una RPC de aportes (`message` de `P0001`).
enum GoalContributionFailureType {
  goalNotFound,
  futureDate,
  insufficientSavings,
  positionNotEligible,
  alreadyLogged,
  notFound,
  savingsChanged,
  limitReached,
  invalid,
  unavailable,
}

class GoalContributionFailure implements Exception {
  const GoalContributionFailure(this.type);

  final GoalContributionFailureType type;

  static GoalContributionFailureType parse(String message) {
    for (final entry in _byMessage.entries) {
      if (message.contains(entry.key)) return entry.value;
    }
    return GoalContributionFailureType.unavailable;
  }

  static const _byMessage = {
    'goal_not_found': GoalContributionFailureType.goalNotFound,
    'future_date': GoalContributionFailureType.futureDate,
    'insufficient_savings': GoalContributionFailureType.insufficientSavings,
    'position_not_eligible': GoalContributionFailureType.positionNotEligible,
    'already_logged': GoalContributionFailureType.alreadyLogged,
    'savings_changed': GoalContributionFailureType.savingsChanged,
    'contribution_limit_reached': GoalContributionFailureType.limitReached,
    'invalid_argument': GoalContributionFailureType.invalid,
    'not_found': GoalContributionFailureType.notFound,
  };

  @override
  String toString() => 'GoalContributionFailure($type)';
}

/// Aportes a metas: solo por RPC (la tabla no se escribe directo, para que
/// `external_savings` quede consistente). Contrato en la spec
/// `2026-12-09-porty-agente-ola3b.md` (B6).
class GoalContributionsRepository {
  GoalContributionsRepository({required SupabaseClient? Function() client})
    : _client = client;

  final SupabaseClient? Function() _client;

  SupabaseClient? get _signedIn {
    final client = _client();
    if (client == null || client.auth.currentUser == null) return null;
    return client;
  }

  static String formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<GoalContributionAdded> add({
    required String goalId,
    required double amount,
    DateTime? on,
    GoalContributionKind kind = GoalContributionKind.outside,
    String? note,
    GoalContributionSource source = GoalContributionSource.app,
    String? positionId,
  }) async {
    final client = _signedIn;
    if (client == null) {
      throw const GoalContributionFailure(
        GoalContributionFailureType.unavailable,
      );
    }
    try {
      final raw = await client.rpc<dynamic>(
        'goal_contribution_add',
        params: {
          'p_goal_id': goalId,
          'p_amount': amount,
          if (on != null) 'p_on': formatDate(on),
          'p_kind': kind.name,
          if (note != null && note.trim().isNotEmpty) 'p_note': note.trim(),
          'p_source': source.name,
          if (positionId != null) 'p_position_id': positionId,
        },
      );
      final map = Map<String, dynamic>.from(raw as Map);
      return GoalContributionAdded(
        id: map['id'] as String,
        externalSavings: (map['external_savings'] as num).toDouble(),
      );
    } on PostgrestException catch (e) {
      debugPrint('[Goals/contribution_add] ${e.code}: ${e.message}');
      throw GoalContributionFailure(GoalContributionFailure.parse(e.message));
    }
  }

  /// Devuelve `external_savings` después de borrar.
  Future<double> delete(String id) async {
    final client = _signedIn;
    if (client == null) {
      throw const GoalContributionFailure(
        GoalContributionFailureType.unavailable,
      );
    }
    try {
      final raw = await client.rpc<dynamic>(
        'goal_contribution_delete',
        params: {'p_id': id},
      );
      return ((raw as Map)['external_savings'] as num).toDouble();
    } on PostgrestException catch (e) {
      debugPrint('[Goals/contribution_delete] ${e.code}: ${e.message}');
      throw GoalContributionFailure(GoalContributionFailure.parse(e.message));
    }
  }

  /// Los más recientes primero.
  Future<List<GoalContribution>> list(String goalId, {int limit = 20}) async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final raw = await client.rpc<dynamic>(
        'goal_contributions_list',
        params: {'p_goal_id': goalId, 'p_limit': limit},
      );
      return [
        for (final r in (raw as List? ?? const []))
          GoalContribution.fromRow(Map<String, dynamic>.from(r as Map)),
      ].whereType<GoalContribution>().toList();
    } on PostgrestException catch (e) {
      debugPrint('[Goals/contributions_list] ${e.code}: ${e.message}');
      throw const GoalContributionFailure(
        GoalContributionFailureType.unavailable,
      );
    }
  }

  /// Compras nuevas de la sincronización por confirmar (vacío con el flag
  /// apagado: lo decide el servidor).
  Future<List<GoalContributionCandidate>> candidates() async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final raw = await client.rpc<dynamic>('goal_contribution_candidates');
      return [
        for (final r in (raw as List? ?? const []))
          GoalContributionCandidate.fromRow(
            Map<String, dynamic>.from(r as Map),
          ),
      ].whereType<GoalContributionCandidate>().toList();
    } on PostgrestException catch (e) {
      debugPrint('[Goals/contribution_candidates] ${e.code}: ${e.message}');
      return const [];
    }
  }

  /// `seen` al mostrar la pregunta (hasta 2 veces); `not_contribution` si el
  /// usuario dice que no fue un aporte.
  Future<void> markAsk(
    String goalId,
    String positionId, {
    required bool notContribution,
  }) async {
    final client = _signedIn;
    if (client == null) return;
    try {
      await client.rpc<dynamic>(
        'goal_contribution_ask_mark',
        params: {
          'p_goal_id': goalId,
          'p_position_id': positionId,
          'p_event': notContribution ? 'not_contribution' : 'seen',
        },
      );
    } on PostgrestException catch (e) {
      debugPrint('[Goals/contribution_ask_mark] ${e.code}: ${e.message}');
    }
  }
}

final goalContributionsRepositoryProvider =
    Provider<GoalContributionsRepository>(
      (ref) => GoalContributionsRepository(
        client: () {
          try {
            return ref.read(supabaseClientProvider);
          } catch (_) {
            return null;
          }
        },
      ),
    );
