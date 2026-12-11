import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/allocation/providers/allocation_provider.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_progress.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/notifications/providers/price_alerts_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_episodes_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_topics_provider.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening_builder.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/domain/subscription/subscription_policy.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const portyOpeningLoopShownKey = 'porty_opening_loop_shown';

/// Cuántas veces se le mostró cada pendiente al usuario (S10: como mucho
/// [PortyOpening.maxLoopShows]). Vive en el teléfono; sin preferencias
/// (tests), en memoria.
class PortyOpeningLoopShownNotifier extends StateNotifier<Map<String, int>> {
  PortyOpeningLoopShownNotifier(this._prefs) : super(const {}) {
    state = _read();
  }

  final SharedPreferences? _prefs;

  /// Se guardan los últimos tantos para que no crezca sin tope.
  static const maxEntries = 40;

  Map<String, int> _read() {
    try {
      final raw = _prefs?.getString(portyOpeningLoopShownKey);
      if (raw == null) return const {};
      final decoded = (jsonDecode(raw) as Map).cast<String, Object?>();
      return {
        for (final MapEntry(:key, :value) in decoded.entries)
          if (value is int) key: value,
      };
    } catch (_) {
      return const {};
    }
  }

  /// Quien muestra la tarjeta lo llama una vez por apertura mostrada: suma
  /// una aparición al pendiente (si tiene).
  Future<void> markShown(PortyOpening opening) async {
    final loop = opening.loop;
    if (loop == null) return;
    final next = {...state};
    next[loop.countKey] = (next[loop.countKey] ?? 0) + 1;
    while (next.length > maxEntries) {
      next.remove(next.keys.first);
    }
    state = next;
    try {
      await _prefs?.setString(portyOpeningLoopShownKey, jsonEncode(next));
    } catch (_) {}
  }
}

final portyOpeningLoopShownProvider =
    StateNotifierProvider<PortyOpeningLoopShownNotifier, Map<String, int>>((
      ref,
    ) {
      SharedPreferences? prefs;
      try {
        prefs = ref.watch(sharedPreferencesProvider);
      } catch (_) {
        // Sin override (tests de otras pantallas): en memoria.
      }
      return PortyOpeningLoopShownNotifier(prefs);
    });

/// El reloj de la apertura (se reemplaza en tests).
final portyOpeningClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Lo que la apertura necesita, leído de la app. Es lo único que toca
/// providers de otras features: la cuenta la hace [PortyOpeningBuilder].
/// `null` con el flag `porty_opening` apagado.
final portyOpeningInputProvider =
    FutureProvider.autoDispose<PortyOpeningInput?>((ref) async {
      if (!await ref.watch(portyOpeningEnabledProvider.future)) return null;

      final settingsNotifier = ref.read(portyAgentSettingsProvider.notifier);
      if (!ref.read(portyAgentSettingsProvider).loaded) {
        await settingsNotifier.load();
      }
      // S3: sin episodios si el usuario apagó "Recordar mis charlas" o no
      // reconoció el aviso, o si el flag de episodios está apagado.
      final episodesFlag = await ref.watch(portyEpisodesEnabledProvider.future);
      final useEpisodes =
          episodesFlag &&
          ref.read(portyAgentSettingsProvider).settings.rememberEffective;

      final List<PortyEpisode> episodes =
          useEpisodes
              ? await ref.read(portyEpisodesProvider.notifier).ensureLoaded()
              : const [];
      final topics =
          await ref.read(portyTopicsProvider.notifier).ensureLoaded();

      final now = ref.read(portyOpeningClockProvider)();
      final summary = ref.read(homeProvider.select((s) => s.summary));
      final holdings = ref.read(goalHoldingsProvider);
      final goals = ref.read(goalsProvider.select((s) => s.goals));
      final alerts = ref.read(priceAlertsProvider.select((s) => s.alerts));
      final drift = ref.read(allocationDriftProvider);
      final threshold = ref.read(
        allocationProvider.select((s) => s.saved.driftThreshold),
      );

      // O8: Free ve el texto sobrio de Premium (solo con el flag de B1).
      var whyMovedLocked = false;
      try {
        final tier = ref.read(subscriptionProvider).tier;
        whyMovedLocked =
            !SubscriptionPolicy.allows(tier, PlanFeature.heldNews) &&
            await ref.watch(portyWhyMovedEnabledProvider.future);
      } catch (_) {}

      return PortyOpeningInput(
        now: now,
        whyMovedLocked: whyMovedLocked,
        language: AppLanguage.code,
        useEpisodes: useEpisodes,
        episodes: episodes,
        topicsLastAskedAt:
            topics.isEmpty
                ? null
                : topics
                    .map((t) => t.lastAskedAt)
                    .reduce((a, b) => a.isAfter(b) ? a : b),
        holdings: [
          for (final v in summary?.valuations ?? const [])
            OpeningHolding(
              ticker: v.position.ticker.toUpperCase(),
              price: v.currentPrice,
            ),
        ],
        triggeredAlerts: [
          for (final a in alerts)
            if (a.status == PriceAlertStatus.triggered && a.triggeredAt != null)
              OpeningAlert(
                ticker: a.symbol.toUpperCase(),
                condition: _condition(a),
                triggeredAt: a.triggeredAt!,
              ),
        ],
        planDrift:
            drift == null
                ? null
                : OpeningPlanDrift(
                  ticker: drift.ticker,
                  currentPct: drift.currentPct,
                  targetPct: drift.targetPct,
                  thresholdPts: threshold,
                ),
        goalsBehind: _goalsBehind(goals, holdings, now),
        loopShown: ref.read(portyOpeningLoopShownProvider),
      );
    });

/// La apertura del chat: `null` si el flag está apagado, si no hay charla
/// anterior o si pasaron menos de 6 horas. Nunca tira: sin apertura, el
/// chat abre como siempre.
final portyOpeningProvider = FutureProvider.autoDispose<PortyOpening?>((
  ref,
) async {
  try {
    final input = await ref.watch(portyOpeningInputProvider.future);
    return input == null ? null : PortyOpeningBuilder.build(input);
  } catch (e) {
    debugPrint('[PortyOpening] sin apertura: $e');
    return null;
  }
});

/// ">= 120" / "<= 90" / "+5 %" / "-5 %": sin palabras, sirve en los dos
/// idiomas.
String _condition(PriceAlert a) {
  final n =
      a.target == a.target.roundToDouble()
          ? a.target.toStringAsFixed(0)
          : a.target.toStringAsFixed(2);
  return switch (a.condition) {
    PriceAlertCondition.above => '>= \$$n',
    PriceAlertCondition.below => '<= \$$n',
    PriceAlertCondition.pctUp => '+$n %',
    PriceAlertCondition.pctDown => '-$n %',
  };
}

/// Las metas atrasadas, de la más atrasada a la menos (lo aportado contra lo
/// previsto hasta hoy). Sin tipo de cambio no cuentan (igual que la bandeja).
List<OpeningGoalBehind> _goalsBehind(
  List<UserGoal> goals,
  Map<String, double> holdings,
  DateTime now,
) {
  final rows = <(double, OpeningGoalBehind)>[];
  for (final goal in goals) {
    if (goal.status == GoalStatus.achieved || goal.fxMissing) continue;
    final p = GoalProgress.of(goal, now, holdings: holdings);
    if (p.status != GoalProgressStatus.behind) continue;
    rows.add((
      p.difference,
      OpeningGoalBehind(
        goalId: goal.id,
        label: goal.label,
        done: p.saved,
        needed: p.expected,
        currency: goal.currency,
      ),
    ));
  }
  rows.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final r in rows) r.$2];
}
