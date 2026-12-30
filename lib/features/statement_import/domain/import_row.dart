import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/domain/utils/quote_currency.dart';

/// De dónde salieron las filas (lo devuelve `statement-import`).
enum ImportSource {
  /// CSV con columnas reconocibles: sin IA y sin consumir consultas.
  csv,

  /// La IA leyó el archivo (consumió una consulta del plan).
  ai;

  static ImportSource fromWire(Object? value) =>
      value == 'ai' ? ImportSource.ai : ImportSource.csv;
}

/// Aviso del servidor para la vista previa. [type] es estable:
/// `skipped_rows`, `cash_skipped`, `ambiguous_dates`, `truncated`,
/// `non_usd_currency`, `oversold`.
class ImportWarning {
  const ImportWarning({
    required this.type,
    this.count,
    this.currencies = const [],
    this.tickers = const [],
  });

  final String type;
  final int? count;
  final List<String> currencies;

  /// Los de `oversold`.
  final List<String> tickers;

  static ImportWarning? fromJson(Object? json) {
    if (json is! Map) return null;
    final type = json['type'];
    if (type is! String) return null;
    final count = json['count'] ?? json['limit'];
    final currencies = json['currencies'];
    return ImportWarning(
      type: type,
      count: count is num ? count.toInt() : null,
      currencies:
          currencies is List
              ? currencies.whereType<String>().toList()
              : const [],
      tickers: switch (json['tickers']) {
        final List<Object?> t => t.whereType<String>().toList(),
        _ => const [],
      },
    );
  }
}

/// Lo que encontró el servidor en el archivo.
class StatementReadResult {
  const StatementReadResult({
    required this.source,
    required this.rows,
    this.warnings = const [],
  });

  final ImportSource source;
  final List<ImportRow> rows;
  final List<ImportWarning> warnings;

  static StatementReadResult fromJson(Map<String, Object?> json) {
    final rows = json['rows'];
    final warnings = json['warnings'];
    return StatementReadResult(
      source: ImportSource.fromWire(json['source']),
      rows: [
        if (rows is List)
          for (final (i, r) in rows.indexed)
            if (ImportRow.fromJson(r, id: i) case final row?) row,
      ],
      warnings: [
        if (warnings is List)
          for (final w in warnings)
            if (ImportWarning.fromJson(w) case final warning?) warning,
      ],
    );
  }
}

/// Qué es un monto en plata: lo que puso al comprar (se divide por el precio
/// de ese día) o lo que vale hoy (por el de hoy).
enum AmountKind {
  invested,
  currentValue;

  static AmountKind? fromWire(Object? value) => switch (value) {
    'invested' => AmountKind.invested,
    'current_value' => AmountKind.currentValue,
    _ => null,
  };
}

/// Una fecha dicha a medias ("un día de 2025", "en marzo"): entre qué días
/// fue. Porty pregunta el día.
class DateHint {
  const DateHint(this.from, this.to);

  final DateTime from;
  final DateTime to;

  /// El día del medio: lo que se usa si el usuario no se acuerda.
  DateTime get middle {
    final m = from.add(Duration(days: to.difference(from).inDays ~/ 2));
    return DateTime(m.year, m.month, m.day);
  }

  bool get isWholeYear =>
      from.year == to.year && to.difference(from).inDays >= 300;

  bool get isOneMonth => from.year == to.year && from.month == to.month;

  @override
  bool operator ==(Object other) =>
      other is DateHint && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// Una posición de la vista previa. El usuario la puede corregir o
/// descartar antes de importar.
class ImportRow {
  const ImportRow({
    required this.id,
    required this.ticker,
    required this.quantity,
    this.name,
    this.purchasePrice,
    this.purchaseDate,
    this.currency,
    this.included = true,
    this.quote = QuoteCheck.pending,
    this.amount,
    this.amountKind,
    this.quantityFromAmount = false,
    this.filePrice,
    this.dateHint,
    this.altDate,
    this.dateApprox = false,
    this.unclearNumber,
    this.quantityUnsure = false,
    this.isPurchase = false,
    this.priceFromDate = false,
    this.closeOnDate,
    this.priceOdd = false,
    this.priceConfirmed = false,
    this.splitFactor = 1,
    this.splitConfirmed = false,
  });

  /// Identificador local (posición en el archivo), para editar la fila.
  final int id;
  final String ticker;
  final String? name;
  final double quantity;

  /// En dólares, por unidad: lo que se guarda.
  final double? purchasePrice;
  final DateTime? purchaseDate;

  /// La moneda del costo (y del monto) según el archivo.
  final String? currency;

  /// El precio de compra tal como estaba en el archivo, si no estaba en
  /// dólares: [purchasePrice] sale de acá con el cambio del día de la compra.
  /// `null` si ya venía en dólares o si el usuario lo corrigió a mano.
  final double? filePrice;

  /// El usuario la deja en la importación.
  final bool included;

  /// Si Porty encontró cotización para el ticker.
  final QuoteCheck quote;

  /// Lo que dijo en dinero ("500 dólares de VOO") cuando no dijo unidades
  /// (lo que escribe o una captura): la cantidad sale de dividirlo por el
  /// precio que corresponda ([amountKind]).
  final double? amount;

  /// `null` = no se sabe si es lo que puso o lo que vale hoy: se pregunta.
  final AmountKind? amountKind;

  /// La cantidad salió de [amount] (la vista previa lo aclara).
  final bool quantityFromAmount;

  /// Lo que dijo de la fecha, si no dijo el día.
  final DateHint? dateHint;

  /// La otra lectura de una fecha como 01/02/2024 (día/mes o mes/día).
  final DateTime? altDate;

  /// El usuario no se acuerda del día: la fecha es aproximada.
  final bool dateApprox;

  /// Un número sin decir si son acciones o plata ("500 de VOO").
  final double? unclearNumber;

  /// Lo dijo más o menos ("unas 10").
  final bool quantityUnsure;

  /// Contó una compra puntual ("compré 3 el 5 de mayo") y no el total que
  /// tiene: se suma a lo que ya haya en la cartera.
  final bool isPurchase;

  /// El precio no lo dijo nadie: es el cierre de [purchaseDate], y cambia
  /// con ella.
  final bool priceFromDate;

  /// El cierre de [purchaseDate]. `null` = no se sabe.
  final double? closeOnDate;

  /// El precio que dijo no se parece a ninguno desde esa fecha.
  final bool priceOdd;
  final bool priceConfirmed;

  /// Splits desde la compra: una acción de entonces son estas de hoy.
  final double splitFactor;

  /// Ya dijo si la cantidad es de antes o de después del split.
  final bool splitConfirmed;

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  static ImportRow? fromJson(Object? json, {required int id}) {
    if (json is! Map) return null;
    final ticker = json['ticker'];
    final quantity = json['quantity'];
    if (ticker is! String || ticker.trim().isEmpty || quantity is! num) {
      return null;
    }
    final price = json['purchase_price'];
    final name = json['name'];
    final currency = json['currency'];
    final amount = json['amount'];
    final unclear = json['unclear_number'];
    final from = _date(json['date_from']);
    final to = _date(json['date_to']);
    final normalized = PortfolioCalculator.normalizeTicker(ticker);
    final code =
        currency is String && currency.trim().isNotEmpty
            ? currency.trim().toUpperCase()
            : null;
    // Sin moneda en el archivo, el precio está en la del mercado: en dólares
    // solo si el ticker es de EE. UU.
    final isUsd =
        code == null ? QuoteCurrency.isUsd(normalized) : code == 'USD';
    final paid = price is num && price > 0 ? price.toDouble() : null;
    return ImportRow(
      id: id,
      ticker: normalized,
      name: name is String && name.trim().isNotEmpty ? name.trim() : null,
      quantity: quantity.toDouble(),
      purchasePrice: isUsd ? paid : null,
      filePrice: isUsd ? null : paid,
      purchaseDate: _date(json['purchase_date']),
      currency: code,
      amount: amount is num && amount > 0 ? amount.toDouble() : null,
      amountKind: AmountKind.fromWire(json['amount_kind']),
      dateHint:
          from != null && to != null && !to.isBefore(from)
              ? DateHint(from, to)
              : null,
      altDate: _date(json['alt_date']),
      unclearNumber: unclear is num && unclear > 0 ? unclear.toDouble() : null,
      quantityUnsure: json['quantity_unsure'] == true,
      isPurchase: json['is_purchase'] == true,
    );
  }

  /// Dijo plata y no unidades.
  bool get usesAmount =>
      amount != null && (quantityFromAmount || quantity <= 0);

  /// Lo que falta (o hay que confirmar) para poder importarla.
  Set<ImportIssue> get issues => {
    if (quote == QuoteCheck.notFound) ImportIssue.unknownTicker,
    if (unclearNumber != null) ImportIssue.unit,
    if (usesAmount && amountKind == null) ImportIssue.amountKind,
    if (!(quantity > 0)) ImportIssue.quantity,
    if (quantityUnsure) ImportIssue.quantityUnsure,
    if (altDate != null) ImportIssue.dateOrder,
    if (purchaseDate == null) ImportIssue.date,
    if (needsSplitAnswer) ImportIssue.split,
    if (purchasePrice == null || !(purchasePrice! > 0)) ImportIssue.price,
    if (priceOdd && !priceConfirmed) ImportIssue.priceOdd,
  };

  /// La cantidad que dijo puede ser la de antes de un split. Lo calculado
  /// desde un monto ya está en acciones de hoy.
  bool get needsSplitAnswer =>
      splitFactor != 1 && !splitConfirmed && !usesAmount && quantity > 0;

  bool get isReady => issues.isEmpty;

  /// La moneda del archivo no es dólar.
  bool get hasForeignCurrency => currency != null && currency != 'USD';

  static const _keep = Object();

  ImportRow copyWith({
    String? ticker,
    double? quantity,
    Object? purchasePrice = _keep,
    DateTime? purchaseDate,
    bool? included,
    QuoteCheck? quote,
    bool? quantityFromAmount,
    String? currency,
    Object? filePrice = _keep,
    Object? amount = _keep,
    Object? amountKind = _keep,
    Object? dateHint = _keep,
    Object? altDate = _keep,
    bool? dateApprox,
    Object? unclearNumber = _keep,
    bool? quantityUnsure,
    bool? isPurchase,
    bool? priceFromDate,
    Object? closeOnDate = _keep,
    bool? priceOdd,
    bool? priceConfirmed,
    double? splitFactor,
    bool? splitConfirmed,
  }) {
    T? pick<T>(Object? next, T? old) =>
        identical(next, _keep) ? old : next as T?;
    return ImportRow(
      id: id,
      ticker: ticker ?? this.ticker,
      name: ticker != null && ticker != this.ticker ? null : name,
      quantity: quantity ?? this.quantity,
      purchasePrice: pick(purchasePrice, this.purchasePrice),
      purchaseDate: purchaseDate ?? this.purchaseDate,
      currency: currency ?? this.currency,
      filePrice: pick(filePrice, this.filePrice),
      included: included ?? this.included,
      amount: pick(amount, this.amount),
      amountKind: pick(amountKind, this.amountKind),
      quantityFromAmount: quantityFromAmount ?? this.quantityFromAmount,
      dateHint: pick(dateHint, this.dateHint),
      altDate: pick(altDate, this.altDate),
      dateApprox: dateApprox ?? this.dateApprox,
      unclearNumber: pick(unclearNumber, this.unclearNumber),
      quantityUnsure: quantityUnsure ?? this.quantityUnsure,
      isPurchase: isPurchase ?? this.isPurchase,
      priceFromDate: priceFromDate ?? this.priceFromDate,
      closeOnDate: pick(closeOnDate, this.closeOnDate),
      priceOdd: priceOdd ?? this.priceOdd,
      priceConfirmed: priceConfirmed ?? this.priceConfirmed,
      splitFactor: splitFactor ?? this.splitFactor,
      splitConfirmed: splitConfirmed ?? this.splitConfirmed,
      // Cambiar el ticker obliga a volver a buscar su cotización.
      quote:
          quote ??
          (ticker != null && ticker != this.ticker
              ? QuoteCheck.pending
              : this.quote),
    );
  }

  // --- Correcciones del usuario -------------------------------------------

  /// Otro ticker: el precio que salía de la fecha ya no vale.
  ImportRow withTicker(String next) =>
      next == ticker
          ? this
          : copyWith(
            ticker: next,
            purchasePrice: priceFromDate ? null : purchasePrice,
            closeOnDate: null,
            priceOdd: false,
            splitFactor: 1,
            splitConfirmed: false,
          );

  /// Escribió las unidades: ya no salen de un monto.
  ImportRow withQuantity(double next) => copyWith(
    quantity: next,
    amount: null,
    amountKind: null,
    quantityFromAmount: false,
    unclearNumber: null,
    quantityUnsure: false,
    // Si hubo un split después de la compra, vuelve a ser una duda.
    splitConfirmed: false,
  );

  /// Escribió plata: la cantidad se calcula.
  ImportRow withAmount(double next, AmountKind kind) => copyWith(
    amount: next,
    amountKind: kind,
    quantity: 0,
    quantityFromAmount: true,
    unclearNumber: null,
    quantityUnsure: false,
  );

  /// Escribió el precio, en dólares: manda el suyo.
  ImportRow withPrice(double next) => copyWith(
    purchasePrice: next,
    filePrice: null,
    priceFromDate: false,
    priceOdd: false,
    priceConfirmed: true,
  );

  /// Que el precio salga de la fecha.
  ImportRow withPriceOfDate() => copyWith(
    purchasePrice: closeOnDate,
    filePrice: null,
    priceFromDate: true,
    priceOdd: false,
    priceConfirmed: false,
  );

  /// Otra fecha: lo que dependía de la anterior se vuelve a calcular.
  ImportRow withDate(DateTime next, {bool approx = false}) {
    if (next == purchaseDate && altDate == null) return this;
    return copyWith(
      purchaseDate: next,
      dateApprox: approx,
      altDate: null,
      closeOnDate: null,
      // Lo que salía de la fecha anterior no se queda mientras se busca.
      purchasePrice: priceFromDate ? null : purchasePrice,
      quantity:
          quantityFromAmount && amountKind == AmountKind.invested ? 0 : null,
    );
  }
}

enum QuoteCheck { pending, found, notFound }

enum ImportIssue {
  unknownTicker,

  /// Un número sin decir si son acciones o plata.
  unit,

  /// Un monto sin decir si es lo que puso o lo que vale hoy.
  amountKind,
  quantity,

  /// "Unas 10".
  quantityUnsure,

  /// Día/mes o mes/día.
  dateOrder,
  date,
  split,
  price,

  /// Precio que no se parece a ninguno desde esa fecha.
  priceOdd,
}
