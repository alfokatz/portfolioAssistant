// "Lo que Porty agenda": vacío, error con reintento, lista con estados,
// pausar con el interruptor, tope del plan y borrar con confirmación.
// Repositorio falso a mano, tema real claro y oscuro, 375 de ancho y textos
// en español. Correr con: flutter test test/features/porty_agent/porty_agent_screen_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/view/porty_agent_screen.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../../helpers/load_spanish_translations.dart';
import 'fakes/porty_agent_fakes.dart';

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(SubscriptionTier tier)
    : super(SubscriptionState(tier: tier, queriesUsed: 0, queriesLimit: 20));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PortySchedule _weekly(String id, {PortyScheduleStatus? status}) =>
    PortySchedule(
      id: id,
      template: PortyScheduleTemplate.weeklyRecap,
      title: 'Cómo cerró tu semana',
      cadence: PortyScheduleCadence.weekly,
      weekday: 1,
      localTime: '09:00',
      status: status ?? PortyScheduleStatus.active,
      createdAt: DateTime.utc(2026, 12, 1),
    );

Future<void> _pump(
  WidgetTester tester,
  FakeAgentRepo repo, {
  bool dark = false,
  SubscriptionTier tier = SubscriptionTier.free,
}) async {
  await tester.binding.setSurfaceSize(const Size(375, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        portyAgentRepositoryProvider.overrideWithValue(repo),
        subscriptionProvider.overrideWith((ref) => _Subscription(tier)),
        portyFollowupsEnabledProvider.overrideWith((ref) async => true),
        deviceTimezoneProvider.overrideWithValue(
          () async => 'America/Argentina/Buenos_Aires',
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('es', 'ES'),
        supportedLocales: const [Locale('es', 'ES')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: base.read(dark ? themeDataDarkProvider : themeDataLightProvider),
        home: const PortyAgentScreen(),
      ),
    ),
  );
  // Dos pumps antes del largo: el loader aparece a los 300 ms.
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  setUpAll(() async {
    loadSpanishTranslations();
    await initializeDateFormatting('es');
    PortyAvatar.ambientMotion = false;
  });
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  testWidgets('empty: Porty explains how to ask in the chat', (tester) async {
    await _pump(tester, FakeAgentRepo([]));
    expect(find.text('Todavía no me pediste nada'), findsOneWidget);
    expect(find.textContaining('avisame cada lunes'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('error with no data offers to retry', (tester) async {
    final repo = FakeAgentRepo([])..failWith = const PortyAgentRequestFailed();
    await _pump(tester, repo);
    expect(find.text('No pude traer tus pedidos'), findsOneWidget);
    repo.failWith = null;
    repo.stored = [_weekly('a')];
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('Cómo cerró tu semana'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('list: when it runs, state notes and the count '
        '(${dark ? 'dark' : 'light'}, 375)', (tester) async {
      final repo = FakeAgentRepo([
        _weekly('a'),
        _weekly('b', status: PortyScheduleStatus.paused),
        PortySchedule(
          id: 'c',
          template: PortyScheduleTemplate.earningsRecap,
          title: 'Resultados de MELI',
          cadence: PortyScheduleCadence.onEvent,
          event: 'earnings_release',
          tickers: const ['MELI'],
          status: PortyScheduleStatus.failed,
          createdAt: DateTime.utc(2026, 12, 2),
        ),
      ]);
      await _pump(tester, repo, dark: dark, tier: SubscriptionTier.premium);
      expect(find.text('Cada lunes a las 09:00'), findsNWidgets(2));
      expect(find.text('En pausa'), findsOneWidget);
      expect(find.text('Cuando MELI publique resultados'), findsOneWidget);
      expect(find.textContaining('No pude correrlo'), findsOneWidget);
      expect(find.text('Pedidos activos: 1 de 10'), findsOneWidget);
      expect(
        find.text('Con otro plan podés tener más pedidos activos'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the switch pauses and resumes', (tester) async {
    final repo = FakeAgentRepo([_weekly('a')]);
    await _pump(tester, repo, tier: SubscriptionTier.premium);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(repo.calls, ['pause:a']);
    expect(find.text('En pausa'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(repo.calls, ['pause:a', 'resume:a']);
    expect(find.text('En pausa'), findsNothing);
  });

  testWidgets(
    'free plan at the limit: the count is full and there is a way up',
    (tester) async {
      await _pump(tester, FakeAgentRepo([_weekly('a')]));
      expect(find.text('Pedidos activos: 1 de 1'), findsOneWidget);
      expect(
        find.text('Con otro plan podés tener más pedidos activos'),
        findsOneWidget,
      );
    },
  );

  testWidgets('paused by plan says so', (tester) async {
    final row = PortySchedule(
      id: 'a',
      template: PortyScheduleTemplate.reminder,
      title: 'Recordatorio',
      cadence: PortyScheduleCadence.daily,
      localTime: '08:30',
      status: PortyScheduleStatus.paused,
      statusReason: PortyScheduleReason.plan,
      createdAt: DateTime.utc(2026, 12, 1),
    );
    await _pump(tester, FakeAgentRepo([row]));
    expect(find.text('Todos los días a las 08:30'), findsOneWidget);
    expect(find.textContaining('tu plan actual no lo incluye'), findsOneWidget);
  });

  testWidgets('delete asks for confirmation and then removes the row', (
    tester,
  ) async {
    final repo = FakeAgentRepo([_weekly('a')]);
    await _pump(tester, repo, tier: SubscriptionTier.premium);
    await tester.tap(find.text('Cómo cerró tu semana'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar pedido'));
    await tester.pumpAndSettle();
    // La hoja de confirmación dice exactamente lo que va a pasar.
    expect(find.text('¿Borrar este pedido?'), findsOneWidget);
    await tester.tap(find.text('Borrar pedido'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['delete:a']);
    expect(find.text('Cómo cerró tu semana'), findsNothing);
  });

  testWidgets('cancelling the confirmation keeps the request', (tester) async {
    final repo = FakeAgentRepo([schedule('a')]);
    await _pump(tester, repo, tier: SubscriptionTier.premium);
    await tester.tap(find.text('Pedido a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar pedido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);
    expect(find.text('Pedido a'), findsOneWidget);
  });
}
