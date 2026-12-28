import 'package:portfolio_assistant/domain/entities/benchmark_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_period_utils.dart';
import 'package:portfolio_assistant/presentation/flows/home/models/chart_time_range.dart';

export 'package:portfolio_assistant/domain/utils/portfolio_period_utils.dart'
    show PeriodPnl;

class BenchmarkPeriodReturns {
  const BenchmarkPeriodReturns({
    required this.portfolioPercent,
    required this.sp500Percent,
    required this.differencePercent,
  });

  final double portfolioPercent;
  final double sp500Percent;
  final double differencePercent;
}

abstract final class HomeChartUtils {
  /// Hasta cuántos días puede tardar una cartera nueva en juntar dos cierres
  /// (un fin de semana largo).
  static const _newPortfolioDays = 5;

  /// El gráfico de una cartera recién cargada. El historial diario se arma
  /// con los cierres desde la primera compra: si compraste hoy (o el fin de
  /// semana, sin mercado) todavía no hay dos y el gráfico quedaba en blanco.
  /// Mientras tanto va una recta entre lo que pagaste y lo que vale ahora.
  ///
  /// `null` si no aplica: ya hay historial, alguna compra no tiene fecha, o
  /// la primera es vieja (ahí faltan datos y una recta sería inventarlos).
  static List<PortfolioHistoryPoint>? newPortfolioHistory({
    required List<PortfolioHistoryPoint> history,
    required PortfolioSummary? summary,
    required DateTime now,
  }) {
    if (history.length >= 2 || summary == null) return null;
    final lots = summary.lots;
    if (lots.isEmpty || lots.any((l) => !l.position.purchaseDateKnown)) {
      return null;
    }
    final first = lots
        .map((l) => l.position.purchaseDate)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final today = DateTime(now.year, now.month, now.day);
    final oldest = DateTime(
      today.year,
      today.month,
      today.day - _newPortfolioDays,
    );
    if (first.isBefore(oldest)) return null;
    return [
      PortfolioHistoryPoint(
        date: DateTime(first.year, first.month, first.day),
        totalValue: summary.totalCostBasis,
        totalCostBasis: summary.totalCostBasis,
      ),
      PortfolioHistoryPoint(
        date: now,
        totalValue: summary.totalValue,
        totalCostBasis: summary.totalCostBasis,
      ),
    ];
  }

  static List<PortfolioHistoryPoint> filterHistory(
    List<PortfolioHistoryPoint> points,
    ChartTimeRange range,
  ) {
    if (points.isEmpty) return points;
    final duration = range.duration;
    if (duration == null) return points;
    return PortfolioPeriodUtils.filterByDuration(points, duration);
  }

  /// Period return from portfolio history, excluding new investments as gains.
  static PeriodPnl periodPnlFromHistory(List<PortfolioHistoryPoint> points) {
    return PortfolioPeriodUtils.periodPnlFromHistory(points);
  }

  /// Total return vs what was invested ([totalCostBasis]).
  static PeriodPnl periodPnl({
    required double currentValue,
    required double totalCostBasis,
  }) {
    final absolute = currentValue - totalCostBasis;
    final percent =
        totalCostBasis > 0 ? (absolute / totalCostBasis) * 100 : 0.0;
    return PeriodPnl(absolute: absolute, percent: percent);
  }

  static List<BenchmarkPoint> filterBenchmark(
    List<BenchmarkPoint> points,
    ChartTimeRange range,
  ) {
    if (points.isEmpty) return points;
    final duration = range.duration;
    final filtered = duration == null
        ? points
        : () {
            final end = points.last.date;
            final start = end.subtract(duration);
            final slice =
                points.where((p) => !p.date.isBefore(start)).toList();
            return slice.length >= 2 ? slice : points;
          }();
    return renormalizeBenchmarkToPeriodStart(filtered);
  }

  /// Re-indexes both series to 100 at the first point of [points].
  static List<BenchmarkPoint> renormalizeBenchmarkToPeriodStart(
    List<BenchmarkPoint> points,
  ) {
    if (points.length < 2) return points;

    final basePortfolio = points.first.portfolioNormalized;
    final baseSp500 = points.first.sp500Normalized;
    if (basePortfolio <= 0 || baseSp500 <= 0) return points;

    return points
        .map(
          (p) => BenchmarkPoint(
            date: p.date,
            portfolioNormalized: (p.portfolioNormalized / basePortfolio) * 100,
            sp500Normalized: (p.sp500Normalized / baseSp500) * 100,
          ),
        )
        .toList();
  }

  static double? sp500PeriodReturnFromBenchmark(List<BenchmarkPoint> points) {
    if (points.length < 2) return null;

    final first = points.first;
    final last = points.last;
    if (first.sp500Normalized <= 0) return null;

    return (last.sp500Normalized / first.sp500Normalized - 1) * 100;
  }

  /// Portfolio return should come from [PeriodPnl] (vs cost basis, same as hero).
  static BenchmarkPeriodReturns? benchmarkComparisonReturns({
    required double portfolioPercent,
    required List<BenchmarkPoint> benchmarkPoints,
  }) {
    final sp500Percent = sp500PeriodReturnFromBenchmark(benchmarkPoints);
    if (sp500Percent == null) return null;

    return BenchmarkPeriodReturns(
      portfolioPercent: portfolioPercent,
      sp500Percent: sp500Percent,
      differencePercent: portfolioPercent - sp500Percent,
    );
  }
}
