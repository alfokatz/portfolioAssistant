// Dominio de la agenda de Porty: pedidos (fila, borrador, validación) y
// mensajes (fila, hechos, chips de la lista cerrada). Puro, sin red.
// Correr con: flutter test test/features/porty_agent/porty_agenda_domain_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';

Map<String, dynamic> _row({Map<String, dynamic>? over}) => {
  'id': 's1',
  'template': 'weekly_recap',
  'title': 'Cómo cerró tu semana',
  'note': 'Los lunes',
  'params': {
    'tickers': ['nvda'],
    'goal_id': null,
  },
  'cadence': 'weekly',
  'weekday': 1,
  'monthday': null,
  'local_time': '09:00:00',
  'run_on': null,
  'event': null,
  'timezone': 'America/Argentina/Buenos_Aires',
  'next_run_at': '2026-12-14T12:00:00Z',
  'status': 'active',
  'status_reason': null,
  'run_count': 2,
  'last_run_at': '2026-12-07T12:00:00Z',
  'source': 'chat',
  'created_at': '2026-12-01T10:00:00Z',
  ...?over,
};

PortyScheduleDraft _draft({
  PortyScheduleTemplate template = PortyScheduleTemplate.weeklyRecap,
  PortyScheduleCadence cadence = PortyScheduleCadence.weekly,
  String title = 'Cómo cerró tu semana',
  List<String> tickers = const [],
  String? goalId,
  int? weekday = 1,
  int? monthday,
  DateTime? runOn,
  String? event,
  String localTime = '09:00',
}) => PortyScheduleDraft(
  template: template,
  title: title,
  cadence: cadence,
  tickers: tickers,
  goalId: goalId,
  weekday: weekday,
  monthday: monthday,
  runOn: runOn,
  event: event,
  localTime: localTime,
  timezone: 'America/Argentina/Buenos_Aires',
);

void main() {
  group('PortySchedule.fromRow', () {
    test('parses a full row, trimming the time to HH:mm', () {
      final s = PortySchedule.fromRow(_row())!;
      expect(s.template, PortyScheduleTemplate.weeklyRecap);
      expect(s.cadence, PortyScheduleCadence.weekly);
      expect(s.weekday, 1);
      expect(s.localTime, '09:00');
      expect(s.tickers, ['NVDA']);
      expect(s.isActive, isTrue);
      expect(s.nextRunAt, DateTime.utc(2026, 12, 14, 12));
    });

    test('broken rows are skipped (null)', () {
      expect(PortySchedule.fromRow(_row(over: {'template': 'x'})), isNull);
      expect(PortySchedule.fromRow(_row(over: {'status': '?'})), isNull);
      expect(PortySchedule.fromRow(_row(over: {'id': 3})), isNull);
      expect(PortySchedule.fromRow(_row(over: {'created_at': 'ayer'})), isNull);
    });

    test('paused by plan is told apart from paused by the user', () {
      final byPlan =
          PortySchedule.fromRow(
            _row(over: {'status': 'paused', 'status_reason': 'plan'}),
          )!;
      final byUser =
          PortySchedule.fromRow(
            _row(over: {'status': 'paused', 'status_reason': 'user'}),
          )!;
      expect(byPlan.pausedByPlan, isTrue);
      expect(byUser.pausedByPlan, isFalse);
    });

    test('copyWith keeps the rest and can clear the reason', () {
      final s =
          PortySchedule.fromRow(
            _row(over: {'status': 'paused', 'status_reason': 'user'}),
          )!;
      final back = s.copyWith(
        status: PortyScheduleStatus.active,
        clearStatusReason: true,
      );
      expect(back.isActive, isTrue);
      expect(back.statusReason, isNull);
      expect(back.title, s.title);
    });
  });

  group('PortyScheduleDraft', () {
    test('a weekly recap is valid and serializes to the table shape', () {
      final d = _draft(tickers: ['nvda']);
      expect(d.problem, isNull);
      final row = d.toRow();
      expect(row['template'], 'weekly_recap');
      expect(row['cadence'], 'weekly');
      expect(row['weekday'], 1);
      expect(row['run_on'], isNull);
      expect(row['tickers'], ['NVDA']);
      expect(row['goal_id'], isNull);
      expect(row['language'], 'es');
      expect(row['timezone'], 'America/Argentina/Buenos_Aires');
    });

    test('mirrors the table checks', () {
      expect(_draft(title: '  ').problem, 'bad_title');
      expect(_draft(title: 'x' * 81).problem, 'bad_title');
      expect(_draft(localTime: '25:00').problem, 'bad_time');
      expect(_draft(weekday: null).problem, 'bad_weekday');
      expect(_draft(weekday: 7).problem, 'bad_weekday');
      expect(
        _draft(
          cadence: PortyScheduleCadence.monthly,
          weekday: null,
          monthday: 29,
        ).problem,
        'bad_monthday',
      );
      expect(
        _draft(cadence: PortyScheduleCadence.once, weekday: null).problem,
        'bad_date',
      );
      expect(
        _draft(
          template: PortyScheduleTemplate.tickerCheck,
          cadence: PortyScheduleCadence.daily,
          weekday: null,
        ).problem,
        'ticker_required',
      );
      expect(
        _draft(
          template: PortyScheduleTemplate.goalCheck,
          cadence: PortyScheduleCadence.daily,
          weekday: null,
        ).problem,
        'goal_required',
      );
      expect(_draft(tickers: List.filled(6, 'A')).problem, 'too_many_tickers');
    });

    test('once serializes the date as yyyy-MM-dd', () {
      final d = _draft(
        template: PortyScheduleTemplate.reminder,
        cadence: PortyScheduleCadence.once,
        weekday: null,
        runOn: DateTime(2026, 12, 20),
      );
      expect(d.problem, isNull);
      expect(d.toRow()['run_on'], '2026-12-20');
    });

    test('on_event needs the event and exactly one ticker', () {
      final ok = _draft(
        template: PortyScheduleTemplate.earningsRecap,
        cadence: PortyScheduleCadence.onEvent,
        weekday: null,
        event: 'earnings_release',
        tickers: ['MELI'],
      );
      expect(ok.problem, isNull);
      expect(
        _draft(
          template: PortyScheduleTemplate.earningsRecap,
          cadence: PortyScheduleCadence.onEvent,
          weekday: null,
          event: 'earnings_release',
          tickers: ['MELI', 'NVDA'],
        ).problem,
        'ticker_required',
      );
    });
  });

  group('PortyMessage', () {
    Map<String, dynamic> row({Map<String, dynamic>? over}) => {
      'id': 'm1',
      'kind': 'followup',
      'title': 'Cómo cerró tu semana',
      'body': 'NVDA cerró en USD 142,3.',
      'question': ' ¿Por qué se movió NVDA? ',
      'facts': [
        {
          'id': 'f1',
          'label': 'NVDA',
          'value': 142.3,
          'unit': 'usd',
          'as_of': '2026-12-08T20:00:00Z',
          'source': 'yahoo',
          'private': false,
        },
        {'id': 'bad'},
      ],
      'chips': [
        {
          'kind': 'ask',
          'question_key': 'next_step_ask_why_moved',
          'args': {'ticker': 'NVDA'},
          'label_key': 'next_step_ask_why_moved_chip',
        },
        {'kind': 'ask', 'question_key': 'invented', 'label_key': 'hacete_rico'},
        {
          'kind': 'open',
          'route': 'goal_detail',
          'args': {'goal_id': 'g1'},
          'label_key': 'next_step_open_goal',
        },
        {
          'kind': 'open',
          'route': 'nowhere',
          'label_key': 'next_step_open_goal',
        },
      ],
      'created_at': '2026-12-09T12:00:00Z',
      'read_at': null,
      'dismissed_at': null,
      'feedback': null,
      'expires_at': '2026-12-23T12:00:00Z',
      ...?over,
    };

    test('parses facts, question and unread state', () {
      final m = PortyMessage.fromRow(row())!;
      expect(m.kind, PortyMessageKind.followup);
      expect(m.question, '¿Por qué se movió NVDA?');
      expect(m.facts, hasLength(1));
      expect(m.facts.single.unit, 'usd');
      expect(m.isUnread, isTrue);
    });

    test(
      'chips outside the closed list or without a known route are dropped',
      () {
        final m = PortyMessage.fromRow(row())!;
        expect(m.chips.map((c) => c.labelKey), [
          'next_step_ask_why_moved_chip',
          'next_step_open_goal',
        ]);
        expect(m.chips.first, isA<NextStepAsk>());
        expect((m.chips.last as NextStepOpen).args['goal_id'], 'g1');
      },
    );

    test('read and dismissed messages are not unread', () {
      expect(
        PortyMessage.fromRow(
          row(over: {'read_at': '2026-12-09T13:00:00Z'}),
        )!.isUnread,
        isFalse,
      );
      expect(
        PortyMessage.fromRow(
          row(over: {'dismissed_at': '2026-12-09T13:00:00Z'}),
        )!.isUnread,
        isFalse,
      );
    });

    test('broken rows are skipped', () {
      expect(PortyMessage.fromRow(row(over: {'kind': 'x'})), isNull);
      expect(PortyMessage.fromRow(row(over: {'body': null})), isNull);
    });
  });
}
