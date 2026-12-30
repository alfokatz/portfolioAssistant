enum TradingConnectionStatus {
  notConnected,
  connected,
  reconnectRequired;

  static TradingConnectionStatus fromWire(Object? value) => switch (value) {
    'connected' => connected,
    'reconnect_required' => reconnectRequired,
    _ => notConnected,
  };
}

/// La conexión, y si la cuenta que opera este entorno es la demo.
typedef TradingAccount = ({TradingConnectionStatus status, bool demo});

/// Una compra abierta en eToro. Dos compras de la misma acción son
/// dos filas: eToro vende por compra.
class TradingPosition {
  const TradingPosition({
    required this.positionId,
    required this.ticker,
    required this.units,
    required this.openPrice,
    this.name,
    this.openedAt,
    this.currentPrice,
  });

  final String positionId;
  final String ticker;
  final String? name;
  final double units;
  final double openPrice;
  final DateTime? openedAt;
  final double? currentPrice;

  double get valueUsd => units * (currentPrice ?? openPrice);

  static TradingPosition? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['positionId'];
    final ticker = json['ticker'];
    final units = json['units'];
    final openPrice = json['openPrice'];
    if (id is! String || ticker is! String) return null;
    if (units is! num || openPrice is! num) return null;
    return TradingPosition(
      positionId: id,
      ticker: ticker,
      name: json['name'] as String?,
      units: units.toDouble(),
      openPrice: openPrice.toDouble(),
      openedAt: DateTime.tryParse('${json['openedAt']}'),
      currentPrice: (json['currentPrice'] as num?)?.toDouble(),
    );
  }
}

/// Lo que se puede operar de la cuenta de eToro.
class TradingPortfolio {
  const TradingPortfolio({this.cashUsd, this.positions = const []});

  final double? cashUsd;
  final List<TradingPosition> positions;

  List<TradingPosition> of(String ticker) => [
    for (final p in positions)
      if (p.ticker == ticker) p,
  ];

  factory TradingPortfolio.fromJson(Map<String, Object?> json) =>
      TradingPortfolio(
        cashUsd: (json['cashUsd'] as num?)?.toDouble(),
        positions: [
          if (json['positions'] case final List<Object?> rows)
            ...rows.map(TradingPosition.fromJson).nonNulls,
        ],
      );
}
