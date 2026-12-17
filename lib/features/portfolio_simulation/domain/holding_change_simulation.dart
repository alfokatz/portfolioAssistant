import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/features/allocation/domain/allocation_plan.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';

/// "¿Y si sumo o vendo X?" (B3, tanda 3a). Cálculo puro que comparten la
/// hoja y la tool del chat. Muestra cómo cambian los pesos de la cartera y
/// nada más: sin "mejora/empeora", sin puntaje, sin retorno ni riesgo
/// esperado, sin impuestos, sin escenarios múltiples. Un solo escenario, el
/// que escribió el usuario: el monto nunca se prellena ni se sugiere.

enum SimSide {
  add('add'),
  sell('sell');

  const SimSide(this.wire);
  final String wire;

  static SimSide? fromWire(Object? wire) {
    for (final s in values) {
      if (s.wire == wire) return s;
    }
    return null;
  }
}

/// Por qué no se puede simular (`reason` de `status: invalid`).
enum SimError {
  /// Quiere vender algo que no tiene.
  notHeld('not_held'),

  /// Quiere vender más de lo que tiene.
  exceedsHolding('exceeds_holding'),

  /// Monto, cantidad o fracción vacía, cero, negativa o no numérica; o más
  /// de una a la vez.
  invalidAmount('invalid_amount');

  const SimError(this.wire);
  final String wire;
}

class SimInputs {
  const SimInputs({
    required this.valuations,
    required this.ticker,
    required this.side,
    this.amountUsd,
    this.quantity,
    this.fraction,
    required this.priceUsd,
    required this.priceAsOf,
    this.priceDelayed = false,
    this.plan,
  });

  final List<PositionValuation> valuations;
  final String ticker;
  final SimSide side;

  /// Exactamente uno de los tres; nunca prellenado. [fraction] (0 a 1) solo
  /// para vender.
  final double? amountUsd;
  final double? quantity;
  final double? fraction;

  /// Precio del activo simulado y de cuándo es.
  final double priceUsd;
  final DateTime priceAsOf;
  final bool priceDelayed;

  /// Plan del usuario (objetivos + umbral), si tiene.
  final AllocationPlan? plan;
}

class SimWeight {
  const SimWeight({
    required this.ticker,
    required this.beforePct,
    required this.afterPct,
  });

  final String ticker;
  final double beforePct;
  final double afterPct;
}

class SimDrift {
  const SimDrift({
    required this.ticker,
    required this.targetPct,
    required this.beforeDevPts,
    required this.afterDevPts,
  });

  final String ticker;
  final double targetPct;

  /// Peso menos objetivo, en puntos (con signo).
  final double beforeDevPts;
  final double afterDevPts;
}

class SimResult {
  const SimResult({
    required this.ticker,
    required this.side,
    required this.changeUsd,
    required this.weights,
    required this.topBefore,
    required this.topAfter,
    this.planDrift,
    this.planThresholdPts,
    required this.totalBeforeUsd,
    required this.totalAfterUsd,
    required this.price,
    required this.priceAsOf,
    required this.priceDelayed,
  });

  final String ticker;
  final SimSide side;

  /// Cuánto se suma o se vende, en USD (siempre positivo).
  final double changeUsd;

  /// El activo simulado primero y después los 5 que más pesan al final.
  final List<SimWeight> weights;

  /// La posición más grande antes y después (concentración). `topAfter` es
  /// `null` si no queda nada.
  final SimWeight? topBefore;
  final SimWeight? topAfter;

  /// Con plan: cada objetivo y cuánto se aleja antes y después.
  final List<SimDrift>? planDrift;
  final double? planThresholdPts;
  final double totalBeforeUsd;
  final double totalAfterUsd;
  final double price;
  final DateTime priceAsOf;
  final bool priceDelayed;

  SimWeight get traded => weights.first;

  Map<String, Object?> toToolJson() {
    double r1(double v) => (v * 10).round() / 10;
    String day(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return {
      'status': 'ok',
      'ticker': ticker,
      'side': side.wire,
      'amount_usd': (changeUsd * 100).round() / 100,
      'price': {
        'value': (price * 100).round() / 100,
        'as_of': day(priceAsOf),
        'delayed': priceDelayed,
      },
      'weights': [
        for (final w in weights)
          {
            'ticker': w.ticker,
            'before_pct': r1(w.beforePct),
            'after_pct': r1(w.afterPct),
          },
      ],
      'top_before':
          topBefore == null
              ? null
              : {'ticker': topBefore!.ticker, 'pct': r1(topBefore!.beforePct)},
      'top_after':
          topAfter == null
              ? null
              : {'ticker': topAfter!.ticker, 'pct': r1(topAfter!.afterPct)},
      if (planDrift != null) ...{
        'plan_drift': [
          for (final d in planDrift!)
            {
              'ticker': d.ticker,
              'target_pct': r1(d.targetPct),
              'before_dev_pts': r1(d.beforeDevPts),
              'after_dev_pts': r1(d.afterDevPts),
            },
        ],
        'plan_threshold_pts': planThresholdPts,
      },
    };
  }
}

/// El resultado o el motivo por el que no se pudo.
class SimOutcome {
  const SimOutcome.ok(SimResult this.result) : error = null;
  const SimOutcome.invalid(SimError this.error) : result = null;

  final SimResult? result;
  final SimError? error;
}

abstract final class HoldingChangeSimulator {
  static SimOutcome run(SimInputs inputs) {
    final ticker = DiagnosisMath.normalizeSymbol(inputs.ticker);
    final values = <String, double>{};
    for (final v in inputs.valuations) {
      if (v.marketValue <= 0) continue;
      final t = DiagnosisMath.normalizeSymbol(v.position.ticker);
      values[t] = (values[t] ?? 0) + v.marketValue;
    }
    final heldValue = values[ticker] ?? 0;

    // Exactamente uno, positivo y finito.
    final given =
        [
          inputs.amountUsd,
          inputs.quantity,
          inputs.fraction,
        ].whereType<double>().toList();
    if (given.length != 1 ||
        !given.single.isFinite ||
        given.single <= 0 ||
        !inputs.priceUsd.isFinite) {
      return const SimOutcome.invalid(SimError.invalidAmount);
    }
    if (inputs.fraction != null && inputs.side == SimSide.add) {
      return const SimOutcome.invalid(SimError.invalidAmount);
    }
    if (inputs.quantity != null && inputs.priceUsd <= 0) {
      return const SimOutcome.invalid(SimError.invalidAmount);
    }
    if (inputs.side == SimSide.sell && heldValue <= 0) {
      return const SimOutcome.invalid(SimError.notHeld);
    }

    final change =
        inputs.amountUsd ??
        (inputs.quantity != null
            ? inputs.quantity! * inputs.priceUsd
            : inputs.fraction! * heldValue);
    if (inputs.side == SimSide.sell &&
        (change > heldValue * (1 + 1e-9) ||
            (inputs.fraction != null && inputs.fraction! > 1))) {
      return const SimOutcome.invalid(SimError.exceedsHolding);
    }
    final delta = inputs.side == SimSide.add ? change : -change;

    final before = Map<String, double>.of(values);
    final after = Map<String, double>.of(values);
    // Vender todo deja exactamente cero (sin restos de redondeo).
    final next = (after[ticker] ?? 0) + delta;
    after[ticker] = next <= heldValue * 1e-9 && delta < 0 ? 0 : next;
    final totalBefore = before.values.fold(0.0, (a, b) => a + b);
    final totalAfter = after.values.fold(0.0, (a, b) => a + b);

    double pct(Map<String, double> m, String t, double total) =>
        total > 0 ? (m[t] ?? 0) / total * 100 : 0;

    final tradedRow = SimWeight(
      ticker: ticker,
      beforePct: pct(before, ticker, totalBefore),
      afterPct: pct(after, ticker, totalAfter),
    );
    final byAfter =
        after.keys.where((t) => (after[t] ?? 0) > 0 && t != ticker).toList()
          ..sort((a, b) {
            final c = after[b]!.compareTo(after[a]!);
            return c != 0 ? c : a.compareTo(b);
          });
    final weights = [
      tradedRow,
      for (final t in byAfter.take(5))
        SimWeight(
          ticker: t,
          beforePct: pct(before, t, totalBefore),
          afterPct: pct(after, t, totalAfter),
        ),
    ];

    SimWeight? top(Map<String, double> m, double total) {
      String? best;
      for (final e in m.entries) {
        if (e.value <= 0) continue;
        if (best == null ||
            e.value > m[best]! ||
            (e.value == m[best] && e.key.compareTo(best) < 0)) {
          best = e.key;
        }
      }
      if (best == null) return null;
      return SimWeight(
        ticker: best,
        beforePct: pct(before, best, totalBefore),
        afterPct: pct(after, best, totalAfter),
      );
    }

    List<SimDrift>? drift;
    final plan = inputs.plan;
    if (plan != null && !plan.isEmpty) {
      drift = [
        for (final e in plan.targets.entries)
          () {
            final t = DiagnosisMath.normalizeSymbol(e.key);
            return SimDrift(
              ticker: t,
              targetPct: e.value,
              beforeDevPts: pct(before, t, totalBefore) - e.value,
              afterDevPts: pct(after, t, totalAfter) - e.value,
            );
          }(),
      ]..sort((a, b) => b.targetPct.compareTo(a.targetPct));
    }

    return SimOutcome.ok(
      SimResult(
        ticker: ticker,
        side: inputs.side,
        changeUsd: change,
        weights: weights,
        topBefore: top(before, totalBefore),
        topAfter: top(after, totalAfter),
        planDrift: drift,
        planThresholdPts: drift == null ? null : plan!.driftThreshold,
        totalBeforeUsd: totalBefore,
        totalAfterUsd: totalAfter,
        price: inputs.priceUsd,
        priceAsOf: inputs.priceAsOf,
        priceDelayed: inputs.priceDelayed,
      ),
    );
  }
}
