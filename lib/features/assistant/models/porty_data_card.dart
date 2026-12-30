import 'package:portfolio_assistant/features/assistant/tools/practice_tools.dart';
import 'package:portfolio_assistant/features/dividends/domain/dividend_estimate.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_xray.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/domain/holding_change_simulation.dart';

/// Una tarjeta que la app agrega debajo de la respuesta (tanda 3a, §4.5):
/// fuera del catálogo, así los números, la fecha y los rótulos obligatorios
/// los pone el código y no dependen de que el modelo se acuerde. Solo en
/// memoria: no se guardan con el chat.
sealed class PortyDataCard {
  const PortyDataCard();

  /// Nombre estable (para `key`s y tests).
  String get kind;
}

/// B4: rayos X y costos de los fondos.
class XrayCard extends PortyDataCard {
  const XrayCard(this.xray);

  final PortfolioXray xray;

  @override
  String get kind => 'xray';
}

/// B5: dividendos estimados a 12 meses.
class DividendCard extends PortyDataCard {
  const DividendCard(this.estimate);

  final DividendEstimate estimate;

  @override
  String get kind => 'dividends';
}

/// B3a: "¿y si sumo/vendo X?". El ticker y el lado salen del [result].
class SimulationCard extends PortyDataCard {
  const SimulationCard(this.result);

  final SimResult result;

  String get ticker => result.ticker;
  SimSide get side => result.side;

  @override
  String get kind => 'simulation';
}

/// B3b: el botón "Importar resumen o captura". No lleva datos: el archivo, el
/// texto extraído y las filas nunca entran en la conversación (O4).
class ImportOfferCard extends PortyDataCard {
  const ImportOfferCard();

  @override
  String get kind => 'import_offer';
}

/// Una orden de práctica para confirmar (dinero virtual). Lleva solo lo que
/// pidió el usuario: el precio lo pide la tarjeta.
class PracticeOrderCard extends PortyDataCard {
  const PracticeOrderCard(this.draft);

  final PracticeOrderDraft draft;

  @override
  String get kind => 'practice_order';
}

/// B2 (tanda 3b): "Tu rendimiento (por precio)". El cuerpo es
/// `PricePerformanceView`, que lleva siempre el título, el aviso y la base del
/// S&P 500; acá los números salen de lo que calculó la tool.
class PerformanceCard extends PortyDataCard {
  const PerformanceCard(this.performance);

  final PricePerformance performance;

  @override
  String get kind => 'performance';
}
