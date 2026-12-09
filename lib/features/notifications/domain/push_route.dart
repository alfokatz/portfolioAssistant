/// A dónde lleva una notificación al tocarla. Sale del `data` del mensaje
/// de FCM, que arma `notify-dispatch` (templates.ts: `route` + args).
sealed class PushRoute {
  const PushRoute();

  /// `null` si el mensaje no trae una ruta que la app conozca (una versión
  /// vieja de la app con un tipo nuevo): se abre la app y nada más.
  static PushRoute? fromData(Map<String, dynamic> data) {
    String? arg(String key) {
      final value = data[key];
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return switch (arg('route')) {
      'home' => const PushRouteHome(),
      'weekly_report' => const PushRouteWeeklyReport(),
      'daily_brief' => PushRouteDailyBrief(day: PushRouteDailyBrief.validDay(arg('day'))),
      'etoro' => const PushRouteEtoro(),
      'notification_settings' => const PushRouteNotificationSettings(),
      'alerts' => const PushRoutePriceAlerts(),
      'allocation' => const PushRouteAllocation(),
      'ticker' when arg('ticker') != null => PushRouteTicker(
        arg('ticker')!,
        alertId: arg('alert_id'),
      ),
      'assistant' => PushRouteAssistant(arg('question')),
      'porty_message' when arg('message_id') != null => PushRoutePortyMessage(
        arg('message_id')!,
      ),
      _ => null,
    };
  }
}

class PushRouteHome extends PushRoute {
  const PushRouteHome();
}

class PushRouteWeeklyReport extends PushRoute {
  const PushRouteWeeklyReport();
}

/// El brief del día (`route: daily_brief`, `routeArgs: {day}`).
class PushRouteDailyBrief extends PushRoute {
  const PushRouteDailyBrief({this.day});

  /// `YYYY-MM-DD`; sin valor (o con uno mal formado), el de hoy.
  final String? day;

  static final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static String? validDay(String? raw) =>
      raw != null && _day.hasMatch(raw) ? raw : null;
}

class PushRouteEtoro extends PushRoute {
  const PushRouteEtoro();
}

class PushRouteNotificationSettings extends PushRoute {
  const PushRouteNotificationSettings();
}

class PushRoutePriceAlerts extends PushRoute {
  const PushRoutePriceAlerts();
}

/// El plan de cartera (la cartera se alejó del plan).
class PushRouteAllocation extends PushRoute {
  const PushRouteAllocation();
}

/// El detalle de la posición si la tiene; si no, la lista de alertas.
class PushRouteTicker extends PushRoute {
  const PushRouteTicker(this.ticker, {this.alertId});

  final String ticker;
  final String? alertId;
}

/// El chat con una pregunta cargada ("¿Por qué se mueve NVDA hoy?").
class PushRouteAssistant extends PushRoute {
  const PushRouteAssistant(this.question);

  final String? question;
}

/// Un mensaje de Porty de la bandeja (`route: porty_message`,
/// `routeArgs: {message_id}`): un pedido agendado que llegó o un aviso.
class PushRoutePortyMessage extends PushRoute {
  const PushRoutePortyMessage(this.messageId);

  final String messageId;
}

/// Un mensaje recibido: lo que hace falta para mostrarlo dentro de la app y
/// para abrirlo.
class PushMessage {
  const PushMessage({
    required this.data,
    this.title,
    this.body,
  });

  final Map<String, dynamic> data;
  final String? title;
  final String? body;

  String? get kind => data['kind'] as String?;

  /// Id del registro en `notification_log` (métrica de apertura).
  int? get logId => int.tryParse('${data['log_id'] ?? ''}');

  PushRoute? get route => PushRoute.fromData(data);
}
