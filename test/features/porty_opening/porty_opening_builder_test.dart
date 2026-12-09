// F3: la apertura del chat. Casos del builder (6 h, movimiento, alertas,
// plan, metas, bandeja, pendiente con tope de 2 apariciones, chips), S3
// (sin episodios) y las plantillas de la revisión de compliance §5.4/§5.5
// contra es-ES.json y en-US.json.
// Correr con: flutter test test/features/porty_opening
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening_builder.dart';
import 'package:portfolio_assistant/features/porty_opening/providers/porty_opening_provider.dart';

// Miércoles 9/12/2026 15:00 UTC.
final _now = DateTime.utc(2026, 12, 9, 15);
final _ended = DateTime.utc(2026, 12, 7, 12); // lunes: hace 2 días

PortyEpisode _episode({
  List<PortyOpenLoop> loops = const [],
  List<EpisodeHolding>? holdings,
  DateTime? ended,
}) => PortyEpisode(
  id: 'e1',
  conversationId: 'c1',
  endedAt: ended ?? _ended,
  summary: 'Resumen',
  openLoops: loops,
  snapshot: EpisodeSnapshot(
    asOf: ended ?? _ended,
    holdings:
        holdings ??
        const [
          EpisodeHolding(ticker: 'MELI', price: 1000, weightPct: 20),
          EpisodeHolding(ticker: 'VOO', price: 500, weightPct: 60),
        ],
  ),
);

PortyOpeningInput _input({
  List<PortyEpisode>? episodes,
  bool useEpisodes = true,
  DateTime? topics,
  List<OpeningHolding> holdings = const [
    OpeningHolding(ticker: 'MELI', price: 1000),
    OpeningHolding(ticker: 'VOO', price: 500),
  ],
  List<OpeningAlert> alerts = const [],
  OpeningPlanDrift? drift,
  List<OpeningGoalBehind> goals = const [],
  List<OpeningExDividend> exDividends = const [],
  bool whyMovedLocked = false,
  int unread = 0,
  Map<String, int> shown = const {},
  String language = 'es',
  DateTime? now,
}) => PortyOpeningInput(
  now: now ?? _now,
  language: language,
  useEpisodes: useEpisodes,
  episodes: episodes ?? [_episode()],
  topicsLastAskedAt: topics,
  holdings: holdings,
  triggeredAlerts: alerts,
  planDrift: drift,
  goalsBehind: goals,
  exDividends: exDividends,
  whyMovedLocked: whyMovedLocked,
  unreadPortyMessages: unread,
  loopShown: shown,
);

const _loop = PortyOpenLoop(id: 'l1', text: 'Decidir entre VOO y QQQ');

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('en');
  });

  group('when there is an opening', () {
    test('none without a previous chat', () {
      expect(PortyOpeningBuilder.build(_input(episodes: [])), isNull);
    });

    test('none if the last chat ended less than 6 hours ago', () {
      final recent = _now.subtract(const Duration(hours: 5, minutes: 59));
      expect(
        PortyOpeningBuilder.build(_input(episodes: [_episode(ended: recent)])),
        isNull,
      );
    });

    test('exactly 6 hours ago already opens', () {
      final edge = _now.subtract(PortyOpeningBuilder.minGap);
      expect(
        PortyOpeningBuilder.build(_input(episodes: [_episode(ended: edge)])),
        isNotNull,
      );
    });
  });

  group('quiet', () {
    test('nothing changed: quiet, weekday name and two neutral chips', () {
      final o = PortyOpeningBuilder.build(_input())!;
      expect(o.quiet, isTrue);
      expect(o.lines, isEmpty);
      expect(PortyOpening.quietTextKey, 'opening_quiet');
      expect(o.quietArgs, {'day': 'lunes'});
      expect(o.chips.map((c) => c.labelKey), [
        'next_step_ask_week_changed_chip',
        'next_step_open_portfolio',
      ]);
    });

    test('english weekday', () {
      expect(PortyOpeningBuilder.build(_input(language: 'en'))!.quietArgs, {
        'day': 'Monday',
      });
    });

    test('older than a week uses the date instead of the weekday', () {
      final old = _now.subtract(const Duration(days: 20));
      final o =
          PortyOpeningBuilder.build(_input(episodes: [_episode(ended: old)]))!;
      expect(o.quietArgs['day'], '19 nov');
    });
  });

  group('holding moves', () {
    test('a move of 3 percent or more makes a line with the template args', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1100), // +10 %, 20 % peso
                OpeningHolding(ticker: 'VOO', price: 500),
              ],
            ),
          )!;
      expect(o.quiet, isFalse);
      final line = o.lines.single;
      expect(line.kind, OpeningKind.holdingMove);
      expect(line.textKey, 'opening_move_up');
      expect(line.args, {
        'ticker': 'MELI',
        'pct': '10.0',
        'date': '7 dic',
        'contrib': '+2.0',
      });
      expect(o.chips.single.labelKey, 'next_step_ask_why_moved_chip');
      expect(o.chips.single.labelArgs, {'ticker': 'MELI'});
    });

    test('a fall uses the down template with a negative contribution', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1000),
                OpeningHolding(ticker: 'VOO', price: 450), // -10 %, 60 % peso
              ],
            ),
          )!;
      expect(o.lines.single.textKey, 'opening_move_down');
      expect(o.lines.single.args['contrib'], '-6.0');
      expect(o.lines.single.args['pct'], '10.0');
    });

    test('small moves with small weight are ignored', () {
      // +2 % y 20 % de peso: contribuye 0,4 puntos (< 0,5).
      final o =
          PortyOpeningBuilder.build(
            _input(
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1020),
                OpeningHolding(ticker: 'VOO', price: 500),
              ],
            ),
          )!;
      expect(o.quiet, isTrue);
    });

    test('a small move that weighs a lot still counts (contribution rule)', () {
      // +2 % con 60 % de peso: 1,2 puntos.
      final o =
          PortyOpeningBuilder.build(
            _input(
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1000),
                OpeningHolding(ticker: 'VOO', price: 510),
              ],
            ),
          )!;
      expect(o.lines.single.args['ticker'], 'VOO');
    });

    test('the biggest contributions go first and at most 3 lines in total', () {
      final episode = _episode(
        holdings: const [
          EpisodeHolding(ticker: 'A', price: 100, weightPct: 10),
          EpisodeHolding(ticker: 'B', price: 100, weightPct: 50),
          EpisodeHolding(ticker: 'C', price: 100, weightPct: 30),
          EpisodeHolding(ticker: 'D', price: 100, weightPct: 5),
        ],
      );
      final o =
          PortyOpeningBuilder.build(
            _input(
              episodes: [episode],
              holdings: const [
                OpeningHolding(ticker: 'A', price: 150), // 5,0
                OpeningHolding(ticker: 'B', price: 110), // 5,0
                OpeningHolding(ticker: 'C', price: 130), // 9,0
                OpeningHolding(ticker: 'D', price: 200), // 5,0
              ],
            ),
          )!;
      expect(o.lines, hasLength(3));
      expect(o.lines.first.args['ticker'], 'C');
    });

    test('a holding that is gone is skipped', () {
      final o =
          PortyOpeningBuilder.build(
            _input(holdings: const [OpeningHolding(ticker: 'VOO', price: 500)]),
          )!;
      expect(o.quiet, isTrue);
    });
  });

  group('other lines', () {
    final alert = OpeningAlert(
      ticker: 'MELI',
      condition: '>= \$1100',
      triggeredAt: _now.subtract(const Duration(hours: 3)),
    );

    test('only alerts triggered after the last chat count', () {
      final before = OpeningAlert(
        ticker: 'VOO',
        condition: '<= \$400',
        triggeredAt: _ended.subtract(const Duration(hours: 1)),
      );
      expect(
        PortyOpeningBuilder.build(_input(alerts: [before]))!.quiet,
        isTrue,
      );
      final o = PortyOpeningBuilder.build(_input(alerts: [before, alert]))!;
      expect(o.lines.single.textKey, 'opening_alert');
      expect(o.lines.single.args, {'ticker': 'MELI', 'condition': '>= \$1100'});
      expect(o.chips.single.labelKey, 'next_step_open_alerts');
    });

    test('plan drift line and the allocation chip', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              drift: const OpeningPlanDrift(
                ticker: 'VOO',
                currentPct: 62.4,
                targetPct: 50,
                thresholdPts: 5,
              ),
            ),
          )!;
      expect(o.lines.single.args, {
        'ticker': 'VOO',
        'pct': '62.4',
        'target': '50.0',
        'thr': '5.0',
      });
      expect(o.chips.single.labelKey, 'next_step_open_allocation');
    });

    test('goal behind line and the goal chip', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              goals: const [
                OpeningGoalBehind(
                  goalId: 'g1',
                  label: 'Casa',
                  done: 1200,
                  needed: 2000,
                ),
              ],
            ),
          )!;
      expect(o.lines.single.textKey, 'opening_goal_behind');
      expect(o.lines.single.args['goal'], 'Casa');
      expect(o.lines.single.args['done'], contains('1,200'));
      final chip = o.chips.single as NextStepOpen;
      expect(chip.routeName, NextStepRoute.goalDetail);
      expect(chip.args, {'goal_id': 'g1'});
    });

    test('inbox line: singular and plural, no chip', () {
      final one = PortyOpeningBuilder.build(_input(unread: 1))!;
      expect(one.lines.single.textKey, 'opening_inbox_one');
      final many = PortyOpeningBuilder.build(_input(unread: 3))!;
      expect(many.lines.single.textKey, 'opening_inbox');
      expect(many.lines.single.args, {'n': '3'});
      expect(many.chips, isEmpty);
    });

    test('lines are capped at 3 and chips at 2, no repeated chip', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              alerts: [alert],
              drift: const OpeningPlanDrift(
                ticker: 'VOO',
                currentPct: 62,
                targetPct: 50,
                thresholdPts: 5,
              ),
              goals: const [
                OpeningGoalBehind(
                  goalId: 'g1',
                  label: 'Casa',
                  done: 1,
                  needed: 2,
                ),
              ],
              unread: 2,
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1100),
                OpeningHolding(ticker: 'VOO', price: 500),
              ],
            ),
          )!;
      expect(o.lines.map((l) => l.kind), [
        OpeningKind.alertTriggered,
        OpeningKind.holdingMove,
        OpeningKind.planDrift,
      ]);
      expect(o.chips, hasLength(2));
      expect(o.chips.map((c) => c.labelKey).toSet(), hasLength(2));
    });
  });

  group('Free: why_moved_free instead of the ask chip (O8)', () {
    test('the moving holding line gets the calm Premium text, no chip', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              whyMovedLocked: true,
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1200),
                OpeningHolding(ticker: 'VOO', price: 500),
              ],
            ),
          )!;
      final moved = o.lines.firstWhere(
        (l) => l.kind == OpeningKind.holdingMove,
      );
      expect(moved.upsell?.textKey, 'why_moved_free');
      expect(moved.upsell?.paywallSource, 'why_moved');
      expect(moved.upsell?.args['ticker'], moved.args['ticker']);
      expect(
        o.chips.map((c) => c.labelKey),
        isNot(contains('next_step_ask_why_moved_chip')),
      );
      expect(
        o.lines.where((l) => l.upsell != null).length,
        1,
        reason: 'only one upsell, never repeated',
      );
    });

    test('paid plans keep the chip and no upsell', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1200),
                OpeningHolding(ticker: 'VOO', price: 500),
              ],
            ),
          )!;
      expect(o.lines.every((l) => l.upsell == null), isTrue);
      expect(
        o.chips.map((c) => c.labelKey),
        contains('next_step_ask_why_moved_chip'),
      );
    });
  });

  group('ex-dividend line', () {
    test('a holding with its ex date within 7 days gets the template', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              exDividends: [
                OpeningExDividend(
                  ticker: 'KO',
                  date: _now.add(const Duration(days: 3)),
                ),
              ],
            ),
          )!;
      final line = o.lines.single;
      expect(line.kind, OpeningKind.exDividend);
      expect(line.textKey, 'div_exdate_line');
      expect(line.args['ticker'], 'KO');
      expect(
        o.chips.map((c) => c.labelKey),
        isNot(contains('next_step_ask_why_moved')),
      );
    });

    test(
      'past dates and dates beyond 7 days do not show; the nearest wins',
      () {
        final far = OpeningExDividend(
          ticker: 'PEP',
          date: _now.add(const Duration(days: 9)),
        );
        final past = OpeningExDividend(
          ticker: 'T',
          date: _now.subtract(const Duration(days: 1)),
        );
        expect(
          PortyOpeningBuilder.build(_input(exDividends: [far, past]))!.quiet,
          isTrue,
        );
        final o =
            PortyOpeningBuilder.build(
              _input(
                exDividends: [
                  OpeningExDividend(
                    ticker: 'KO',
                    date: _now.add(const Duration(days: 5)),
                  ),
                  OpeningExDividend(
                    ticker: 'JNJ',
                    date: _now.add(const Duration(days: 2)),
                  ),
                ],
              ),
            )!;
        expect(o.lines.single.args['ticker'], 'JNJ');
      },
    );

    test('the template has no urgency or imperative in either language', () {
      for (final f in ['es-ES', 'en-US']) {
        final m =
            jsonDecode(File('assets/translations/$f.json').readAsStringSync())
                as Map<String, dynamic>;
        expect(
          m['div_exdate_line'],
          isNot(
            matches(
              RegExp(
                r'pronto|soon|no te lo pierdas|miss|cobr',
                caseSensitive: false,
              ),
            ),
          ),
        );
      }
    });
  });

  group('open loop', () {
    test('shows the first open loop of the last chat', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              episodes: [
                _episode(
                  loops: [
                    const PortyOpenLoop(
                      id: 'l0',
                      text: 'Hecho',
                      status: PortyLoopStatus.resolved,
                    ),
                    _loop,
                  ],
                ),
              ],
            ),
          )!;
      expect(o.loop!.loopId, 'l1');
      expect(o.loop!.text, 'Decidir entre VOO y QQQ');
      expect(o.loop!.args, {'text': 'Decidir entre VOO y QQQ'});
      expect(OpeningLoop.textKey, 'opening_loop');
      expect(o.quiet, isFalse);
    });

    test('at most twice (S10): the third time it is gone', () {
      final episodes = [
        _episode(loops: [_loop]),
      ];
      expect(
        PortyOpeningBuilder.build(
          _input(episodes: episodes, shown: {'e1/l1': 1}),
        )!.loop,
        isNotNull,
      );
      final o =
          PortyOpeningBuilder.build(
            _input(
              episodes: episodes,
              shown: {'e1/l1': PortyOpening.maxLoopShows},
            ),
          )!;
      expect(o.loop, isNull);
      expect(o.quiet, isTrue);
    });

    test('dismissed loops never show', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              episodes: [
                _episode(
                  loops: [_loop.copyWith(status: PortyLoopStatus.dismissed)],
                ),
              ],
            ),
          )!;
      expect(o.loop, isNull);
    });
  });

  group('without episodes (S3: remember off or notice not acknowledged)', () {
    test('uses porty_topics as "last time" and drops moves and loop', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              useEpisodes: false,
              episodes: [
                _episode(loops: [_loop]),
              ],
              topics: _ended,
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1500),
                OpeningHolding(ticker: 'VOO', price: 500),
              ],
              unread: 2,
              alerts: [
                OpeningAlert(
                  ticker: 'MELI',
                  condition: '>= \$1100',
                  triggeredAt: _now.subtract(const Duration(hours: 1)),
                ),
              ],
            ),
          )!;
      expect(o.since, _ended);
      expect(o.loop, isNull);
      expect(o.lines.map((l) => l.kind), [
        OpeningKind.alertTriggered,
        OpeningKind.portyMessages,
      ]);
    });

    test('no episodes and no topics: nothing', () {
      expect(
        PortyOpeningBuilder.build(_input(useEpisodes: false, topics: null)),
        isNull,
      );
    });

    test('topics also respect the 6 hour gap', () {
      expect(
        PortyOpeningBuilder.build(
          _input(
            useEpisodes: false,
            topics: _now.subtract(const Duration(hours: 1)),
          ),
        ),
        isNull,
      );
    });
  });

  group('templates and closed list against the translations', () {
    final es =
        jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
            as Map<String, dynamic>;
    final en =
        jsonDecode(File('assets/translations/en-US.json').readAsStringSync())
            as Map<String, dynamic>;
    final forbidden = RegExp(
      r'\b(ojo|atención|cuidado|no te olvides|todavía no decidiste|aprovechá|'
      r'diversificá|rebalanceá|comprá|vendé|sumá|reducí|conviene|buen momento|'
      r'careful|watch out|don.t forget|buy|sell|you should)\b',
      caseSensitive: false,
    );

    test('section 5.5 templates are verbatim in both languages', () {
      expect(
        es['opening_alert'],
        'Se activó tu alerta de {ticker} ({condition}).',
      );
      expect(
        es['opening_plan_drift'],
        '{ticker} pesa {pct} % y tu plan dice {target} % (tu umbral: {thr} puntos).',
      );
      expect(es['opening_inbox'], 'Te dejé {n} cosas en la bandeja.');
      expect(es['opening_loop'], 'Quedó pendiente: {text}. ¿Lo retomamos?');
      expect(es['opening_quiet'], 'Nada importante cambió desde el {day}.');
      expect(
        en['opening_alert'],
        'Your {ticker} alert triggered ({condition}).',
      );
      expect(en['opening_loop'], 'Left open: {text}. Want to pick it back up?');
      expect(en['opening_quiet'], 'Nothing important has changed since {day}.');
    });

    test('every opening text and chip key exists in both languages, clean', () {
      final keys = [
        for (final k in es.keys)
          if (k.startsWith('opening_') || k.startsWith('next_step_')) k,
      ];
      expect(keys, isNotEmpty);
      for (final k in keys) {
        expect(en[k], isA<String>(), reason: 'falta $k en en-US');
        expect(forbidden.hasMatch(es[k] as String), isFalse, reason: k);
        expect(forbidden.hasMatch(en[k] as String), isFalse, reason: k);
        // Mismos {args} en los dos idiomas.
        final arg = RegExp(r'\{(\w+)\}');
        expect(
          arg.allMatches(en[k] as String).map((m) => m[1]).toSet(),
          arg.allMatches(es[k] as String).map((m) => m[1]).toSet(),
          reason: k,
        );
      }
    });

    test('the closed catalog only points to texts that exist', () {
      for (final k in [
        ...NextStepCatalog.allLabels,
        ...NextStepCatalog.askQuestions,
      ]) {
        expect(es.containsKey(k), isTrue, reason: k);
        expect(en.containsKey(k), isTrue, reason: k);
      }
    });

    test('every chip and line the builder can emit uses a catalog key', () {
      final o =
          PortyOpeningBuilder.build(
            _input(
              unread: 2,
              alerts: [
                OpeningAlert(
                  ticker: 'MELI',
                  condition: '+5 %',
                  triggeredAt: _now.subtract(const Duration(hours: 1)),
                ),
              ],
              holdings: const [
                OpeningHolding(ticker: 'MELI', price: 1100),
                OpeningHolding(ticker: 'VOO', price: 500),
              ],
            ),
          )!;
      for (final l in o.lines) {
        expect(es.containsKey(l.textKey), isTrue, reason: l.textKey);
      }
      for (final c in o.chips) {
        expect(NextStepCatalog.allLabels, contains(c.labelKey));
      }
    });
  });

  group('NextStep and ticker policy', () {
    test('ask costs a query, open and sheet do not', () {
      expect(NextSteps.askWeekChanged().consumesQuery, isTrue);
      expect(NextSteps.openAlerts().consumesQuery, isFalse);
      expect(NextSteps.createAlert('MELI').consumesQuery, isFalse);
    });

    test('json shapes follow the spec', () {
      expect(NextSteps.openGoal(goalId: 'g1', goal: 'Casa').toJson(), {
        'kind': 'open',
        'route': 'goal_detail',
        'args': {'goal_id': 'g1'},
        'label_key': 'next_step_open_goal',
      });
      expect(NextSteps.askWhyMoved('MELI').toJson(), {
        'kind': 'ask',
        'question_key': 'next_step_ask_why_moved',
        'args': {'ticker': 'MELI'},
        'label_key': 'next_step_ask_why_moved_chip',
      });
      expect(
        NextSteps.logContribution(
          goalId: 'g1',
          goal: 'Casa',
          neededAmount: 300,
        ).toJson()['prefill'],
        {'goal_id': 'g1', 'amount': 300},
      );
    });

    test('tickers: owned or typed by the user; add/simulate only if typed', () {
      final policy = NextStepTickerPolicy(
        held: ['meli'],
        watched: ['AAPL'],
        userNamed: ['NVDA'],
      );
      expect(
        policy.allows('MELI', labelKey: 'next_step_ask_weight_chip'),
        isTrue,
      );
      expect(policy.allows('AAPL', labelKey: 'next_step_sheet_alert'), isTrue);
      expect(
        policy.allows('NVDA', labelKey: 'next_step_ask_weight_chip'),
        isTrue,
      );
      // Salió de una noticia: no.
      expect(
        policy.allows('TSLA', labelKey: 'next_step_ask_weight_chip'),
        isFalse,
      );
      // Lo tiene pero no lo nombró: no se ofrece "si sumo".
      expect(
        policy.allows('MELI', labelKey: 'next_step_ask_add_ticker_chip'),
        isFalse,
      );
      expect(
        policy.allows('NVDA', labelKey: 'next_step_ask_add_ticker_chip'),
        isTrue,
      );
      expect(
        policy.allows('NVDA', labelKey: 'next_step_sheet_simulate'),
        isTrue,
      );
      expect(policy.allows('', labelKey: 'next_step_sheet_alert'), isFalse);
    });
  });

  group('portyOpeningProvider', () {
    test('builds from the input and is null with the flag off', () async {
      final on = ProviderContainer(
        overrides: [
          portyOpeningInputProvider.overrideWith((ref) async => _input()),
        ],
      );
      addTearDown(on.dispose);
      expect((await on.read(portyOpeningProvider.future))!.quiet, isTrue);

      final off = ProviderContainer(
        overrides: [
          portyOpeningInputProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(off.dispose);
      expect(await off.read(portyOpeningProvider.future), isNull);
    });

    test('markShown counts loop appearances', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final o =
          PortyOpeningBuilder.build(
            _input(
              episodes: [
                _episode(loops: [_loop]),
              ],
            ),
          )!;
      final n = c.read(portyOpeningLoopShownProvider.notifier);
      await n.markShown(o);
      await n.markShown(o);
      expect(c.read(portyOpeningLoopShownProvider), {'e1/l1': 2});
    });
  });
}
