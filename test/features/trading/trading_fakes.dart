// Fakes de comprar y vender: el "servidor" se programa por operación.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/etoro/data/etoro_connection_repository.dart';
import 'package:portfolio_assistant/features/trading/data/trading_authenticator.dart';
import 'package:portfolio_assistant/features/trading/data/trading_repository.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/features/trading/providers/trading_provider.dart';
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

TradingOrder order({
  String id = 'o1',
  TradingSide side = TradingSide.buy,
  TradingOrderStatus status = TradingOrderStatus.previewed,
  String ticker = 'AAPL',
  String? companyName = 'Apple',
  double price = 243.18,
  double? amountUsd = 100,
  double? units,
  double? estimatedUnits = 0.4112,
  double? filledPrice,
  double? filledUnits,
  String? rejectReason,
  bool demo = false,
}) => TradingOrder(
  id: id,
  demo: demo,
  side: side,
  ticker: ticker,
  companyName: companyName,
  status: status,
  quotePrice: price,
  amountUsd: side == TradingSide.buy ? amountUsd : null,
  units: units,
  estimatedUnits: estimatedUnits,
  cashAfterUsd: 99900,
  weightAfterPct: 12.5,
  filledPrice: filledPrice,
  filledUnits: filledUnits,
  rejectReason: rejectReason,
  createdAt: DateTime(2026, 12, 29),
);

TradingPosition position(String id, {double units = 2, String? name}) =>
    TradingPosition(
      positionId: id,
      ticker: 'AAPL',
      name: name ?? 'Apple',
      units: units,
      openPrice: 200,
      currentPrice: 243.18,
      openedAt: DateTime(2026, 12, 20),
    );

class FakeTradingRepository implements TradingRepository {
  FakeTradingRepository({
    this.connection = TradingConnectionStatus.connected,
    this.account = const TradingPortfolio(cashUsd: 100000),
    this.orders = const [],
    this.demo = false,
  });

  bool demo;
  bool accountFails = false;

  TradingConnectionStatus connection;
  TradingPortfolio account;
  List<TradingOrder> orders;
  bool portfolioFails = false;

  final calls = <String>[];
  final previews = <Map<String, Object?>>[];

  FutureOr<TradingOrder> Function() onPreview = order;
  FutureOr<TradingOrder> Function() onConfirm =
      () => order(status: TradingOrderStatus.accepted);
  FutureOr<TradingOrder> Function() onStatus =
      () => order(
        status: TradingOrderStatus.filled,
        filledPrice: 243.2,
        filledUnits: 0.4111,
      );

  FutureOr<TradingOrder> Function() onCancel =
      () => order(status: TradingOrderStatus.cancelled);

  int count(String call) => calls.where((c) => c == call).length;

  @override
  Future<TradingOrder> preview(Map<String, Object?> request) async {
    calls.add('preview');
    previews.add(request);
    return onPreview();
  }

  @override
  Future<TradingOrder> confirm(String orderId) async {
    calls.add('confirm');
    return onConfirm();
  }

  @override
  Future<TradingOrder> status(String orderId) async {
    calls.add('status');
    return onStatus();
  }

  @override
  Future<TradingOrder> cancel(String orderId) async {
    calls.add('cancel');
    return onCancel();
  }

  @override
  Future<TradingAccount> loadAccount() async {
    if (accountFails) throw const TradingException('network');
    return (status: connection, demo: demo);
  }

  @override
  Future<TradingPortfolio> portfolio() async {
    if (portfolioFails) throw const TradingException('trading_unavailable');
    return account;
  }

  @override
  Future<List<TradingOrder>> recentOrders({required bool demo}) async =>
      orders.where((o) => o.demo == demo).toList();

  @override
  Future<Uri> startConnect() async => Uri.parse('https://example.com/auth');

  ({String status, String? reason}) linked = (status: 'ok', reason: null);

  @override
  Future<({String status, String? reason})> completeConnect(
    String handle,
  ) async {
    calls.add('complete:$handle');
    if (linked.status == 'ok') connection = TradingConnectionStatus.connected;
    return linked;
  }

  @override
  Future<void> disconnect() async {
    calls.add('disconnect');
    connection = TradingConnectionStatus.notConnected;
  }
}

class FakeAuthenticator implements TradingAuthenticator {
  FakeAuthenticator([this.result = TradingAuthResult.confirmed]);

  TradingAuthResult result;
  int asked = 0;

  @override
  Future<TradingAuthResult> authenticate() async {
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

List<Override> tradingOverrides({
  required FakeTradingRepository repository,
  FakeAuthenticator? authenticator,
  RecordedEvents? events,
  EtoroAuthLauncher? launcher,
  Future<void> Function()? syncPortfolio,
}) => [
  tradingPortfolioSyncProvider.overrideWithValue(syncPortfolio ?? () async {}),
  tradingUserIdProvider.overrideWithValue('u1'),
  tradingEnabledProvider.overrideWith((ref) async => true),
  tradingRepositoryProvider.overrideWithValue(repository),
  tradingAuthenticatorProvider.overrideWithValue(
    authenticator ?? FakeAuthenticator(),
  ),
  productEventsProvider.overrideWithValue(events ?? RecordedEvents()),
  etoroAuthLauncherProvider.overrideWithValue(launcher ?? FakeLauncher(null)),
];
