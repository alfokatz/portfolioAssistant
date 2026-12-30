// Fakes de operar en práctica: el "servidor" se programa por operación.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/etoro/data/etoro_connection_repository.dart';
import 'package:portfolio_assistant/features/practice_trading/data/practice_authenticator.dart';
import 'package:portfolio_assistant/features/practice_trading/data/practice_repository.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/features/practice_trading/providers/practice_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';

void loadTranslations(String code) => Localization.load(
  Locale(code.split('-').first, code.split('-').last),
  translations: Translations(
    jsonDecode(File('assets/translations/$code.json').readAsStringSync())
        as Map<String, dynamic>,
  ),
  ignorePluralRules: false,
);

PracticeOrder order({
  String id = 'o1',
  PracticeSide side = PracticeSide.buy,
  PracticeOrderStatus status = PracticeOrderStatus.previewed,
  String ticker = 'AAPL',
  String? companyName = 'Apple',
  double price = 243.18,
  double? amountUsd = 100,
  double? units,
  double? estimatedUnits = 0.4112,
  double? filledPrice,
  double? filledUnits,
  String? rejectReason,
}) => PracticeOrder(
  id: id,
  side: side,
  ticker: ticker,
  companyName: companyName,
  status: status,
  quotePrice: price,
  amountUsd: side == PracticeSide.buy ? amountUsd : null,
  units: units,
  estimatedUnits: estimatedUnits,
  cashAfterUsd: 99900,
  weightAfterPct: 12.5,
  filledPrice: filledPrice,
  filledUnits: filledUnits,
  rejectReason: rejectReason,
  createdAt: DateTime(2026, 12, 29),
);

PracticePosition position(String id, {double units = 2, String? name}) =>
    PracticePosition(
      positionId: id,
      ticker: 'AAPL',
      name: name ?? 'Apple',
      units: units,
      openPrice: 200,
      currentPrice: 243.18,
      openedAt: DateTime(2026, 12, 20),
    );

class FakePracticeRepository implements PracticeRepository {
  FakePracticeRepository({
    this.connection = PracticeConnectionStatus.connected,
    this.account = const PracticePortfolio(cashUsd: 100000),
    this.orders = const [],
  });

  PracticeConnectionStatus connection;
  PracticePortfolio account;
  List<PracticeOrder> orders;
  bool portfolioFails = false;

  final calls = <String>[];
  final previews = <Map<String, Object?>>[];

  FutureOr<PracticeOrder> Function() onPreview = order;
  FutureOr<PracticeOrder> Function() onConfirm =
      () => order(status: PracticeOrderStatus.accepted);
  FutureOr<PracticeOrder> Function() onStatus =
      () => order(
        status: PracticeOrderStatus.filled,
        filledPrice: 243.2,
        filledUnits: 0.4111,
      );

  FutureOr<PracticeOrder> Function() onCancel =
      () => order(status: PracticeOrderStatus.cancelled);

  int count(String call) => calls.where((c) => c == call).length;

  @override
  Future<PracticeOrder> preview(Map<String, Object?> request) async {
    calls.add('preview');
    previews.add(request);
    return onPreview();
  }

  @override
  Future<PracticeOrder> confirm(String orderId) async {
    calls.add('confirm');
    return onConfirm();
  }

  @override
  Future<PracticeOrder> status(String orderId) async {
    calls.add('status');
    return onStatus();
  }

  @override
  Future<PracticeOrder> cancel(String orderId) async {
    calls.add('cancel');
    return onCancel();
  }

  @override
  Future<PracticeConnectionStatus> loadConnection() async => connection;

  @override
  Future<PracticePortfolio> portfolio() async {
    if (portfolioFails) throw const PracticeException('practice_unavailable');
    return account;
  }

  @override
  Future<List<PracticeOrder>> recentOrders() async => orders;

  @override
  Future<Uri> startConnect() async => Uri.parse('https://example.com/auth');

  ({String status, String? reason}) linked = (status: 'ok', reason: null);

  @override
  Future<({String status, String? reason})> completeConnect(
    String handle,
  ) async {
    calls.add('complete:$handle');
    if (linked.status == 'ok') connection = PracticeConnectionStatus.connected;
    return linked;
  }

  @override
  Future<void> disconnect() async {
    calls.add('disconnect');
    connection = PracticeConnectionStatus.notConnected;
  }
}

class FakeAuthenticator implements PracticeAuthenticator {
  FakeAuthenticator([this.result = PracticeAuthResult.confirmed]);

  PracticeAuthResult result;
  int asked = 0;

  @override
  Future<PracticeAuthResult> authenticate() async {
    asked++;
    return result;
  }
}

class FakeLauncher implements EtoroAuthLauncher {
  FakeLauncher(this.callback);

  final Uri? callback;

  @override
  Future<Uri?> authenticate(Uri url) async => callback;
}

class RecordedEvents extends ProductEvents {
  RecordedEvents() : super(client: () => null, prefs: () => null);

  final logged = <(ProductEvent, Map<String, Object?>)>[];

  @override
  void log(ProductEvent event, [Map<String, Object?> props = const {}]) =>
      logged.add((event, props));
}

List<Override> practiceOverrides({
  required FakePracticeRepository repository,
  FakeAuthenticator? authenticator,
  RecordedEvents? events,
  EtoroAuthLauncher? launcher,
}) => [
  practiceUserIdProvider.overrideWithValue('u1'),
  practiceTradingEnabledProvider.overrideWith((ref) async => true),
  practiceRepositoryProvider.overrideWithValue(repository),
  practiceAuthenticatorProvider.overrideWithValue(
    authenticator ?? FakeAuthenticator(),
  ),
  productEventsProvider.overrideWithValue(events ?? RecordedEvents()),
  etoroAuthLauncherProvider.overrideWithValue(launcher ?? FakeLauncher(null)),
];
