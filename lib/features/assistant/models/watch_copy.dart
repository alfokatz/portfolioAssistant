import 'package:easy_localization/easy_localization.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';

/// Cómo se nombra en la card del chat lo que Porty vigila ("Que NVDA se mueva
/// 5% o más en el día"). Usa las mismas claves `porty_watch_kind_*` que la
/// pantalla (`PortyWatchCopy.title`): si el servidor suma un tipo, se suma en
/// los dos lugares.
abstract final class AssistantWatchCopy {
  static const defaultConcentration = 40;
  static const defaultMove = 5;

  static String title(PortyWatchKind kind, Map<String, Object?> params) {
    final ticker = _text(params['ticker']);
    final threshold = params['threshold'];
    final hasTicker = ticker != null;
    final args = {
      'ticker': ticker ?? '',
      'threshold':
          '${threshold is num ? threshold.toInt() : (kind == PortyWatchKind.concentration ? defaultConcentration : defaultMove)}',
    };
    final key = switch (kind) {
      PortyWatchKind.concentration => 'porty_watch_kind_concentration',
      PortyWatchKind.goalPace => 'porty_watch_kind_goal_pace',
      PortyWatchKind.alertNear =>
        hasTicker
            ? 'porty_watch_kind_alert_near_ticker'
            : 'porty_watch_kind_alert_near',
      PortyWatchKind.topicMove => 'porty_watch_kind_topic_move',
      PortyWatchKind.planDrift => 'porty_watch_kind_plan_drift',
      PortyWatchKind.earningsSoon =>
        hasTicker
            ? 'porty_watch_kind_earnings_soon_ticker'
            : 'porty_watch_kind_earnings_soon',
      PortyWatchKind.bigMove =>
        hasTicker
            ? 'porty_watch_kind_big_move_ticker'
            : 'porty_watch_kind_big_move',
    };
    return key.tr(namedArgs: args);
  }

  static String? _text(Object? v) {
    final s = v is String ? v.trim() : null;
    return s == null || s.isEmpty ? null : s;
  }
}
