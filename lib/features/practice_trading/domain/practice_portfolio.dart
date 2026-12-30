enum PracticeConnectionStatus {
  notConnected,
  connected,
  reconnectRequired;

  static PracticeConnectionStatus fromWire(Object? value) => switch (value) {
    'connected' => connected,
    'reconnect_required' => reconnectRequired,
    _ => notConnected,
  };
}

/// Una compra abierta en la cuenta demo. Dos compras de la misma acción son
/// dos filas: eToro vende por compra.
class PracticePosition {
  const PracticePosition({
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

  static PracticePosition? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['positionId'];
    final ticker = json['ticker'];
    final units = json['units'];
    final openPrice = json['openPrice'];
    if (id is! String || ticker is! String) return null;
    if (units is! num || openPrice is! num) return null;
    return PracticePosition(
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

/// La cuenta demo. Vive aparte de la cartera del usuario: nunca se suma.
class PracticePortfolio {
  const PracticePortfolio({this.cashUsd, this.positions = const []});

  final double? cashUsd;
  final List<PracticePosition> positions;

  List<PracticePosition> of(String ticker) => [
    for (final p in positions)
      if (p.ticker == ticker) p,
  ];

  factory PracticePortfolio.fromJson(Map<String, Object?> json) =>
      PracticePortfolio(
        cashUsd: (json['cashUsd'] as num?)?.toDouble(),
        positions: [
          if (json['positions'] case final List<Object?> rows)
            ...rows.map(PracticePosition.fromJson).nonNulls,
        ],
      );
}
