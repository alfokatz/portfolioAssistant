import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';

/// Dividendos estimados a 12 meses (B5, tanda 3a). Cálculo puro sobre lo que
/// ya devuelve `get_dividends` por ticker. La estimación es "lo que pagó en
/// los últimos 12 meses × lo que tenés hoy": nunca el dividendo anualizado
/// "indicado" (`dividendRate`) ni una promesa de cobro. Solo tickers que el
/// usuario tiene.

/// Cómo se llegó al dividendo por acción de 12 meses.
enum DividendMethod {
  /// `dividend_per_share_ttm` (pagos de los últimos 12 meses).
  ttmRate('ttm_rate'),

  /// `trailing_yield_pct` × precio actual.
  ttmYield('ttm_yield'),

  /// Sin dato de pagos en 12 meses.
  none('none');

  const DividendMethod(this.wire);
  final String wire;

  static DividendMethod fromWire(Object? wire) => values.firstWhere(
    (m) => m.wire == wire,
    orElse: () => DividendMethod.none,
  );
}

class DividendInputs {
  const DividendInputs({
    required this.valuations,
    required this.byTicker,
    required this.today,
  });

  /// Una por ticker (como la Home).
  final List<PositionValuation> valuations;

  /// Salida de `get_dividends` por ticker: `status`, `currency`,
  /// `dividend_per_share_ttm`, `trailing_yield_pct`, `ex_dividend_date`.
  final Map<String, Map<String, Object?>> byTicker;
  final DateTime today;
}

class DividendRow {
  const DividendRow({
    required this.ticker,
    required this.quantity,
    required this.currency,
    this.perShare12m,
    this.estimate12m,
    required this.method,
    this.unavailable = false,
  });

  final String ticker;
  final double quantity;
  final String currency;
  final double? perShare12m;
  final double? estimate12m;
  final DividendMethod method;

  /// No se pudo traer el dato (proveedor caído): distinto de "no pagó".
  final bool unavailable;

  bool get hasEstimate => estimate12m != null;
}

class ExDate {
  const ExDate({required this.ticker, required this.date});

  final String ticker;
  final DateTime date;
}

class DividendEstimate {
  const DividendEstimate({
    required this.asOf,
    this.rows = const [],
    this.totalUsd12m,
    this.portfolioYieldPct,
    this.otherCurrency = const [],
    this.upcoming = const [],
  });

  final DateTime asOf;

  /// Filas en USD (o sin moneda informada): primero las que aportan más al
  /// total, después las sin dividendos. Nunca ordenadas por rendimiento.
  final List<DividendRow> rows;

  /// Σ de las filas en USD con estimación; `null` si ninguna.
  final double? totalUsd12m;

  /// Total sobre el valor en USD de las filas con dato (las que no pagan
  /// cuentan con cero); `null` si no hay base.
  final double? portfolioYieldPct;

  /// Filas con estimación en otra moneda: con su moneda, fuera del total,
  /// sin convertir.
  final List<DividendRow> otherCurrency;

  /// Ex-dividendo de hoy en adelante, solo de tenencias, por fecha, hasta
  /// [maxUpcoming].
  final List<ExDate> upcoming;

  static const maxUpcoming = 5;

  bool get isEmpty => rows.isEmpty && otherCurrency.isEmpty;

  Map<String, Object?> toToolJson() {
    String day(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    double r2(double v) => (v * 100).round() / 100;
    if (isEmpty) {
      return {'status': 'empty', 'reason': 'no_positions', 'as_of': day(asOf)};
    }
    return {
      'status': 'ok',
      'as_of': day(asOf),
      'source': 'yahoo',
      'total_usd_12m': totalUsd12m == null ? null : r2(totalUsd12m!),
      'portfolio_yield_pct':
          portfolioYieldPct == null
              ? null
              : (portfolioYieldPct! * 10).round() / 10,
      'rows': [
        for (final r in rows)
          {
            'ticker': r.ticker,
            'quantity': r.quantity,
            'currency': r.currency,
            'per_share_12m':
                r.perShare12m == null
                    ? null
                    : (r.perShare12m! * 10000).round() / 10000,
            'estimate_12m': r.estimate12m == null ? null : r2(r.estimate12m!),
            'method': r.method.wire,
            if (r.unavailable) 'unavailable': true,
          },
      ],
      'other_currency': [
        for (final r in otherCurrency)
          {
            'ticker': r.ticker,
            'currency': r.currency,
            'estimate_12m': r.estimate12m == null ? null : r2(r.estimate12m!),
            'method': r.method.wire,
          },
      ],
      'upcoming_ex_dates': [
        for (final e in upcoming) {'ticker': e.ticker, 'date': day(e.date)},
      ],
    };
  }

  /// Reconstruye desde [toToolJson] (para la tarjeta del chat). `null` si
  /// no es `ok`.
  static DividendEstimate? fromToolJson(Map<String, Object?> json) {
    if (json['status'] != 'ok') return null;
    double? n(Object? v) => v is num ? v.toDouble() : null;
    final asOf = DateTime.tryParse('${json['as_of']}');
    if (asOf == null) return null;
    List<Map<String, Object?>> list(Object? v) => [
      for (final e in (v as List? ?? const []))
        if (e is Map) Map<String, Object?>.from(e),
    ];
    DividendRow row(Map<String, Object?> r) => DividendRow(
      ticker: '${r['ticker']}',
      quantity: n(r['quantity']) ?? 0,
      currency: '${r['currency'] ?? 'USD'}',
      perShare12m: n(r['per_share_12m']),
      estimate12m: n(r['estimate_12m']),
      method: DividendMethod.fromWire(r['method']),
      unavailable: r['unavailable'] == true,
    );
    return DividendEstimate(
      asOf: asOf,
      totalUsd12m: n(json['total_usd_12m']),
      portfolioYieldPct: n(json['portfolio_yield_pct']),
      rows: [
        for (final r in list(json['rows']))
          if (r['ticker'] is String) row(r),
      ],
      otherCurrency: [
        for (final r in list(json['other_currency']))
          if (r['ticker'] is String) row(r),
      ],
      upcoming: [
        for (final e in list(json['upcoming_ex_dates']))
          if (e['ticker'] is String &&
              DateTime.tryParse('${e['date']}') != null)
            ExDate(
              ticker: e['ticker']! as String,
              date: DateTime.parse('${e['date']}'),
            ),
      ],
    );
  }
}

abstract final class DividendEstimateBuilder {
  static DividendEstimate build(DividendInputs inputs) {
    final today = DateTime(
      inputs.today.year,
      inputs.today.month,
      inputs.today.day,
    );
    final byTicker = {
      for (final MapEntry(:key, :value) in inputs.byTicker.entries)
        DiagnosisMath.normalizeSymbol(key): value,
    };
    double? n(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

    final usd = <DividendRow>[];
    final other = <DividendRow>[];
    final upcoming = <ExDate>[];
    var coveredValue = 0.0;
    final seen = <String>{};

    for (final v in inputs.valuations) {
      final ticker = DiagnosisMath.normalizeSymbol(v.position.ticker);
      if (!seen.add(ticker)) continue;
      final qty = v.position.quantity;
      final data = byTicker[ticker];
      final ok = data != null && data['status'] == 'ok';
      if (!ok) {
        usd.add(
          DividendRow(
            ticker: ticker,
            quantity: qty,
            currency: 'USD',
            method: DividendMethod.none,
            unavailable: data == null || data['status'] == 'failed',
          ),
        );
        continue;
      }
      final currency = '${data['currency'] ?? 'USD'}'.toUpperCase();

      // Pagos de 12 meses; si falta, rendimiento × precio. Nunca el
      // dividendo "indicado".
      final ttm = n(data['dividend_per_share_ttm']);
      final yieldPct = n(data['trailing_yield_pct']);
      double? perShare;
      var method = DividendMethod.none;
      if (ttm != null && ttm > 0) {
        perShare = ttm;
        method = DividendMethod.ttmRate;
      } else if (yieldPct != null && yieldPct > 0 && v.currentPrice > 0) {
        perShare = yieldPct / 100 * v.currentPrice;
        method = DividendMethod.ttmYield;
      }
      final row = DividendRow(
        ticker: ticker,
        quantity: qty,
        currency: currency,
        perShare12m: perShare,
        estimate12m: perShare == null ? null : perShare * qty,
        method: method,
      );
      if (currency != 'USD' && row.hasEstimate) {
        other.add(row);
      } else {
        usd.add(row);
        if (currency == 'USD') coveredValue += v.marketValue;
      }

      final ex = DateTime.tryParse('${data['ex_dividend_date']}');
      if (ex != null) {
        final day = DateTime(ex.year, ex.month, ex.day);
        if (!day.isBefore(today)) {
          upcoming.add(ExDate(ticker: ticker, date: day));
        }
      }
    }

    usd.sort((a, b) {
      if (a.hasEstimate != b.hasEstimate) return a.hasEstimate ? -1 : 1;
      final c = (b.estimate12m ?? 0).compareTo(a.estimate12m ?? 0);
      return c != 0 ? c : a.ticker.compareTo(b.ticker);
    });
    other.sort((a, b) => (b.estimate12m ?? 0).compareTo(a.estimate12m ?? 0));
    upcoming.sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : a.ticker.compareTo(b.ticker);
    });

    final withEstimate = usd.where((r) => r.hasEstimate);
    final total =
        withEstimate.isEmpty
            ? null
            : withEstimate.fold(0.0, (a, r) => a + r.estimate12m!);
    return DividendEstimate(
      asOf: inputs.today,
      rows: usd,
      totalUsd12m: total,
      portfolioYieldPct:
          total == null || coveredValue <= 0
              ? null
              : total / coveredValue * 100,
      otherCurrency: other,
      upcoming: upcoming.take(DividendEstimate.maxUpcoming).toList(),
    );
  }
}
