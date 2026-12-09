import 'dart:math' as math;

import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/sector_display_name.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';

/// Rayos X y costos de los fondos (B4, tanda 3a). Cálculo puro: reusa
/// [FundLook] y [DiagnosisMath], pero NO el tono ni los umbrales del
/// diagnóstico: devuelve datos ordenados, sin juicio (ni "caro", ni
/// "duplicado", ni "sobreexpuesto").

/// Lo que hace falta. Los fondos vienen de `EtfHoldingsFetcher` (top 10 de
/// cada uno).
class XrayInputs {
  const XrayInputs({
    required this.valuations,
    this.funds = const {},
    this.sectorByTicker = const {},
    this.holdingsAsOf,
    required this.now,
  });

  /// Una por ticker (como la Home). El valor de mercado está en USD: la app
  /// valúa todo en dólares (la posición no trae moneda propia).
  final List<PositionValuation> valuations;

  /// Los tickers que son fondos, con lo que se sabe de ellos.
  final Map<String, FundLook> funds;

  /// Sector de cada acción directa (no de los fondos). Lo que falta se
  /// muestra como "Sin clasificar", nunca se adivina.
  final Map<String, String> sectorByTicker;

  /// Fecha de la composición si el proveedor la informa; `null` = no
  /// informada (la tarjeta dice "consultado el {fecha}").
  final DateTime? holdingsAsOf;
  final DateTime now;
}

enum XrayStatus { ok, empty }

enum XrayEmptyReason {
  noFunds('no_funds'),
  noPositions('no_positions');

  const XrayEmptyReason(this.wire);
  final String wire;
}

/// Por qué fondo llega una empresa y cuánto pesa en ese fondo.
class XrayVia {
  const XrayVia({required this.fund, required this.pctOfFund});

  final String fund;
  final double pctOfFund;
}

/// Exposición a una empresa: lo directo más lo que hay adentro de los
/// fondos, en % de la cartera.
class XrayCompany {
  const XrayCompany({
    required this.ticker,
    required this.totalPct,
    required this.directPct,
    this.via = const [],
  });

  final String ticker;
  final double totalPct;
  final double directPct;
  final List<XrayVia> via;
}

class XraySector {
  const XraySector({required this.sector, required this.pct});

  /// Sector canónico en español; se traduce al mostrarlo
  /// (`SectorDisplayName.localize`).
  final String sector;
  final double pct;
}

class XrayFund {
  const XrayFund({
    required this.ticker,
    required this.valueUsd,
    this.terPct,
    this.annualCostUsd,
    this.top10Pct,
  });

  final String ticker;
  final double valueUsd;

  /// Comisión anual publicada, en % (0,03 = 0,03 %). `null` si no la hay.
  final double? terPct;
  final double? annualCostUsd;

  /// Cuánto del fondo cubren sus posiciones principales, en %.
  final double? top10Pct;
}

class PortfolioXray {
  const PortfolioXray({
    required this.status,
    this.reason,
    required this.asOf,
    this.holdingsAsOf,
    this.companies = const [],
    this.sectors = const [],
    this.funds = const [],
    this.annualCostUsd,
    this.coveredFundsPct = 0,
  });

  const PortfolioXray.empty(XrayEmptyReason this.reason, {required this.asOf})
    : status = XrayStatus.empty,
      holdingsAsOf = null,
      companies = const [],
      sectors = const [],
      funds = const [],
      annualCostUsd = null,
      coveredFundsPct = 0;

  final XrayStatus status;
  final XrayEmptyReason? reason;

  /// Fecha de consulta.
  final DateTime asOf;

  /// Fecha de la composición; `null` = el proveedor no la informa.
  final DateTime? holdingsAsOf;

  /// Orden descendente por exposición total, hasta [maxCompanies].
  final List<XrayCompany> companies;
  final List<XraySector> sectors;
  final List<XrayFund> funds;

  /// Σ comisión × valor de cada fondo con comisión conocida; `null` si
  /// ninguno la tiene.
  final double? annualCostUsd;

  /// % del valor en fondos que tiene comisión conocida (0 a 100).
  final double coveredFundsPct;

  static const maxCompanies = 10;
  static const maxSectors = 8;

  bool get isEmpty => status == XrayStatus.empty;

  /// Cobertura de `xray_note`: promedio de lo que cubren los 10 principales
  /// de cada fondo. `null` si ningún fondo lo informa.
  double? get avgTop10Pct {
    final values = [
      for (final f in funds)
        if (f.top10Pct != null) f.top10Pct!,
    ];
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  /// La composición es de hace más de [staleDays] días.
  static const staleDays = 90;
  bool get holdingsStale =>
      holdingsAsOf != null && asOf.difference(holdingsAsOf!).inDays > staleDays;

  /// Contrato de la tool `get_portfolio_xray` (claves en inglés, % de 0 a
  /// 100 con un decimal, USD con dos).
  Map<String, Object?> toToolJson() {
    double r1(double v) => (v * 10).round() / 10;
    double r2(double v) => (v * 100).round() / 100;
    String day(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    if (isEmpty) {
      return {'status': 'empty', 'reason': reason?.wire, 'as_of': day(asOf)};
    }
    return {
      'status': 'ok',
      'as_of': day(asOf),
      'holdings_as_of': holdingsAsOf == null ? null : day(holdingsAsOf!),
      'companies': [
        for (final c in companies)
          {
            'ticker': c.ticker,
            'total_pct': r1(c.totalPct),
            'direct_pct': r1(c.directPct),
            'via': [
              for (final v in c.via)
                {'fund': v.fund, 'pct_of_fund': r1(v.pctOfFund)},
            ],
          },
      ],
      'sectors': [
        for (final s in sectors) {'sector': s.sector, 'pct': r1(s.pct)},
      ],
      'funds': [
        for (final f in funds)
          {
            'ticker': f.ticker,
            'value_usd': r2(f.valueUsd),
            'ter_pct': f.terPct,
            'annual_cost_usd':
                f.annualCostUsd == null ? null : r2(f.annualCostUsd!),
            'top10_pct': f.top10Pct == null ? null : r1(f.top10Pct!),
          },
      ],
      'annual_cost_usd': annualCostUsd == null ? null : r2(annualCostUsd!),
      'covered_funds_pct': r1(coveredFundsPct),
    };
  }

  /// Reconstruye desde [toToolJson] (para la tarjeta del chat). `null` si
  /// el resultado no es `ok` o está mal formado.
  static PortfolioXray? fromToolJson(Map<String, Object?> json) {
    if (json['status'] != 'ok') return null;
    double? n(Object? v) => v is num ? v.toDouble() : null;
    DateTime? d(Object? v) => v is String ? DateTime.tryParse(v) : null;
    final asOf = d(json['as_of']);
    if (asOf == null) return null;
    List<Map<String, Object?>> list(Object? v) => [
      for (final e in (v as List? ?? const []))
        if (e is Map) Map<String, Object?>.from(e),
    ];
    return PortfolioXray(
      status: XrayStatus.ok,
      asOf: asOf,
      holdingsAsOf: d(json['holdings_as_of']),
      companies: [
        for (final c in list(json['companies']))
          if (c['ticker'] is String)
            XrayCompany(
              ticker: c['ticker']! as String,
              totalPct: n(c['total_pct']) ?? 0,
              directPct: n(c['direct_pct']) ?? 0,
              via: [
                for (final v in list(c['via']))
                  if (v['fund'] is String)
                    XrayVia(
                      fund: v['fund']! as String,
                      pctOfFund: n(v['pct_of_fund']) ?? 0,
                    ),
              ],
            ),
      ],
      sectors: [
        for (final s in list(json['sectors']))
          if (s['sector'] is String)
            XraySector(sector: s['sector']! as String, pct: n(s['pct']) ?? 0),
      ],
      funds: [
        for (final f in list(json['funds']))
          if (f['ticker'] is String)
            XrayFund(
              ticker: f['ticker']! as String,
              valueUsd: n(f['value_usd']) ?? 0,
              terPct: n(f['ter_pct']),
              annualCostUsd: n(f['annual_cost_usd']),
              top10Pct: n(f['top10_pct']),
            ),
      ],
      annualCostUsd: n(json['annual_cost_usd']),
      coveredFundsPct: n(json['covered_funds_pct']) ?? 0,
    );
  }
}

abstract final class PortfolioXrayBuilder {
  static PortfolioXray build(XrayInputs inputs) {
    final values = <String, double>{};
    for (final v in inputs.valuations) {
      if (v.marketValue <= 0) continue;
      final t = DiagnosisMath.normalizeSymbol(v.position.ticker);
      values[t] = (values[t] ?? 0) + v.marketValue;
    }
    final total = values.values.fold(0.0, (a, b) => a + b);
    if (total <= 0) {
      return PortfolioXray.empty(XrayEmptyReason.noPositions, asOf: inputs.now);
    }
    final funds = {
      for (final MapEntry(:key, :value) in inputs.funds.entries)
        if (values.containsKey(DiagnosisMath.normalizeSymbol(key)))
          DiagnosisMath.normalizeSymbol(key): value,
    };
    if (funds.isEmpty) {
      return PortfolioXray.empty(XrayEmptyReason.noFunds, asOf: inputs.now);
    }
    final weights = {
      for (final MapEntry(:key, :value) in values.entries)
        key: value / total * 100,
    };

    // Empresas: lo directo (lo que no es fondo) más lo de adentro de cada
    // fondo.
    final direct = <String, double>{};
    final inside = <String, double>{};
    final via = <String, List<XrayVia>>{};
    for (final MapEntry(key: t, value: w) in weights.entries) {
      if (!funds.containsKey(t)) direct[t] = w;
    }
    for (final MapEntry(key: fund, value: look) in funds.entries) {
      final w = weights[fund]!;
      for (final MapEntry(key: symbol, value: pct) in look.holdings.entries) {
        inside[symbol] = (inside[symbol] ?? 0) + w * pct / 100;
        (via[symbol] ??= []).add(XrayVia(fund: fund, pctOfFund: pct));
      }
    }
    final symbols = {...direct.keys, ...inside.keys};
    final companies = [
      for (final s in symbols)
        XrayCompany(
          ticker: s,
          totalPct: (direct[s] ?? 0) + (inside[s] ?? 0),
          directPct: direct[s] ?? 0,
          via: [...?via[s]]..sort((a, b) => b.pctOfFund.compareTo(a.pctOfFund)),
        ),
    ]..sort((a, b) {
      final c = b.totalPct.compareTo(a.totalPct);
      return c != 0 ? c : a.ticker.compareTo(b.ticker);
    });

    // Sectores: acciones directas por su sector; fondos por su reparto
    // escalado a la parte en acciones.
    final bySector = <String, double>{};
    for (final MapEntry(key: t, value: w) in weights.entries) {
      final fund = funds[t];
      if (fund == null) {
        final sector =
            inputs.sectorByTicker[t] ??
            inputs.sectorByTicker[t.replaceAll('.', '-')] ??
            SectorDisplayName.unclassified;
        bySector[sector] = (bySector[sector] ?? 0) + w;
        continue;
      }
      final equity = (fund.stockPct ?? 100).clamp(0, 100) / 100;
      for (final MapEntry(key: sector, value: pct) in fund.sectors.entries) {
        bySector[sector] = (bySector[sector] ?? 0) + w * equity * pct / 100;
      }
    }
    final sectors = [
      for (final e in bySector.entries)
        if (e.value > 0) XraySector(sector: e.key, pct: e.value),
    ]..sort((a, b) => b.pct.compareTo(a.pct));

    // Costos: comisión publicada × lo que tiene hoy en cada fondo.
    var cost = 0.0;
    var anyTer = false;
    var fundsValue = 0.0;
    var coveredValue = 0.0;
    final fundRows = <XrayFund>[];
    for (final MapEntry(key: t, value: look) in funds.entries) {
      final value = values[t]!;
      final ter = look.expenseRatioPct;
      final annual = ter == null ? null : value * ter / 100;
      fundsValue += value;
      if (annual != null) {
        anyTer = true;
        cost += annual;
        coveredValue += value;
      }
      final top = look.holdings.values.fold(0.0, (a, b) => a + b);
      fundRows.add(
        XrayFund(
          ticker: t,
          valueUsd: value,
          terPct: ter,
          annualCostUsd: annual,
          top10Pct: look.holdings.isEmpty ? null : math.min(top, 100.0),
        ),
      );
    }
    fundRows.sort((a, b) => b.valueUsd.compareTo(a.valueUsd));

    return PortfolioXray(
      status: XrayStatus.ok,
      asOf: inputs.now,
      holdingsAsOf: inputs.holdingsAsOf,
      companies: companies.take(PortfolioXray.maxCompanies).toList(),
      sectors: sectors.take(PortfolioXray.maxSectors).toList(),
      funds: fundRows,
      annualCostUsd: anyTer ? cost : null,
      coveredFundsPct: fundsValue > 0 ? coveredValue / fundsValue * 100 : 0,
    );
  }
}
