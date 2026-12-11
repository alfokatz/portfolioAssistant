import 'dart:math' as math;

import 'package:portfolio_assistant/domain/entities/closed_position.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';

/// Resultado "por precio" de la cartera (B2): sin dividendos, comisiones ni
/// impuestos. Nunca se lo llama "real" (O1): el nombre es "por precio".
///
/// Todo el cálculo es puro; los datos los junta `PricePerformanceRepository`.

/// Mínimo de cobertura (valor con fecha de compra / valor total, en %) para
/// mostrar tasa anual y comparación. Decisión del producto (O2.2).
const double kPerformanceMinCoveragePct = 70;

/// Días de historia mínimos para anualizar (O2.1).
const int kPerformanceMinDaysForAnnual = 365;

/// Una venta ya cerrada, en lo que el cálculo necesita.
class ClosedLot {
  const ClosedLot({
    required this.ticker,
    required this.quantity,
    required this.avgPurchasePrice,
    required this.closePrice,
    required this.closeDate,
  });

  factory ClosedLot.fromClosedPosition(ClosedPosition p) => ClosedLot(
    ticker: p.ticker,
    quantity: p.quantity,
    avgPurchasePrice: p.avgPurchasePrice,
    closePrice: p.closePrice,
    closeDate: p.closeDate,
  );

  final String ticker;
  final double quantity;
  final double avgPurchasePrice;
  final double closePrice;
  final DateTime closeDate;

  double get cost => quantity * avgPurchasePrice;
  double get result => (closePrice - avgPurchasePrice) * quantity;
}

/// Carga la serie diaria del S&P 500 (`^GSPC`). Solo se llama si la tasa
/// anual se va a mostrar y el plan la incluye; `null` o una excepción =
/// serie caída.
typedef Sp500Loader = Future<List<PriceCandle>?> Function();

class PricePerformanceInputs {
  const PricePerformanceInputs({
    required this.lots,
    required this.priceUsd,
    required this.now,
    this.nonUsdTickers = const {},
    this.closed = const [],
    this.annualAllowed = false,
    this.sp500Loader,
  });

  /// Filas abiertas de `positions`: cada fila es un aporte en su fecha.
  final List<Position> lots;

  /// Precio actual por ticker (mayúsculas). Si falta, se usa el precio que
  /// informó el bróker; si tampoco hay, el ticker queda sin valuar.
  final Map<String, double> priceUsd;

  /// Tickers que cotizan en otra moneda: quedan fuera de todo lo USD.
  final Set<String> nonUsdTickers;

  final List<ClosedLot> closed;

  /// `SubscriptionPolicy.allows(tier, PlanFeature.benchmark)`.
  final bool annualAllowed;

  final Sp500Loader? sp500Loader;
  final DateTime now;
}

enum PerfStatus {
  ok,

  /// No hay posiciones abiertas ni vendidas.
  empty,

  /// Hay posiciones pero ninguna tiene precio.
  failed,
}

enum PerfAnnualStatus {
  ok,

  /// Cumple los cortes pero el plan no incluye la tasa anual.
  locked,

  /// Un corte (O2) o falta de solución: ver [PerfAnnual.reason].
  notShown,

  /// Reservado.
  failed,
}

abstract final class PerfReason {
  static const underOneYear = 'under_one_year';
  static const lowCoverage = 'low_coverage';
  static const noDatedLots = 'no_dated_lots';
  static const noSolution = 'no_solution';
  static const sp500Unavailable = 'sp500_unavailable';
  static const seriesShort = 'series_short';
}

class PerfTotal {
  const PerfTotal({
    required this.resultUsd,
    required this.resultPct,
    required this.unrealizedUsd,
    required this.realizedUsd,
    required this.investedUsd,
  });

  final double resultUsd;
  final double resultPct;

  /// De lo que tenés hoy.
  final double unrealizedUsd;

  /// De lo que vendiste.
  final double realizedUsd;
  final double investedUsd;
}

class PerfCoverage {
  const PerfCoverage({
    required this.pct,
    required this.undatedPositions,
    required this.otherCurrencyTickers,
  });

  /// 0 a 100.
  final double pct;
  final int undatedPositions;
  final List<String> otherCurrencyTickers;

  bool get isFull => pct >= 99.95;
  bool get isLow => pct < kPerformanceMinCoveragePct;
}

/// Sin tasa anual a propósito (O2.3): una posición sola no se anualiza.
class PerfPosition {
  const PerfPosition({
    required this.ticker,
    required this.resultUsd,
    required this.resultPct,
    required this.firstBuy,
    required this.dated,
    required this.closedOnly,
  });

  final String ticker;
  final double resultUsd;
  final double resultPct;

  /// Fecha de la compra más antigua con fecha conocida.
  final DateTime? firstBuy;

  /// Todas sus compras abiertas tienen fecha. Falso si alguna no la tiene
  /// (y en las [closedOnly], que no tienen fecha de compra).
  final bool dated;

  /// Ya no la tenés: solo cuenta lo vendido.
  final bool closedOnly;
}

class PerfAnnual {
  const PerfAnnual({
    required this.status,
    this.reason,
    this.portfolioPct,
    this.weightedYears,
    this.since,
    this.sp500Pct,
    this.diffPts,
    this.sp500AsOf,
    this.requiredPlan,
  });

  final PerfAnnualStatus status;

  /// Ver [PerfReason]. Con `status = ok` y `sp500Pct == null` dice por qué
  /// no hay comparación.
  final String? reason;
  final double? portfolioPct;
  final double? weightedYears;
  final DateTime? since;
  final double? sp500Pct;

  /// `portfolioPct − sp500Pct`, con signo y sin verbo.
  final double? diffPts;
  final DateTime? sp500AsOf;
  final String? requiredPlan;

  bool get hasComparison => status == PerfAnnualStatus.ok && sp500Pct != null;
}

class PricePerformance {
  const PricePerformance({
    required this.status,
    required this.asOf,
    required this.total,
    required this.coverage,
    required this.positions,
    required this.annual,
  });

  factory PricePerformance.empty(DateTime asOf, {bool failed = false}) =>
      PricePerformance(
        status: failed ? PerfStatus.failed : PerfStatus.empty,
        asOf: asOf,
        total: const PerfTotal(
          resultUsd: 0,
          resultPct: 0,
          unrealizedUsd: 0,
          realizedUsd: 0,
          investedUsd: 0,
        ),
        coverage: const PerfCoverage(
          pct: 0,
          undatedPositions: 0,
          otherCurrencyTickers: [],
        ),
        positions: const [],
        annual: const PerfAnnual(status: PerfAnnualStatus.notShown),
      );

  final PerfStatus status;
  final DateTime asOf;
  final PerfTotal total;
  final PerfCoverage coverage;

  /// Por |resultado| descendente.
  final List<PerfPosition> positions;
  final PerfAnnual annual;

  /// Posiciones abiertas con alguna compra sin fecha (para la sección "Sin
  /// fecha de compra").
  List<PerfPosition> get undated => [
    for (final p in positions)
      if (!p.dated && !p.closedOnly) p,
  ];

  /// Forma que ve el modelo (contrato de `get_price_performance`). Solo las
  /// [maxPositions] más grandes; el resto vive en la pantalla.
  Map<String, dynamic> toToolJson({int maxPositions = 15}) {
    switch (status) {
      case PerfStatus.empty:
        return {'status': 'empty', 'reason': 'no_positions'};
      case PerfStatus.failed:
        return {'status': 'failed'};
      case PerfStatus.ok:
        break;
    }
    return {
      'status': 'ok',
      'as_of': _day(asOf),
      'currency': 'USD',
      'basis': 'price_only',
      'total': {
        'result_usd': _r(total.resultUsd, 2),
        'result_pct': _r(total.resultPct, 1),
        'unrealized_usd': _r(total.unrealizedUsd, 2),
        'realized_usd': _r(total.realizedUsd, 2),
        'invested_usd': _r(total.investedUsd, 2),
      },
      'coverage': {
        'pct': _r(coverage.pct, 1),
        'undated_positions': coverage.undatedPositions,
        'other_currency_tickers': coverage.otherCurrencyTickers,
      },
      'positions': [
        for (final p in positions.take(maxPositions))
          {
            'ticker': p.ticker,
            'result_usd': _r(p.resultUsd, 2),
            'result_pct': _r(p.resultPct, 1),
            'first_buy': p.firstBuy == null ? null : _day(p.firstBuy!),
            'dated': p.dated,
            'closed_only': p.closedOnly,
          },
      ],
      'annual': _annualJson(),
    };
  }

  Map<String, dynamic> _annualJson() {
    switch (annual.status) {
      case PerfAnnualStatus.locked:
        return {
          'status': 'locked',
          'required_plan': annual.requiredPlan ?? 'premium',
        };
      case PerfAnnualStatus.notShown:
        return {'status': 'not_shown', 'reason': annual.reason};
      case PerfAnnualStatus.failed:
        return {'status': 'failed'};
      case PerfAnnualStatus.ok:
        return {
          'status': 'ok',
          'portfolio_pct': _r(annual.portfolioPct ?? 0, 1),
          'weighted_years': _r(annual.weightedYears ?? 0, 1),
          'since': annual.since == null ? null : _day(annual.since!),
          if (annual.sp500Pct != null)
            'sp500': {
              'pct': _r(annual.sp500Pct!, 1),
              'diff_pts': _r(annual.diffPts ?? 0, 1),
              'basis': 'price_index',
              'as_of':
                  annual.sp500AsOf == null ? null : _day(annual.sp500AsOf!),
            }
          else if (annual.reason != null)
            'sp500_unavailable_reason': annual.reason,
        };
    }
  }

  /// Inversa de [toToolJson] (solo las posiciones que viajaron).
  static PricePerformance fromToolJson(Map<String, dynamic> json) {
    final status = json['status'];
    if (status == 'empty') return PricePerformance.empty(DateTime.now());
    if (status == 'failed') {
      return PricePerformance.empty(DateTime.now(), failed: true);
    }
    final total = Map<String, dynamic>.from(json['total'] as Map);
    final cov = Map<String, dynamic>.from(json['coverage'] as Map);
    final annual = Map<String, dynamic>.from(json['annual'] as Map);
    final sp =
        annual['sp500'] == null
            ? null
            : Map<String, dynamic>.from(annual['sp500'] as Map);
    return PricePerformance(
      status: PerfStatus.ok,
      asOf: DateTime.parse(json['as_of'] as String),
      total: PerfTotal(
        resultUsd: _n(total['result_usd']),
        resultPct: _n(total['result_pct']),
        unrealizedUsd: _n(total['unrealized_usd']),
        realizedUsd: _n(total['realized_usd']),
        investedUsd: _n(total['invested_usd']),
      ),
      coverage: PerfCoverage(
        pct: _n(cov['pct']),
        undatedPositions: (cov['undated_positions'] as num).toInt(),
        otherCurrencyTickers: [
          for (final t in (cov['other_currency_tickers'] as List)) '$t',
        ],
      ),
      positions: [
        for (final raw in (json['positions'] as List))
          () {
            final p = Map<String, dynamic>.from(raw as Map);
            return PerfPosition(
              ticker: p['ticker'] as String,
              resultUsd: _n(p['result_usd']),
              resultPct: _n(p['result_pct']),
              firstBuy:
                  p['first_buy'] == null
                      ? null
                      : DateTime.parse(p['first_buy'] as String),
              dated: p['dated'] as bool,
              closedOnly: p['closed_only'] as bool,
            );
          }(),
      ],
      annual: switch (annual['status']) {
        'locked' => PerfAnnual(
          status: PerfAnnualStatus.locked,
          requiredPlan: annual['required_plan'] as String?,
        ),
        'not_shown' => PerfAnnual(
          status: PerfAnnualStatus.notShown,
          reason: annual['reason'] as String?,
        ),
        'ok' => PerfAnnual(
          status: PerfAnnualStatus.ok,
          portfolioPct: _n(annual['portfolio_pct']),
          weightedYears: _n(annual['weighted_years']),
          since:
              annual['since'] == null
                  ? null
                  : DateTime.parse(annual['since'] as String),
          sp500Pct: sp == null ? null : _n(sp['pct']),
          diffPts: sp == null ? null : _n(sp['diff_pts']),
          sp500AsOf:
              sp == null || sp['as_of'] == null
                  ? null
                  : DateTime.parse(sp['as_of'] as String),
          reason: annual['sp500_unavailable_reason'] as String?,
        ),
        _ => const PerfAnnual(status: PerfAnnualStatus.failed),
      },
    );
  }

  static double _n(Object? v) => (v as num?)?.toDouble() ?? 0;

  static double _r(double v, int decimals) {
    final f = math.pow(10, decimals).toDouble();
    return (v * f).round() / f;
  }

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Calcula [PricePerformance]. Método en `rr_method`; detalle en la spec
/// `2026-12-09-porty-agente-ola3b.md` (B2).
abstract final class PricePerformanceBuilder {
  static Future<PricePerformance> build(PricePerformanceInputs input) async {
    final today = _dayOf(input.now);
    final nonUsd = {for (final t in input.nonUsdTickers) t.toUpperCase()};

    // Lotes en USD con precio. Los demás quedan fuera de los totales.
    final priced = <_Lot>[];
    final otherTickers = <String>{};
    var totalValue = 0.0;
    var datedValue = 0.0;
    var undated = 0;
    for (final p in input.lots) {
      final t = p.ticker.toUpperCase();
      final price = input.priceUsd[t] ?? p.brokerPrice;
      if (nonUsd.contains(t)) {
        otherTickers.add(t);
        totalValue += p.quantity * (price ?? p.purchasePrice);
        continue;
      }
      if (price == null) {
        totalValue += p.costBasis;
        continue;
      }
      final lot = _Lot(
        ticker: t,
        invested: p.costBasis,
        value: p.quantity * price,
        date: p.purchaseDateKnown ? _dayOf(p.purchaseDate) : null,
      );
      priced.add(lot);
      totalValue += lot.value;
      if (lot.date != null) {
        datedValue += lot.value;
      } else {
        undated++;
      }
    }

    final closedUsd = <ClosedLot>[];
    for (final c in input.closed) {
      if (nonUsd.contains(c.ticker.toUpperCase())) {
        otherTickers.add(c.ticker.toUpperCase());
      } else {
        closedUsd.add(c);
      }
    }

    if (input.lots.isEmpty && closedUsd.isEmpty) {
      return PricePerformance.empty(input.now);
    }
    if (priced.isEmpty && closedUsd.isEmpty && otherTickers.isEmpty) {
      return PricePerformance.empty(input.now, failed: true);
    }

    final unrealized = priced.fold<double>(
      0,
      (s, l) => s + l.value - l.invested,
    );
    final realized = closedUsd.fold<double>(0, (s, c) => s + c.result);
    final invested = priced.fold<double>(0, (s, l) => s + l.invested);
    final base = invested + closedUsd.fold<double>(0, (s, c) => s + c.cost);
    final result = unrealized + realized;

    final coveragePct = totalValue > 0 ? datedValue / totalValue * 100 : 0.0;

    // Por ticker.
    final byTicker = <String, _Acc>{};
    for (final l in priced) {
      final a = byTicker.putIfAbsent(l.ticker, _Acc.new);
      a.result += l.value - l.invested;
      a.base += l.invested;
      a.open = true;
      if (l.date == null) {
        a.allDated = false;
      } else if (a.first == null || l.date!.isBefore(a.first!)) {
        a.first = l.date;
      }
    }
    for (final c in closedUsd) {
      final a = byTicker.putIfAbsent(c.ticker.toUpperCase(), _Acc.new);
      a.result += c.result;
      a.base += c.cost;
    }
    final positions = [
      for (final e in byTicker.entries)
        PerfPosition(
          ticker: e.key,
          resultUsd: e.value.result,
          resultPct: e.value.base > 0 ? e.value.result / e.value.base * 100 : 0,
          firstBuy: e.value.first,
          dated: e.value.open && e.value.allDated,
          closedOnly: !e.value.open,
        ),
    ]..sort((a, b) => b.resultUsd.abs().compareTo(a.resultUsd.abs()));

    final annual = await _annual(
      input: input,
      today: today,
      covered: [
        for (final l in priced)
          if (l.date != null) l,
      ],
      coveragePct: coveragePct,
    );

    return PricePerformance(
      status: PerfStatus.ok,
      asOf: input.now,
      total: PerfTotal(
        resultUsd: result,
        resultPct: base > 0 ? result / base * 100 : 0,
        unrealizedUsd: unrealized,
        realizedUsd: realized,
        investedUsd: invested,
      ),
      coverage: PerfCoverage(
        pct: coveragePct,
        undatedPositions: undated,
        otherCurrencyTickers: otherTickers.toList()..sort(),
      ),
      positions: positions,
      annual: annual,
    );
  }

  static Future<PerfAnnual> _annual({
    required PricePerformanceInputs input,
    required DateTime today,
    required List<_Lot> covered,
    required double coveragePct,
  }) async {
    PerfAnnual cut(String reason) =>
        PerfAnnual(status: PerfAnnualStatus.notShown, reason: reason);

    // Cortes O2, en este orden y antes del candado del plan.
    if (covered.isEmpty) return cut(PerfReason.noDatedLots);
    if (coveragePct < kPerformanceMinCoveragePct) {
      return cut(PerfReason.lowCoverage);
    }
    final flows = [
      for (final l in covered)
        _Flow(l.invested, l.value, math.max(0, _days(today, l.date!))),
    ];
    final oldestDays = flows.map((f) => f.days).reduce(math.max);
    final totalInvested = flows.fold<double>(0, (s, f) => s + f.invested);
    final weightedDays =
        totalInvested > 0
            ? flows.fold<double>(0, (s, f) => s + f.invested * f.days) /
                totalInvested
            : 0.0;
    if (oldestDays < kPerformanceMinDaysForAnnual ||
        weightedDays < kPerformanceMinDaysForAnnual) {
      return cut(PerfReason.underOneYear);
    }
    if (!input.annualAllowed) {
      return const PerfAnnual(
        status: PerfAnnualStatus.locked,
        requiredPlan: 'premium',
      );
    }

    final rate = _solve(flows, flows.fold<double>(0, (s, f) => s + f.value));
    if (rate == null) return cut(PerfReason.noSolution);
    final since = covered
        .map((l) => l.date!)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final base = PerfAnnual(
      status: PerfAnnualStatus.ok,
      portfolioPct: rate * 100,
      weightedYears: weightedDays / 365,
      since: since,
    );

    // S&P 500: mismos flujos, mismas fechas, índice de precios (O10).
    List<PriceCandle>? series;
    try {
      series = await input.sp500Loader?.call();
    } catch (_) {
      series = null;
    }
    PerfAnnual withReason(String reason) => PerfAnnual(
      status: base.status,
      portfolioPct: base.portfolioPct,
      weightedYears: base.weightedYears,
      since: base.since,
      reason: reason,
    );
    if (series == null || series.isEmpty) {
      return withReason(PerfReason.sp500Unavailable);
    }
    final sorted = [
      for (final c in series)
        if (c.close > 0) c,
    ]..sort((a, b) => a.date.compareTo(b.date));
    if (sorted.isEmpty) return withReason(PerfReason.sp500Unavailable);
    if (_dayOf(sorted.first.date).isAfter(since)) {
      return withReason(PerfReason.seriesShort);
    }
    final last = sorted.last;
    var units = 0.0;
    final spFlows = <_Flow>[];
    for (final l in covered) {
      final close = _closeOnOrBefore(sorted, l.date!);
      if (close == null) return withReason(PerfReason.seriesShort);
      final u = l.invested / close;
      units += u;
      spFlows.add(_Flow(l.invested, 0, math.max(0, _days(today, l.date!))));
    }
    final spRate = _solve(spFlows, units * last.close);
    if (spRate == null) return withReason(PerfReason.sp500Unavailable);
    return PerfAnnual(
      status: PerfAnnualStatus.ok,
      portfolioPct: base.portfolioPct,
      weightedYears: base.weightedYears,
      since: since,
      sp500Pct: spRate * 100,
      diffPts: base.portfolioPct! - spRate * 100,
      sp500AsOf: _dayOf(last.date),
    );
  }

  /// Tasa `r` con `Σ invested_i · (1 + r)^(d_i / 365) = valorFinal`, por
  /// bisección en [-0,99; 100]. `null` si no hay raíz.
  static double? _solve(List<_Flow> flows, double finalValue) {
    double g(double r) {
      var s = 0.0;
      for (final f in flows) {
        s += f.invested * math.pow(1 + r, f.days / 365);
      }
      return s - finalValue;
    }

    var lo = -0.99;
    var hi = 100.0;
    final gLo = g(lo);
    final gHi = g(hi);
    if (gLo.isNaN || gHi.isNaN || gLo > 0 || gHi < 0) return null;
    for (var i = 0; i < 200; i++) {
      final mid = (lo + hi) / 2;
      final v = g(mid);
      if (v.abs() < 1e-7) return mid;
      if (v > 0) {
        hi = mid;
      } else {
        lo = mid;
      }
      if ((hi - lo).abs() < 1e-12) break;
    }
    return (lo + hi) / 2;
  }

  static double? _closeOnOrBefore(List<PriceCandle> sorted, DateTime day) {
    double? found;
    for (final c in sorted) {
      if (_dayOf(c.date).isAfter(day)) break;
      found = c.close;
    }
    return found;
  }

  static DateTime _dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  static int _days(DateTime today, DateTime from) =>
      today.difference(from).inDays;
}

class _Lot {
  _Lot({
    required this.ticker,
    required this.invested,
    required this.value,
    required this.date,
  });

  final String ticker;
  final double invested;
  final double value;
  final DateTime? date;
}

class _Flow {
  const _Flow(this.invested, this.value, this.days);

  final double invested;
  final double value;
  final int days;
}

class _Acc {
  double result = 0;
  double base = 0;
  bool open = false;
  bool allDated = true;
  DateTime? first;
}
