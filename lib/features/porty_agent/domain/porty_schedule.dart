import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agenda_contract.dart';

/// Qué hace Porty cuando llega la hora (`porty_schedules.template`).
enum PortyScheduleTemplate {
  reminder('reminder'),
  weeklyRecap('weekly_recap'),
  earningsRecap('earnings_recap'),
  goalCheck('goal_check'),
  planCheck('plan_check'),
  tickerCheck('ticker_check');

  const PortyScheduleTemplate(this.wire);
  final String wire;

  static PortyScheduleTemplate? parse(Object? v) {
    for (final e in values) {
      if (e.wire == v) return e;
    }
    return null;
  }

  /// Necesita al menos un ticker.
  bool get needsTicker => this == earningsRecap || this == tickerCheck;

  /// Necesita una meta.
  bool get needsGoal => this == goalCheck;
}

/// Cada cuánto (`porty_schedules.cadence`).
enum PortyScheduleCadence {
  once('once'),
  daily('daily'),
  weekly('weekly'),
  monthly('monthly'),
  onEvent('on_event');

  const PortyScheduleCadence(this.wire);
  final String wire;

  static PortyScheduleCadence? parse(Object? v) {
    for (final e in values) {
      if (e.wire == v) return e;
    }
    return null;
  }
}

enum PortyScheduleStatus {
  active(PortyAgendaContract.statusActive),
  paused(PortyAgendaContract.statusPaused),
  done(PortyAgendaContract.statusDone),
  cancelled(PortyAgendaContract.statusCancelled),
  failed(PortyAgendaContract.statusFailed);

  const PortyScheduleStatus(this.wire);
  final String wire;

  static PortyScheduleStatus? parse(Object? v) {
    for (final e in values) {
      if (e.wire == v) return e;
    }
    return null;
  }
}

/// Por qué un pedido no corre (`status_reason`): `plan` (bajó de plan),
/// `failures` (3 fallas seguidas), `user` (lo pausó el usuario).
abstract final class PortyScheduleReason {
  static const plan = 'plan';
  static const failures = 'failures';
  static const user = 'user';
}

/// Un pedido agendado: una fila de `porty_schedules` (RLS: cada usuario las
/// suyas). Lo crea el chat (`source = chat`) o el usuario; Porty lo corre
/// desde el servidor. Inmutable.
class PortySchedule {
  const PortySchedule({
    required this.id,
    required this.template,
    required this.title,
    required this.cadence,
    required this.status,
    required this.createdAt,
    this.note = '',
    this.tickers = const [],
    this.goalId,
    this.weekday,
    this.monthday,
    this.localTime = '09:00',
    this.runOn,
    this.event,
    this.timezone,
    this.nextRunAt,
    this.statusReason,
    this.runCount = 0,
    this.lastRunAt,
    this.source = 'chat',
  });

  final String id;
  final PortyScheduleTemplate template;
  final String title;
  final String note;
  final List<String> tickers;
  final String? goalId;
  final PortyScheduleCadence cadence;

  /// 0 (domingo) a 6, solo con `weekly`.
  final int? weekday;

  /// 1 a 28, solo con `monthly`.
  final int? monthday;

  /// `HH:mm` en la zona del usuario.
  final String localTime;

  /// Solo con `once`.
  final DateTime? runOn;

  /// Solo con `on_event` (`earnings_release`).
  final String? event;
  final String? timezone;
  final DateTime? nextRunAt;
  final PortyScheduleStatus status;
  final String? statusReason;
  final int runCount;
  final DateTime? lastRunAt;
  final String source;
  final DateTime createdAt;

  bool get isActive => status == PortyScheduleStatus.active;
  bool get isPaused => status == PortyScheduleStatus.paused;
  bool get isFailed => status == PortyScheduleStatus.failed;

  /// Lo pausó el servidor (bajó de plan o falló) y no el usuario.
  bool get pausedByPlan => isPaused && statusReason == PortyScheduleReason.plan;

  /// `null` si la fila viene rota (no se muestra).
  static PortySchedule? fromRow(Map<String, dynamic> row) {
    final template = PortyScheduleTemplate.parse(row['template']);
    final cadence = PortyScheduleCadence.parse(row['cadence']);
    final status = PortyScheduleStatus.parse(row['status']);
    final id = row['id'];
    final title = row['title'];
    final created = DateTime.tryParse('${row['created_at']}');
    if (template == null ||
        cadence == null ||
        status == null ||
        id is! String ||
        title is! String ||
        created == null) {
      return null;
    }
    final params = row['params'] is Map ? row['params'] as Map : const {};
    final rawTickers = params['tickers'];
    final time = _clock(row['local_time']);
    final runOn =
        row['run_on'] is String
            ? DateTime.tryParse(row['run_on'] as String)
            : null;
    return PortySchedule(
      id: id,
      template: template,
      title: title,
      note: row['note'] is String ? row['note'] as String : '',
      tickers: [
        if (rawTickers is List)
          for (final t in rawTickers)
            if (t is String && t.trim().isNotEmpty) t.trim().toUpperCase(),
      ],
      goalId: params['goal_id'] is String ? params['goal_id'] as String : null,
      cadence: cadence,
      weekday: row['weekday'] is int ? row['weekday'] as int : null,
      monthday: row['monthday'] is int ? row['monthday'] as int : null,
      localTime: time ?? '09:00',
      runOn: runOn,
      event: row['event'] is String ? row['event'] as String : null,
      timezone: row['timezone'] is String ? row['timezone'] as String : null,
      nextRunAt:
          row['next_run_at'] is String
              ? DateTime.tryParse(row['next_run_at'] as String)
              : null,
      status: status,
      statusReason:
          row['status_reason'] is String
              ? row['status_reason'] as String
              : null,
      runCount: row['run_count'] is int ? row['run_count'] as int : 0,
      lastRunAt:
          row['last_run_at'] is String
              ? DateTime.tryParse(row['last_run_at'] as String)
              : null,
      source: row['source'] == 'user' ? 'user' : 'chat',
      createdAt: created,
    );
  }

  /// Postgres devuelve `time` como `09:00:00`: se queda con `HH:mm`.
  static String? _clock(Object? v) {
    if (v is! String) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(v);
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h > 23 || min > 59) return null;
    return '${h.toString().padLeft(2, '0')}:${m.group(2)}';
  }

  PortySchedule copyWith({
    PortyScheduleStatus? status,
    String? statusReason,
    bool clearStatusReason = false,
    String? localTime,
    DateTime? nextRunAt,
  }) => PortySchedule(
    id: id,
    template: template,
    title: title,
    note: note,
    tickers: tickers,
    goalId: goalId,
    cadence: cadence,
    weekday: weekday,
    monthday: monthday,
    localTime: localTime ?? this.localTime,
    runOn: runOn,
    event: event,
    timezone: timezone,
    nextRunAt: nextRunAt ?? this.nextRunAt,
    status: status ?? this.status,
    statusReason: clearStatusReason ? null : statusReason ?? this.statusReason,
    runCount: runCount,
    lastRunAt: lastRunAt,
    source: source,
    createdAt: createdAt,
  );
}

/// Lo que hace falta para crear un pedido. Valida lo mismo que los `check`
/// de la tabla, para frenar antes de ir al servidor ([problem]).
class PortyScheduleDraft {
  const PortyScheduleDraft({
    required this.template,
    required this.title,
    required this.cadence,
    this.note = '',
    this.tickers = const [],
    this.goalId,
    this.weekday,
    this.monthday,
    this.localTime = '09:00',
    this.runOn,
    this.event,
    this.timezone,
    this.source = 'chat',
  });

  final PortyScheduleTemplate template;
  final String title;
  final String note;
  final List<String> tickers;
  final String? goalId;
  final PortyScheduleCadence cadence;
  final int? weekday;
  final int? monthday;
  final String localTime;

  /// Fecha local del aviso, solo con `once`.
  final DateTime? runOn;
  final String? event;

  /// IANA. Si falta, el notifier pone la del teléfono.
  final String? timezone;
  final String source;

  PortyScheduleDraft withTimezone(String tz) => PortyScheduleDraft(
    template: template,
    title: title,
    note: note,
    tickers: tickers,
    goalId: goalId,
    cadence: cadence,
    weekday: weekday,
    monthday: monthday,
    localTime: localTime,
    runOn: runOn,
    event: event,
    timezone: tz,
    source: source,
  );

  static final _time = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

  /// El motivo por el que no se puede crear, o `null` si está bien. Los
  /// códigos son los del resultado `invalid` de la tool.
  String? get problem {
    final t = title.trim();
    if (t.isEmpty || t.length > PortyAgendaContract.maxTitle) {
      return 'bad_title';
    }
    if (note.length > PortyAgendaContract.maxNote) return 'bad_note';
    if (!_time.hasMatch(localTime)) return 'bad_time';
    if (tickers.length > PortyAgendaContract.maxTickers)
      return 'too_many_tickers';
    if (template.needsTicker && tickers.isEmpty) return 'ticker_required';
    if (template.needsGoal && (goalId == null || goalId!.isEmpty)) {
      return 'goal_required';
    }
    if ((cadence == PortyScheduleCadence.once) != (runOn != null)) {
      return 'bad_date';
    }
    if ((cadence == PortyScheduleCadence.weekly) != (weekday != null) ||
        (weekday != null && (weekday! < 0 || weekday! > 6))) {
      return 'bad_weekday';
    }
    if ((cadence == PortyScheduleCadence.monthly) != (monthday != null) ||
        (monthday != null && (monthday! < 1 || monthday! > 28))) {
      return 'bad_monthday';
    }
    if ((cadence == PortyScheduleCadence.onEvent) != (event != null)) {
      return 'bad_event';
    }
    if (cadence == PortyScheduleCadence.onEvent && tickers.length != 1) {
      return 'ticker_required';
    }
    return null;
  }

  /// Fila para insertar (el servidor pone `id`, `user_id`, `next_run_at`).
  Map<String, Object?> toRow() {
    String? date(DateTime? d) =>
        d == null
            ? null
            : '${d.year.toString().padLeft(4, '0')}-'
                '${d.month.toString().padLeft(2, '0')}-'
                '${d.day.toString().padLeft(2, '0')}';
    return {
      'template': template.wire,
      'title': title.trim(),
      'note': note,
      'tickers': [for (final t in tickers) t.toUpperCase()],
      'goal_id': goalId,
      'cadence': cadence.wire,
      'weekday': weekday,
      'monthday': monthday,
      'local_time': localTime,
      'run_on': date(runOn),
      'event': event,
      'timezone': timezone,
      'language': AppLanguage.code,
      'source': source,
    };
  }
}
