import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/tools/advice_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/manage_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/tool_args.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';

/// Los pedidos agendados de Porty desde el chat (spec F4a: "avisame cada lunes
/// cómo cerró mi semana"). Igual que las demás `propose_*`:
/// `propose_followup` NO escribe, devuelve una propuesta `manage`
/// ([ManageOp.scheduleCreate] y compañía) que el usuario confirma en la card;
/// recién ahí la app crea el pedido (ver `AssistantProvider._manageSchedule`).
/// `get_porty_agenda` solo lee.
///
/// Solo existen con el flag `porty_followups` prendido para el usuario
/// (`AssistantToolContext.followupsEnabled`, decidido al abrir el chat: la
/// lista de tools no cambia entre turnos).
///
/// Resultados además de `ok`: `needs_input` + `missing`; `invalid` +
/// `reason` (fecha pasada, plantilla sin ticker…); `locked` +
/// `required_plan` (la plantilla es de otro plan); `limit_reached` + `limit`
/// (tope de pedidos activos); `no_change`; `failed` + `reason`
/// (`not_available`: flag apagado).
abstract final class AgendaTools {
  static const proposeFollowup = 'propose_followup';
  static const getPortyAgenda = 'get_porty_agenda';

  static const names = {proposeFollowup, getPortyAgenda};

  /// Las que preparan una card (`get_porty_agenda` solo lee).
  static const proposalTools = {proposeFollowup};

  static List<DataTool> build(AssistantToolContext ctx) => [
    ProposeFollowupTool(ctx),
    GetPortyAgendaTool(ctx),
  ];

  /// La capacidad del plan que pide [template] (espejo de
  /// `_shared/porty_agent/templates.ts`: el servidor manda). `null` = todos
  /// los planes.
  static PlanFeature? featureFor(
    PortyScheduleTemplate template,
  ) => switch (template) {
    PortyScheduleTemplate.reminder || PortyScheduleTemplate.weeklyRecap => null,
    PortyScheduleTemplate.goalCheck => PlanFeature.goals,
    PortyScheduleTemplate.planCheck => PlanFeature.allocationPlan,
    PortyScheduleTemplate.tickerCheck => PlanFeature.marketData,
    PortyScheduleTemplate.earningsRecap => PlanFeature.earnings,
  };

  /// Un pedido tal como lo ve el modelo (`get_porty_agenda`), en snake_case.
  static Map<String, Object?> scheduleToMap(PortySchedule s) => {
    'schedule_id': s.id,
    'template': s.template.wire,
    'title': s.title,
    'cadence': s.cadence.wire,
    if (s.weekday != null) 'weekday': s.weekday,
    if (s.monthday != null) 'monthday': s.monthday,
    'local_time': s.localTime,
    if (s.runOn != null) 'run_on': _date(s.runOn!),
    if (s.event != null) 'event': s.event,
    if (s.tickers.isNotEmpty) 'tickers': s.tickers,
    'status': s.status.wire,
    if (s.statusReason != null) 'status_reason': s.statusReason,
  };

  /// `params` de la propuesta `schedule_create` (viaja en el resultado de la
  /// tool y en el borrador de la card): lo mismo que un [PortyScheduleDraft].
  static Map<String, Object?> paramsOf(PortyScheduleDraft d) => {
    'template': d.template.wire,
    'title': d.title.trim(),
    if (d.note.isNotEmpty) 'note': d.note,
    if (d.tickers.isNotEmpty) 'tickers': d.tickers,
    if (d.goalId != null) 'goal_id': d.goalId,
    'cadence': d.cadence.wire,
    if (d.weekday != null) 'weekday': d.weekday,
    if (d.monthday != null) 'monthday': d.monthday,
    'local_time': d.localTime,
    if (d.runOn != null) 'run_on': _date(d.runOn!),
    if (d.event != null) 'event': d.event,
  };

  /// El borrador de [params] (los de [paramsOf]); `null` si vienen rotos.
  static PortyScheduleDraft? draftOf(Map<String, Object?> params) {
    final template = PortyScheduleTemplate.parse(params['template']);
    final cadence = PortyScheduleCadence.parse(params['cadence']);
    final title = params['title'];
    if (template == null || cadence == null || title is! String) return null;
    final runOn = params['run_on'];
    return PortyScheduleDraft(
      template: template,
      title: title,
      note: params['note'] is String ? params['note'] as String : '',
      tickers: [
        if (params['tickers'] case final List l)
          for (final t in l)
            if (t is String && t.isNotEmpty) t,
      ],
      goalId: params['goal_id'] is String ? params['goal_id'] as String : null,
      cadence: cadence,
      weekday: (params['weekday'] as num?)?.round(),
      monthday: (params['monthday'] as num?)?.round(),
      localTime:
          params['local_time'] is String
              ? params['local_time'] as String
              : '09:00',
      runOn: runOn is String ? DateTime.tryParse(runOn) : null,
      event: params['event'] is String ? params['event'] as String : null,
    );
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Cómo responder con cada resultado (ver [AnswerGuide]). `locked` y
/// `failed` no traen guía: los resuelve el prompt.
abstract final class AgendaGuides {
  static const ok =
      'QaAnswerText, one sentence: you PREPARED it for them to review and '
      'confirm; never that it is scheduled, set or active (until they '
      'confirm). Plus QaActionProposal {proposalId: proposal_id}. If '
      'time_defaulted, say it is set for 09:00 and they can change it in '
      'What Porty schedules. Say only what params say; never promise '
      'returns or tell them to buy or sell.';
  static const needsInput =
      'QaAnswerText only: ask for EVERYTHING in missing in ONE short '
      'question (weekday 0 = Sunday; ask the day by name, never a number).';
  static const invalid =
      'QaAnswerText only: explain reason plainly (past_date: that date or '
      'time already passed; cadence_not_supported: that recap needs another '
      'cadence; title_not_allowed: rewrite a neutral title (what Porty will '
      'look at) and call again; ticker_required, goal_required, '
      'too_many_tickers (max 5), unknown_goal_id, unknown_schedule: ask or '
      'list with get_porty_agenda). Never invent a schedule.';
  static const limit =
      'QaAnswerText only: their plan allows up to `limit` active reminders '
      'and they have them all. Offer to pause or cancel one (use '
      'get_porty_agenda) or upgrade; prepare nothing.';
  static const noChange =
      'QaAnswerText: it is already like that (state says how); nothing to '
      'change.';
  static const list =
      'QaAnswerText (one sentence) + QaInfoList: one row per schedule '
      '(title, detail: when it runs from cadence/weekday/monthday/'
      'local_time/run_on/event; paused, failed or plan-paused say so). '
      'Weekday 0 = Sunday. Never invent a time.';
  static const empty =
      'QaAnswerText: they have no scheduled reminders; offer one example '
      '("avisame cada lunes cómo cerró mi semana").';

  static Map<String, Object?> attachTo(Map<String, Object?> result) =>
      switch (result['status']) {
        'ok' => AnswerGuide.attach(result, ok),
        'needs_input' => AnswerGuide.attach(result, needsInput),
        'invalid' => AnswerGuide.attach(result, invalid),
        'limit_reached' => AnswerGuide.attach(result, limit),
        'no_change' => AnswerGuide.attach(result, noChange),
        _ => result,
      };
}

Map<String, Object?> _notAvailable(AssistantToolContext ctx) => {
  'status': 'failed',
  'reason': 'not_available',
  'as_of': ctx.asOf,
};

class ProposeFollowupTool implements DataTool {
  ProposeFollowupTool(this.ctx);

  final AssistantToolContext ctx;

  static const _ops = {
    'create': ManageOp.scheduleCreate,
    'pause': ManageOp.schedulePause,
    'resume': ManageOp.scheduleResume,
    'cancel': ManageOp.scheduleCancel,
  };

  static const _earningsEvent = 'earnings_release';
  static final _time = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$');

  // Un título o nota que da una orden de compra o venta, o promete
  // rentabilidad, no sale de Porty (compliance): solo se revisa en lo que
  // Porty arma (los recordatorios llevan el texto del usuario).
  static final _notAllowedText = RegExp(
    r'(?<!\p{L})(compr[aáeo]\p{L}*|vend[eéao]\p{L}*|buy|sell)(?!\p{L})|'
    r'garantiz|asegurad[ao]|seguro que (sube|baja|gana)|guarantee|'
    r'will (rise|go up|surge)|vas a ganar|ganancia segura',
    caseSensitive: false,
    unicode: true,
  );

  @override
  String get name => AgendaTools.proposeFollowup;

  @override
  String get description =>
      'Prepares a scheduled reminder or recap from Porty ("avisame cada '
      'lunes cómo cerró mi semana", "recordame el 15 revisar mi plan", '
      '"avisame cuando NVDA reporte") for the user to confirm in a card; '
      'also pauses, resumes or cancels one (schedule_id from '
      'get_porty_agenda). Nothing runs until they confirm; only what they '
      'asked. template: reminder (their text), weekly_recap (daily, weekly '
      'or monthly), goal_check (goal_id), plan_check, ticker_check (1-5 '
      'tickers), earnings_recap (1 ticker, on_event). weekday 0 = Sunday; '
      'local_time HH:MM; run_on YYYY-MM-DD for once. title: neutral, in '
      'their language. status: ok | needs_input | invalid | locked | '
      'limit_reached | no_change | failed.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'op': {
        'type': 'string',
        'enum': ['create', 'pause', 'resume', 'cancel'],
      },
      'schedule_id': {'type': 'string'},
      'template': {
        'type': 'string',
        'enum': [
          'reminder',
          'weekly_recap',
          'goal_check',
          'plan_check',
          'ticker_check',
          'earnings_recap',
        ],
      },
      'title': {'type': 'string', 'maxLength': 80},
      'note': {'type': 'string', 'maxLength': 280},
      'tickers': {
        'type': 'array',
        'items': {'type': 'string'},
        'maxItems': 5,
      },
      'goal_id': {'type': 'string'},
      'cadence': {
        'type': 'string',
        'enum': ['once', 'daily', 'weekly', 'monthly', 'on_event'],
      },
      'weekday': {'type': 'integer', 'minimum': 0, 'maximum': 6},
      'monthday': {'type': 'integer', 'minimum': 1, 'maximum': 28},
      'local_time': {'type': 'string'},
      'run_on': {'type': 'string'},
      'event': {
        'type': 'string',
        'enum': ['earnings_release'],
      },
    },
    'required': ['op'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    try {
      if (!ctx.followupsEnabled) return _notAvailable(ctx);
      final op = _ops[ToolArgs.string(args, 'op')];
      if (op == null) {
        return AgendaGuides.attachTo({
          'status': 'needs_input',
          'missing': ['op'],
        });
      }
      return op == ManageOp.scheduleCreate
          ? await _create(args)
          : await _manage(op, args);
    } catch (_) {
      return {'status': 'failed', 'reason': 'unavailable', 'as_of': ctx.asOf};
    }
  }

  // ----------------------------------------------------------------- alta

  Future<Map<String, Object?>> _create(Map<String, Object?> args) async {
    final template = PortyScheduleTemplate.parse(
      ToolArgs.string(args, 'template'),
    );
    final title = ToolArgs.string(args, 'title');
    final earnings = template == PortyScheduleTemplate.earningsRecap;
    var cadence = PortyScheduleCadence.parse(ToolArgs.string(args, 'cadence'));
    if (earnings) cadence ??= PortyScheduleCadence.onEvent;

    final rawTickers = args['tickers'];
    final tickers = ToolArgs.tickers(args, max: 6);
    final goal =
        template == PortyScheduleTemplate.goalCheck
            ? GoalTools.byRef(ctx, ToolArgs.string(args, 'goal_id'))
            : null;

    final weekday = ToolArgs.number(args, 'weekday');
    final monthday = ToolArgs.number(args, 'monthday');
    final runOn = ToolArgs.date(args, 'run_on');
    final given = ToolArgs.string(args, 'local_time');

    final missing = [
      if (template == null) 'template',
      if (title == null) 'title',
      if (cadence == null) 'cadence',
      if (template?.needsTicker == true && tickers.isEmpty) 'tickers',
      if (template?.needsGoal == true &&
          goal == null &&
          ToolArgs.string(args, 'goal_id') == null)
        'goal_id',
      if (cadence == PortyScheduleCadence.weekly && weekday == null) 'weekday',
      if (cadence == PortyScheduleCadence.monthly && monthday == null)
        'monthday',
      if (cadence == PortyScheduleCadence.once && runOn == null) 'run_on',
    ];
    if (missing.isNotEmpty) {
      return AgendaGuides.attachTo({
        'status': 'needs_input',
        'missing': missing,
      });
    }
    final t = template!;
    final c = cadence!;
    final text = title!;

    // Hora: la que dijo, o las 09:00 (la card la muestra y se cambia en la
    // pantalla de la agenda).
    String? localTime;
    if (given == null) {
      localTime = '09:00';
    } else {
      final m = _time.firstMatch(given);
      if (m != null) localTime = '${m.group(1)!.padLeft(2, '0')}:${m.group(2)}';
    }

    String? reason;
    if (localTime == null) {
      reason = 'invalid_time';
    } else if (t.needsGoal && goal == null) {
      reason = 'unknown_goal_id';
    } else if (earnings != (c == PortyScheduleCadence.onEvent)) {
      reason = 'cadence_not_supported';
    } else if (t == PortyScheduleTemplate.weeklyRecap &&
        c == PortyScheduleCadence.once) {
      reason = 'cadence_not_supported';
    } else if ((rawTickers is List ? tickers.length : 0) > 5) {
      reason = 'too_many_tickers';
    } else if (earnings && tickers.length != 1) {
      reason = tickers.isEmpty ? 'ticker_required' : 'too_many_tickers';
    } else if (weekday != null &&
        c == PortyScheduleCadence.weekly &&
        (weekday < 0 || weekday > 6 || weekday != weekday.roundToDouble())) {
      reason = 'invalid_weekday';
    } else if (monthday != null &&
        c == PortyScheduleCadence.monthly &&
        (monthday < 1 ||
            monthday > 28 ||
            monthday != monthday.roundToDouble())) {
      reason = 'invalid_monthday';
    } else if (text.length > 80) {
      reason = 'title_too_long';
    } else if ((ToolArgs.string(args, 'note') ?? '').length > 280) {
      reason = 'note_too_long';
    } else if (t != PortyScheduleTemplate.reminder &&
        _notAllowedText.hasMatch(
          '$text ${ToolArgs.string(args, 'note') ?? ''}',
        )) {
      reason = 'title_not_allowed';
    } else if (c == PortyScheduleCadence.once && _isPast(runOn!, localTime)) {
      reason = 'past_date';
    }
    if (reason != null) {
      return AgendaGuides.attachTo({'status': 'invalid', 'reason': reason});
    }

    final feature = AgendaTools.featureFor(t);
    if (feature != null && !ctx.allows(feature)) {
      return ctx.lockedFeature(feature);
    }

    final draft = PortyScheduleDraft(
      template: t,
      title: text,
      note: ToolArgs.string(args, 'note') ?? '',
      tickers: t.needsTicker ? tickers : const [],
      goalId: goal?.id,
      cadence: c,
      weekday: c == PortyScheduleCadence.weekly ? weekday!.round() : null,
      monthday: c == PortyScheduleCadence.monthly ? monthday!.round() : null,
      localTime: localTime!,
      runOn: c == PortyScheduleCadence.once ? runOn : null,
      event: c == PortyScheduleCadence.onEvent ? _earningsEvent : null,
    );
    // Los mismos chequeos que la tabla: lo que se escape de arriba no llega
    // a la card.
    final problem = draft.problem;
    if (problem != null) {
      return AgendaGuides.attachTo({'status': 'invalid', 'reason': problem});
    }

    final agenda = await _agenda();
    final limit = PlanMatrix.of(ctx.tier).agentScheduleLimit;
    if (agenda != null && _active(agenda) >= limit) {
      return AgendaGuides.attachTo({
        'status': 'limit_reached',
        'limit': limit,
        'as_of': ctx.asOf,
      });
    }

    return AnswerGuide.attach({
      ...ManageTools.propose(
        ctx,
        ManageOp.scheduleCreate,
        targetLabel: draft.title.trim(),
        params: AgendaTools.paramsOf(draft),
      ),
      if (given == null) 'time_defaulted': true,
    }, AgendaGuides.ok);
  }

  bool _isPast(DateTime runOn, String localTime) {
    final now = ctx.now;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(runOn.year, runOn.month, runOn.day);
    if (day.isBefore(today)) return true;
    if (day.isAfter(today)) return false;
    final parts = localTime.split(':');
    final at = DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
    return !at.isAfter(now);
  }

  // ---------------------------------------------------- pausar, reanudar…

  Future<Map<String, Object?>> _manage(
    ManageOp op,
    Map<String, Object?> args,
  ) async {
    final id = ToolArgs.string(args, 'schedule_id');
    if (id == null) {
      return AgendaGuides.attachTo({
        'status': 'needs_input',
        'missing': ['schedule_id'],
      });
    }
    final agenda = await _agenda();
    if (agenda == null) {
      return {'status': 'failed', 'reason': 'unavailable', 'as_of': ctx.asOf};
    }
    final found = agenda.where((s) => s['schedule_id'] == id).firstOrNull;
    if (found == null) {
      return AgendaGuides.attachTo({
        'status': 'invalid',
        'reason': 'unknown_schedule',
      });
    }
    final status = '${found['status']}';
    if ((op == ManageOp.schedulePause && status != 'active') ||
        (op == ManageOp.scheduleResume && status == 'active')) {
      return AgendaGuides.attachTo({'status': 'no_change', 'state': status});
    }
    if (op == ManageOp.scheduleResume) {
      final template = PortyScheduleTemplate.parse(found['template']);
      final feature =
          template == null ? null : AgendaTools.featureFor(template);
      if (feature != null && !ctx.allows(feature)) {
        return ctx.lockedFeature(feature);
      }
      final limit = PlanMatrix.of(ctx.tier).agentScheduleLimit;
      if (_active(agenda) >= limit) {
        return AgendaGuides.attachTo({
          'status': 'limit_reached',
          'limit': limit,
          'as_of': ctx.asOf,
        });
      }
    }
    return AnswerGuide.attach(
      ManageTools.propose(
        ctx,
        op,
        targetId: id,
        targetLabel: '${found['title']}',
      ),
      AgendaGuides.ok,
    );
  }

  Future<List<Map<String, Object?>>?> _agenda() async {
    final load = ctx.loadPortyAgenda;
    if (load == null) return null;
    try {
      return await load();
    } catch (_) {
      return null;
    }
  }

  static int _active(List<Map<String, Object?>> agenda) =>
      agenda.where((s) => s['status'] == 'active').length;
}

class GetPortyAgendaTool implements DataTool {
  GetPortyAgendaTool(this.ctx);

  final AssistantToolContext ctx;

  @override
  String get name => AgendaTools.getPortyAgenda;

  @override
  String get description =>
      'The user\'s scheduled Porty reminders and recaps (active, paused, '
      'failed): when each runs, plus the plan limit. Use for "¿qué me '
      'avisás?" and before pausing, resuming or cancelling one. status: ok '
      '| empty | failed.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {},
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    if (!ctx.followupsEnabled) return _notAvailable(ctx);
    final load = ctx.loadPortyAgenda;
    if (load == null) {
      return {'status': 'failed', 'reason': 'unavailable', 'as_of': ctx.asOf};
    }
    try {
      final schedules = await load();
      final limit = PlanMatrix.of(ctx.tier).agentScheduleLimit;
      if (schedules.isEmpty) {
        return AnswerGuide.attach({
          'status': 'empty',
          'limit': limit,
          'as_of': ctx.asOf,
        }, AgendaGuides.empty);
      }
      return AnswerGuide.attach({
        'status': 'ok',
        'limit': limit,
        'schedules': schedules,
        'as_of': ctx.asOf,
      }, AgendaGuides.list);
    } catch (_) {
      return {'status': 'failed', 'reason': 'unavailable', 'as_of': ctx.asOf};
    }
  }
}
