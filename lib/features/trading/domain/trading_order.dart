/// Comprar y vender en la cuenta de eToro del usuario. La cuenta es la REAL,
/// salvo que el servidor diga que ese entorno opera la demo. La cartera de
/// Porty se actualiza con la sincronización de eToro, nunca desde acá.
library;

enum TradingSide {
  buy,
  sell;

  static TradingSide fromWire(Object? value) =>
      value == 'sell' ? TradingSide.sell : TradingSide.buy;
}

/// Desde dónde se armó la orden (para medir).
enum TradingOrigin { screen, chat }

enum TradingOrderStatus {
  previewed,
  cancelled,
  expired,
  submitting,
  accepted,

  /// eToro no contestó: la orden puede existir. Nunca se vuelve a mandar.
  unknown,
  filled,
  rejected,

  /// Pasaron 10 minutos y no se pudo averiguar.
  unresolved;

  static TradingOrderStatus fromWire(Object? value) =>
      TradingOrderStatus.values.asNameMap()[value] ??
      // Un estado que esta versión no conoce no es un éxito ni un fracaso.
      TradingOrderStatus.unknown;

  /// Mandada y sin resultado todavía.
  bool get isInFlight =>
      this == submitting || this == accepted || this == unknown;
}

double? _double(Object? v) => (v is num && v.isFinite) ? v.toDouble() : null;

/// Una orden tal como la arma y la resuelve el servidor (`trading`).
class TradingOrder {
  const TradingOrder({
    required this.id,
    required this.side,
    required this.ticker,
    required this.status,
    required this.quotePrice,
    this.demo = false,
    this.companyName,
    this.amountUsd,
    this.units,
    this.positionId,
    this.estimatedUnits,
    this.estimatedCostUsd,
    this.cashAfterUsd,
    this.weightAfterPct,
    this.rejectReason,
    this.filledPrice,
    this.filledUnits,
    this.expiresAt,
    this.createdAt,
  });

  final String id;
  final TradingSide side;
  final String ticker;
  final String? companyName;
  final TradingOrderStatus status;

  /// Dinero virtual. Ante la duda es `false`: nunca se le dice "virtual" a la
  /// plata del usuario.
  final bool demo;

  /// Compra: cuánto. Venta: `null`.
  final double? amountUsd;

  /// Venta: cuántas acciones; `null` = toda la compra.
  final double? units;
  final String? positionId;

  /// El precio que se mostró.
  final double quotePrice;
  final double? estimatedUnits;

  /// `null`: eToro no lo informó.
  final double? estimatedCostUsd;
  final double? cashAfterUsd;

  /// Peso en la cuenta después de la orden.
  final double? weightAfterPct;
  final String? rejectReason;
  final double? filledPrice;
  final double? filledUnits;
  final DateTime? expiresAt;
  final DateTime? createdAt;

  /// Lo que va a entrar o salir, estimado con el precio mostrado.
  double get estimatedTotalUsd =>
      amountUsd ?? (estimatedUnits ?? units ?? 0) * quotePrice;

  /// Respuesta de la edge function (camelCase). `null` si le falta algo sin
  /// lo cual no se puede mostrar.
  static TradingOrder? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final ticker = json['ticker'];
    final price = _double(json['quotePrice']);
    if (id is! String || ticker is! String || price == null) return null;
    return TradingOrder(
      id: id,
      side: TradingSide.fromWire(json['side']),
      ticker: ticker,
      companyName: json['companyName'] as String?,
      status: TradingOrderStatus.fromWire(json['status']),
      amountUsd: _double(json['amountUsd']),
      units: _double(json['units']),
      positionId: json['positionId'] as String?,
      demo: json['environment'] == 'demo',
      quotePrice: price,
      estimatedUnits: _double(json['estimatedUnits']),
      estimatedCostUsd: _double(json['estimatedCostUsd']),
      cashAfterUsd: _double(json['cashAfterUsd']),
      weightAfterPct: _double(json['weightAfterPct']),
      rejectReason: json['rejectReason'] as String?,
      filledPrice: _double(json['filledPrice']),
      filledUnits: _double(json['filledUnits']),
      expiresAt: DateTime.tryParse('${json['expiresAt']}'),
    );
  }

  /// Fila de `trading_orders`, para la lista de órdenes recientes.
  static TradingOrder? fromRow(Map<String, dynamic> row) {
    final order = fromJson({
      'id': row['id'],
      'environment': row['environment'],
      'side': row['side'],
      'ticker': row['ticker'],
      'companyName': row['company_name'],
      'status': row['status'],
      'amountUsd': row['amount_usd'],
      'units': row['units'],
      'positionId': row['position_id'],
      'quotePrice': row['quote_price'],
      'rejectReason': row['reject_reason'],
      'filledPrice': row['filled_price'],
      'filledUnits': row['filled_units'],
      'expiresAt': row['expires_at'],
      if (row['preview'] is Map) ...{
        for (final MapEntry(:key, :value) in (row['preview'] as Map).entries)
          '$key': value,
      },
    });
    return order?._copy(createdAt: DateTime.tryParse('${row['created_at']}'));
  }

  TradingOrder withStatus(TradingOrderStatus status) => _copy(status: status);

  TradingOrder _copy({TradingOrderStatus? status, DateTime? createdAt}) =>
      TradingOrder(
        id: id,
        demo: demo,
        side: side,
        ticker: ticker,
        companyName: companyName,
        status: status ?? this.status,
        amountUsd: amountUsd,
        units: units,
        positionId: positionId,
        quotePrice: quotePrice,
        estimatedUnits: estimatedUnits,
        estimatedCostUsd: estimatedCostUsd,
        cashAfterUsd: cashAfterUsd,
        weightAfterPct: weightAfterPct,
        rejectReason: rejectReason,
        filledPrice: filledPrice,
        filledUnits: filledUnits,
        expiresAt: expiresAt,
        createdAt: createdAt ?? this.createdAt,
      );
}

/// Lo que pidió el usuario. [id] identifica el pedido (el servidor devuelve
/// el mismo borrador si llega dos veces) y es su identidad en la app.
sealed class TradingRequest {
  const TradingRequest({required this.id, required this.origin});

  final String id;
  final TradingOrigin origin;

  TradingSide get side;
  Map<String, Object?> get _fields;

  /// El cuerpo de `/orders/preview`. [requestId] cambia al pedir un precio
  /// nuevo para el mismo pedido.
  Map<String, Object?> toJson({required String requestId}) => {
    'clientRequestId': requestId,
    'origin': origin.name,
    'side': side.name,
    ..._fields,
  };

  @override
  bool operator ==(Object other) => other is TradingRequest && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class TradingBuyRequest extends TradingRequest {
  const TradingBuyRequest({
    required super.id,
    required super.origin,
    required this.ticker,
    required this.amountUsd,
  });

  final String ticker;
  final double amountUsd;

  @override
  TradingSide get side => TradingSide.buy;

  @override
  Map<String, Object?> get _fields => {
    'ticker': ticker,
    'amountUsd': amountUsd,
  };
}

class TradingSellRequest extends TradingRequest {
  const TradingSellRequest({
    required super.id,
    required super.origin,
    required this.positionId,
    this.units,
  });

  final String positionId;

  /// `null` = toda la compra.
  final double? units;

  @override
  TradingSide get side => TradingSide.sell;

  @override
  Map<String, Object?> get _fields => {
    'positionId': positionId,
    if (units != null) 'units': units,
  };
}
