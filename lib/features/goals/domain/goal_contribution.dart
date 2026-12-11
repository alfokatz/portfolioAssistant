/// Un aporte a una meta (B6). `outside` es plata de afuera de la app (suma a
/// "lo que tenés afuera" en la misma operación); `invested` es algo que
/// compró para la meta (su valor ya entra por las inversiones vinculadas).
enum GoalContributionKind {
  outside,
  invested;

  static GoalContributionKind fromWire(Object? v) =>
      v == 'invested' ? invested : outside;
}

/// Quién lo cargó: la pantalla, Porty desde el chat, o la sincronización del
/// bróker (siempre confirmado por el usuario).
enum GoalContributionSource {
  app,
  porty,
  sync;

  static GoalContributionSource fromWire(Object? v) => switch (v) {
    'porty' => porty,
    'sync' => sync,
    _ => app,
  };
}

class GoalContribution {
  const GoalContribution({
    required this.id,
    required this.amount,
    required this.contributedOn,
    required this.kind,
    required this.source,
    this.note,
  });

  final String id;

  /// En la moneda de la meta; negativo solo si es [GoalContributionKind.outside].
  final double amount;
  final DateTime contributedOn;
  final GoalContributionKind kind;
  final GoalContributionSource source;

  /// Solo se ve en la pantalla de la meta.
  final String? note;

  /// `null` si la fila viene rota.
  static GoalContribution? fromRow(Map<String, dynamic> row) {
    final id = row['id'];
    final amount = row['amount'];
    final on = DateTime.tryParse('${row['contributed_on']}');
    if (id is! String || amount is! num || on == null) return null;
    final note = row['note'];
    return GoalContribution(
      id: id,
      amount: amount.toDouble(),
      contributedOn: on,
      kind: GoalContributionKind.fromWire(row['kind']),
      source: GoalContributionSource.fromWire(row['source']),
      note: note is String && note.trim().isNotEmpty ? note : null,
    );
  }
}

/// Una compra nueva de la sincronización que podría ser un aporte a una meta.
/// Nunca se guarda sin que el usuario confirme.
class GoalContributionCandidate {
  const GoalContributionCandidate({
    required this.goalId,
    required this.positionId,
    required this.ticker,
    required this.quantity,
    required this.amountUsd,
    required this.purchaseDate,
  });

  final String goalId;
  final String positionId;
  final String ticker;
  final double quantity;
  final double amountUsd;
  final DateTime purchaseDate;

  static GoalContributionCandidate? fromRow(Map<String, dynamic> row) {
    final goal = row['goal_id'];
    final pos = row['position_id'];
    final ticker = row['ticker'];
    final qty = row['quantity'];
    final amount = row['amount_usd'];
    final date = DateTime.tryParse('${row['purchase_date']}');
    if (goal is! String ||
        pos is! String ||
        ticker is! String ||
        qty is! num ||
        amount is! num ||
        date == null) {
      return null;
    }
    return GoalContributionCandidate(
      goalId: goal,
      positionId: pos,
      ticker: ticker,
      quantity: qty.toDouble(),
      amountUsd: amount.toDouble(),
      purchaseDate: date,
    );
  }
}

/// Lo que devuelve `goal_contribution_add`.
class GoalContributionAdded {
  const GoalContributionAdded({
    required this.id,
    required this.externalSavings,
  });

  final String id;
  final double externalSavings;
}
