// F1: el modelo del episodio, el pedido a `porty-episode` y el repositorio
// (lectura, borrado, "Ya no", borrar todo y el envío con fallas tipadas),
// con el HTTP falso. Contrato: docs/runbooks/porty-agent.md.
// Correr con: flutter test test/features/porty_memory
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_episodes_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode_request.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_episodes_provider.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/porty_edge_client.dart';

import '../../helpers/supabase_http_fake.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body, {this.fail = false});

  final int status;
  final Object? body;
  final bool fail;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    if (fail) throw DioException(requestOptions: options);
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

PortyEdgeClient _edge(_Adapter adapter) => PortyEdgeClient(
  dio: Dio(BaseOptions(validateStatus: (s) => s != null && s < 600))
    ..httpClientAdapter = adapter,
  baseUrl: 'https://x.test/functions/v1',
  accessToken: () async => 'jwt',
  anonKey: 'anon',
  region: '',
);

final _ended = DateTime.utc(2026, 12, 9, 13, 9, 40);

PortyEpisodeRequest _request({int count = 1, int? turnCount}) =>
    PortyEpisodeRequest(
      conversationId: '5b2f0c1e-0c1a-4b8e-9d55-0f3c2a7e9b11',
      startedAt: DateTime.utc(2026, 12, 9, 13, 2, 11),
      endedAt: _ended,
      language: 'es',
      turnCount: turnCount,
      turns: [
        for (var i = 0; i < count; i++)
          EpisodeTurn(
            at: DateTime.utc(2026, 12, 9, 13, 3, i % 60),
            user: 'pregunta $i',
            porty: 'respuesta $i',
            tools: const ['get_quote'],
          ),
      ],
      actions: const [
        EpisodeAction(kind: 'alert', ticker: 'MELI', status: 'confirmed'),
      ],
      snapshot: EpisodeSnapshot(
        asOf: _ended,
        totalValueUsd: 12450.3,
        holdings: const [
          EpisodeHolding(ticker: 'MELI', price: 1720.5, weightPct: 18.2),
        ],
      ),
    );

Map<String, Object?> _row({
  String id = 'e1',
  String ended = '2026-12-08T10:00:00Z',
}) => {
  'id': id,
  'conversation_id': 'c-$id',
  'started_at': '2026-12-08T09:50:00Z',
  'ended_at': ended,
  'turn_count': 4,
  'language': 'es',
  'summary': 'Dudaba entre VOO y QQQ para el aporte de diciembre.',
  'open_loops': [
    {
      'id': 'l1',
      'text': 'Decidir entre VOO y QQQ',
      'kind': 'decision',
      'status': 'open',
      'source': 'model',
    },
    {'id': 'l2', 'text': 'Ya resuelto', 'kind': 'task', 'status': 'resolved'},
    {'text': 'sin id'},
  ],
  'tickers': ['voo', 'QQQ'],
  'snapshot': {
    'as_of': '2026-12-08T10:00:00Z',
    'total_value_usd': 1000,
    'holdings': [
      {'ticker': 'voo', 'price': 520.5, 'weight_pct': 60},
      {'ticker': '', 'price': 1, 'weight_pct': 1},
    ],
  },
};

void main() {
  group('PortyEpisode', () {
    test(
      'fromRow parses loops, tickers and snapshot, dropping bad entries',
      () {
        final e = PortyEpisode.fromRow(_row())!;
        expect(e.id, 'e1');
        expect(e.turnCount, 4);
        expect(e.tickers, ['VOO', 'QQQ']);
        expect(e.openLoops.map((l) => l.id), ['l1', 'l2']);
        expect(e.activeLoops.single.text, 'Decidir entre VOO y QQQ');
        expect(e.activeLoops.single.kind, PortyLoopKind.decision);
        expect(e.snapshot!.holdings.single.ticker, 'VOO');
        expect(e.snapshot!.holdings.single.weightPct, 60);
      },
    );

    test('fromRow rejects rows without id, date or summary', () {
      expect(PortyEpisode.fromRow({..._row(), 'id': null}), isNull);
      expect(PortyEpisode.fromRow({..._row(), 'ended_at': 'x'}), isNull);
      expect(PortyEpisode.fromRow({..._row(), 'summary': '  '}), isNull);
    });

    test('open loop round trips through json', () {
      const loop = PortyOpenLoop(
        id: 'l9',
        text: 'Mirar la meta',
        kind: PortyLoopKind.task,
        fromApp: true,
      );
      expect(PortyOpenLoop.fromJson(loop.toJson()), loop);
    });

    test('snapshot round trips through json and caps holdings at 15', () {
      final snap = EpisodeSnapshot(
        asOf: _ended,
        totalValueUsd: 10,
        holdings: [
          for (var i = 0; i < 20; i++)
            EpisodeHolding(ticker: 'T$i', price: 1.5, weightPct: 5),
        ],
      );
      final json = snap.toJson();
      expect((json['holdings'] as List), hasLength(15));
      final back = EpisodeSnapshot.fromJson(json)!;
      expect(back.asOf, _ended);
      expect(back.holdings.first.ticker, 'T0');
    });
  });

  group('PortyEpisodeRequest', () {
    test('toJson follows the endpoint contract', () {
      final json = _request(turnCount: 7).toJson();
      expect(json['conversation_id'], '5b2f0c1e-0c1a-4b8e-9d55-0f3c2a7e9b11');
      expect(json['started_at'], '2026-12-09T13:02:11.000Z');
      expect(json['ended_at'], '2026-12-09T13:09:40.000Z');
      expect(json['language'], 'es');
      expect(json['turn_count'], 7);
      final turn = (json['turns'] as List).single as Map;
      expect(turn['user'], 'pregunta 0');
      expect(turn['tools'], ['get_quote']);
      expect((json['actions'] as List).single, {
        'kind': 'alert',
        'op': null,
        'ticker': 'MELI',
        'status': 'confirmed',
      });
      expect((json['snapshot'] as Map)['total_value_usd'], 12450.3);
    });

    test('turn_count is omitted when not given', () {
      expect(_request().toJson().containsKey('turn_count'), isFalse);
    });

    test('only the last 30 turns travel and long texts are cut', () {
      final json = _request(count: 40).toJson();
      final turns = json['turns'] as List;
      expect(turns, hasLength(30));
      expect((turns.first as Map)['user'], 'pregunta 10');
      final long =
          EpisodeTurn(at: _ended, user: 'a' * 900, porty: 'b' * 2000).toJson();
      expect((long['user'] as String).length, EpisodeTurn.maxUserChars);
      expect((long['porty'] as String).length, EpisodeTurn.maxPortyChars);
    });
  });

  group('PortyEpisodesRepository (database)', () {
    late SupabaseHttpFake http;
    late PortyEpisodesRepository repo;

    setUp(() {
      http = SupabaseHttpFake();
      repo = PortyEpisodesRepository(
        client: () => http.client,
        edge: () => _edge(_Adapter(200, null)),
        userId: () => 'u1',
      );
    });
    tearDown(() => http.dispose());

    test('list reads newest first and skips broken rows', () async {
      http.respond =
          (_) => SupabaseHttpFake.ok([
            _row(id: 'e2', ended: '2026-12-09T10:00:00Z'),
            {..._row(), 'summary': null},
            _row(),
          ]);
      final episodes = await repo.list();
      expect(episodes.map((e) => e.id), ['e2', 'e1']);
      final req = http.requests.single;
      expect(req.method, 'GET');
      expect(req.path, 'porty_episodes');
      expect(req.url.queryParameters['order'], startsWith('ended_at.desc'));
      expect(req.url.queryParameters['limit'], '50');
    });

    test('list without a session returns nothing and asks nothing', () async {
      final signedOut = PortyEpisodesRepository(
        client: () => http.client,
        edge: () => _edge(_Adapter(200, null)),
        userId: () => null,
      );
      expect(await signedOut.list(), isEmpty);
      expect(http.requests, isEmpty);
    });

    test('list failure is a typed failure', () async {
      http.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      expect(repo.list(), throwsA(isA<PortyEpisodesRequestFailed>()));
    });

    test('delete filters by id', () async {
      await repo.delete('e1');
      final req = http.requests.single;
      expect(req.method, 'DELETE');
      expect(req.path, 'porty_episodes');
      expect(req.url.queryParameters['id'], 'eq.e1');
    });

    test('dismissLoop calls the rpc with episode and loop', () async {
      await repo.dismissLoop('e1', 'l1');
      final req = http.requests.single;
      expect(req.path, 'rpc/porty_episode_dismiss_loop');
      expect(req.json, {'p_episode_id': 'e1', 'p_loop_id': 'l1'});
    });

    test('clear calls the rpc and returns how many were deleted', () async {
      http.respond = (_) => SupabaseHttpFake.ok(3);
      expect(await repo.clear(), 3);
      expect(http.requests.single.path, 'rpc/porty_episodes_clear');
    });

    test('writes without a session are unavailable', () async {
      final signedOut = PortyEpisodesRepository(
        client: () => http.client,
        edge: () => _edge(_Adapter(200, null)),
        userId: () => null,
      );
      expect(signedOut.delete('e1'), throwsA(isA<PortyEpisodesUnavailable>()));
      expect(signedOut.clear(), throwsA(isA<PortyEpisodesUnavailable>()));
      expect(
        signedOut.dismissLoop('e1', 'l1'),
        throwsA(isA<PortyEpisodesUnavailable>()),
      );
    });
  });

  group('PortyEpisodesRepository.send (porty-episode)', () {
    PortyEpisodesRepository repoWith(_Adapter a) =>
        PortyEpisodesRepository(client: () => null, edge: () => _edge(a));

    test(
      '200 ok posts the request to porty-episode with the user JWT',
      () async {
        final adapter = _Adapter(200, {
          'status': 'ok',
          'degraded': false,
          'episode': {
            'id': 'srv-1',
            'summary': 'Dudaba entre VOO y QQQ.',
            'open_loops': [
              {
                'id': 'l1',
                'text': 'Decidir',
                'kind': 'decision',
                'status': 'open',
                'source': 'model',
              },
            ],
            'tickers': ['VOO', 'QQQ'],
          },
        });
        final result = await repoWith(adapter).send(_request(count: 3));
        final saved = result as PortyEpisodeSaved;
        expect(saved.degraded, isFalse);
        expect(saved.episode.id, 'srv-1');
        expect(saved.episode.turnCount, 3);
        expect(saved.episode.endedAt, _ended);
        expect(saved.episode.activeLoops.single.text, 'Decidir');
        expect(adapter.last!.path, 'https://x.test/functions/v1/porty-episode');
        expect(adapter.last!.method, 'POST');
        expect(adapter.last!.headers['Authorization'], 'Bearer jwt');
        expect((adapter.last!.data as Map)['language'], 'es');
      },
    );

    test('200 degraded is still saved', () async {
      final result = await repoWith(
        _Adapter(200, {
          'status': 'ok',
          'degraded': true,
          'episode': {'id': 'srv-2', 'summary': 'Resumen', 'tickers': []},
        }),
      ).send(_request());
      expect((result as PortyEpisodeSaved).degraded, isTrue);
    });

    test('200 skipped: which reasons keep the pending transcript', () async {
      for (final (reason, keep) in [
        ('too_short', false),
        ('no_notice', false),
        ('remember_off', false),
        ('disabled', false),
        ('stale', false),
        ('daily_cap', true),
        ('budget', true),
        ('kill_switch', true),
      ]) {
        final result = await repoWith(
          _Adapter(200, {'status': 'skipped', 'reason': reason}),
        ).send(_request());
        final skipped = result as PortyEpisodeSkipped;
        expect(skipped.reason, reason);
        expect(skipped.keepPending, keep, reason: reason);
      }
    });

    test('error statuses map to typed failures with retry advice', () async {
      for (final (status, type, retry) in [
        (400, PortyEpisodeSendFailureType.invalidBody, false),
        (401, PortyEpisodeSendFailureType.unauthorized, true),
        (413, PortyEpisodeSendFailureType.bodyTooLarge, false),
        (429, PortyEpisodeSendFailureType.rateLimited, true),
        (500, PortyEpisodeSendFailureType.server, true),
      ]) {
        await expectLater(
          repoWith(
            _Adapter(status, {
              'error': {'type': 'x'},
            }),
          ).send(_request()),
          throwsA(
            isA<PortyEpisodeSendFailure>()
                .having((f) => f.type, 'type', type)
                .having((f) => f.retryable, 'retryable', retry),
          ),
          reason: '$status',
        );
      }
    });

    test('no network is a retryable failure', () async {
      await expectLater(
        repoWith(_Adapter(0, null, fail: true)).send(_request()),
        throwsA(
          isA<PortyEpisodeSendFailure>()
              .having(
                (f) => f.type,
                'type',
                PortyEpisodeSendFailureType.network,
              )
              .having((f) => f.retryable, 'retryable', isTrue),
        ),
      );
    });

    test('200 with an unreadable body is a server failure', () async {
      await expectLater(
        repoWith(_Adapter(200, {'status': 'ok'})).send(_request()),
        throwsA(
          isA<PortyEpisodeSendFailure>().having(
            (f) => f.type,
            'type',
            PortyEpisodeSendFailureType.server,
          ),
        ),
      );
    });
  });

  group('PortyEpisodesNotifier', () {
    late SupabaseHttpFake http;
    late ProviderContainer container;

    setUp(() {
      http = SupabaseHttpFake((req) {
        if (req.method == 'GET') {
          return SupabaseHttpFake.ok([_row(id: 'e2'), _row()]);
        }
        return null;
      });
      container = ProviderContainer(
        overrides: [
          portyEpisodesRepositoryProvider.overrideWithValue(
            PortyEpisodesRepository(
              client: () => http.client,
              edge: () => _edge(_Adapter(200, null)),
              userId: () => 'u1',
            ),
          ),
        ],
      );
    });
    tearDown(() {
      container.dispose();
      http.dispose();
    });

    test('load, dismiss a loop, remove one and clear', () async {
      final notifier = container.read(portyEpisodesProvider.notifier);
      await notifier.load();
      expect(container.read(portyEpisodesProvider).episodes, hasLength(2));
      expect(container.read(portyEpisodesProvider).loaded, isTrue);

      await notifier.dismissLoop('e1', 'l1');
      final e1 = container
          .read(portyEpisodesProvider)
          .episodes
          .firstWhere((e) => e.id == 'e1');
      expect(e1.activeLoops, isEmpty);

      await notifier.remove('e2');
      expect(container.read(portyEpisodesProvider).episodes.map((e) => e.id), [
        'e1',
      ]);

      await notifier.clear();
      expect(container.read(portyEpisodesProvider).episodes, isEmpty);
    });

    test('a failed load keeps what was there and flags it', () async {
      final notifier = container.read(portyEpisodesProvider.notifier);
      await notifier.load();
      http.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      await notifier.load();
      final state = container.read(portyEpisodesProvider);
      expect(state.loadFailed, isTrue);
      expect(state.episodes, hasLength(2));
    });
  });
}
