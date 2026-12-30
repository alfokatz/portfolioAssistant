import 'package:portfolio_assistant/features/statement_import/domain/import_row.dart';

/// Qué pregunta Porty antes de importar. Una duda se pregunta: nunca se
/// completa sola.
enum ImportQuestionKind {
  /// Fechas como 01/02/2024 en un archivo: una respuesta vale para todas.
  dateOrder,

  /// Varias sin fecha: ¿fue el mismo día?
  dates,
  ticker,
  unit,
  amountKind,
  quantity,
  quantityUnsure,
  date,
  split,
  price,
  priceOdd,
}

class ImportQuestion {
  const ImportQuestion(this.kind, this.rows);

  final ImportQuestionKind kind;

  /// Las filas que resuelve. En las preguntas de una sola, [row].
  final List<ImportRow> rows;

  ImportRow get row => rows.first;

  /// Cambia cuando cambia la pregunta (para animar el cambio).
  String get key => '${kind.name}-${rows.map((r) => r.id).join('-')}';

  static const _byIssue = {
    ImportIssue.unknownTicker: ImportQuestionKind.ticker,
    ImportIssue.unit: ImportQuestionKind.unit,
    ImportIssue.amountKind: ImportQuestionKind.amountKind,
    ImportIssue.date: ImportQuestionKind.date,
    ImportIssue.dateOrder: ImportQuestionKind.dateOrder,
    ImportIssue.price: ImportQuestionKind.price,
    ImportIssue.quantity: ImportQuestionKind.quantity,
    ImportIssue.quantityUnsure: ImportQuestionKind.quantityUnsure,
    ImportIssue.split: ImportQuestionKind.split,
    ImportIssue.priceOdd: ImportQuestionKind.priceOdd,
  };

  /// La primera duda de una fila. El orden importa: sin ticker no hay
  /// precio, y sin fecha no se puede calcular la cantidad de un monto.
  static ImportQuestionKind? _next(Set<ImportIssue> issues) {
    for (final MapEntry(key: issue, value: kind) in _byIssue.entries) {
      if (issues.contains(issue)) return kind;
    }
    return null;
  }

  /// Las preguntas pendientes de [rows], cada una con las dudas que cuentan
  /// para importarla. Con [oneByOne], las fechas se preguntan de a una.
  static List<ImportQuestion> of(
    List<(ImportRow, Set<ImportIssue>)> rows, {
    bool oneByOne = false,
  }) {
    final out = <ImportQuestion>[];
    final order = [
      for (final (r, issues) in rows)
        if (issues.contains(ImportIssue.dateOrder)) r,
    ];
    if (order.isNotEmpty) {
      out.add(ImportQuestion(ImportQuestionKind.dateOrder, order));
    }
    final next = [
      for (final (r, issues) in rows)
        if (_next({...issues}..remove(ImportIssue.dateOrder)) case final kind?)
          (r, kind),
    ];
    final undated = [
      for (final (r, kind) in next)
        if (kind == ImportQuestionKind.date && r.dateHint == null) r,
    ];
    final together = !oneByOne && undated.length > 1;
    for (final (r, kind) in next) {
      if (together && undated.contains(r)) {
        if (r == undated.first) {
          out.add(ImportQuestion(ImportQuestionKind.dates, undated));
        }
        continue;
      }
      out.add(ImportQuestion(kind, [r]));
    }
    return out;
  }
}
