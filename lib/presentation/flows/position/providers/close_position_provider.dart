import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/closed_position.dart';
import 'package:portfolio_assistant/domain/repositories/fx_rates.dart';
import 'package:portfolio_assistant/domain/use_cases/close_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_price_on_date_use_case.dart';
import 'package:portfolio_assistant/domain/utils/position_draft_math.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/yahoo_quote_remote_data_source.dart';
import 'package:portfolio_assistant/presentation/flows/position/providers/price_entry_loader.dart';
import 'package:portfolio_assistant/presentation/flows/position/states/close_position_state.dart';

class ClosePositionProvider extends StateNotifier<ClosePositionState> {
  ClosePositionProvider({
    required this.args,
    required this.getPriceOnDateUseCase,
    this.fx = const NoFxRates(),
  }) : super(
         ClosePositionState(
           closeDate: DateTime.now(),
           sellAmountText: args.quantity.toString(),
         ),
       );

  final ClosePositionArgs args;
  final GetPriceOnDateUseCase getPriceOnDateUseCase;
  final FxRates fx;

  Future<void> init() => fetchPriceForDate();

  Future<void> setCloseDate(DateTime date) async {
    state = state.copyWith(closeDate: date);
    await fetchPriceForDate();
  }

  Future<void> fetchPriceForDate() async {
    state = state.copyWith(loadingPrice: true);

    final result = await getPriceOnDateUseCase.call(
      params: GetPriceOnDateParams(ticker: args.ticker, date: state.closeDate),
    );

    final entry = await loadPriceEntry(
      fx,
      ticker: args.ticker,
      date: state.closeDate,
      inNative: state.entry.inNative,
    );
    if (!mounted) return;
    result.fold(
      (_) => state = state.copyWith(loadingPrice: false, entry: entry),
      (price) {
        state = state.copyWith(
          loadingPrice: false,
          entry: entry,
          // Sin precio de ese día, vacío: nunca el de otra fecha.
          priceText: price > 0 ? entry.textFromUsd(price) : '',
        );
      },
    );
  }

  void setScope(CloseScope scope) {
    state = state.copyWith(
      scope: scope,
      sellAmountText:
          scope == CloseScope.all
              ? args.quantity.toString()
              : state.sellAmountText,
    );
  }

  /// Ver `AddPositionProvider.setPriceInNative`.
  void setPriceInNative(bool value) {
    final before = state.entry;
    final usd = closePrice();
    final entry = before.withChoice(value);
    final amount =
        state.sellMode == SellInputMode.usd
            ? PositionDraftMath.positive(state.sellAmountText)
            : null;
    state = state.copyWith(
      entry: entry,
      // Un monto en plata va en la misma moneda que el precio.
      sellAmountText:
          amount == null ? null : entry.textFromUsd(before.toUsd(amount)),
      priceText: usd == null ? null : entry.textFromUsd(usd),
    );
  }

  void setSellMode(SellInputMode mode) {
    state = state.copyWith(sellMode: mode);
  }

  void setPriceText(String value) {
    state = state.copyWith(priceText: value);
  }

  void setSellAmountText(String value) {
    state = state.copyWith(sellAmountText: value);
  }

  /// Lo que dice el campo, en la moneda elegida.
  double? enteredPrice() => PositionDraftMath.positive(state.priceText);

  /// El precio de venta en dólares: lo que se guarda.
  double? closePrice() {
    final entered = enteredPrice();
    return entered == null ? null : state.entry.toUsd(entered);
  }

  double? sharesToSell() {
    if (state.scope == CloseScope.all) return args.quantity;

    return PositionDraftMath.shares(
      amountText: state.sellAmountText,
      isUsd: state.sellMode == SellInputMode.usd,
      // El monto y el precio están en la misma moneda.
      price: enteredPrice(),
    );
  }

  Future<ClosePositionSaveResult> save({
    required ClosePositionUseCase closePositionUseCase,
  }) async {
    final shares = sharesToSell();
    final price = closePrice();
    if (shares == null || price == null || shares <= 0 || price <= 0) {
      return const ClosePositionSaveResult.invalidInput();
    }

    state = state.copyWith(saving: true);

    final result = await closePositionUseCase.call(
      params: ClosePositionParams(
        positionId: args.positionId,
        quantity: shares,
        closePrice: price,
        closeDate: state.closeDate,
      ),
    );

    state = state.copyWith(saving: false);

    return result.fold(
      ClosePositionSaveResult.failure,
      ClosePositionSaveResult.success,
    );
  }
}

sealed class ClosePositionSaveResult {
  const ClosePositionSaveResult();

  const factory ClosePositionSaveResult.invalidInput() =
      ClosePositionInvalidInputResult;
  const factory ClosePositionSaveResult.success(ClosedPosition closed) =
      ClosePositionSuccessResult;
  const factory ClosePositionSaveResult.failure(HttpError error) =
      ClosePositionFailureResult;
}

final class ClosePositionInvalidInputResult extends ClosePositionSaveResult {
  const ClosePositionInvalidInputResult();
}

final class ClosePositionSuccessResult extends ClosePositionSaveResult {
  const ClosePositionSuccessResult(this.closed);

  /// La venta guardada (para la pantalla de éxito).
  final ClosedPosition closed;
}

final class ClosePositionFailureResult extends ClosePositionSaveResult {
  const ClosePositionFailureResult(this.error);

  final HttpError error;
}

final closePositionProvider = StateNotifierProvider.autoDispose
    .family<ClosePositionProvider, ClosePositionState, ClosePositionArgs>(
      (ref, args) => ClosePositionProvider(
        args: args,
        getPriceOnDateUseCase: ref.watch(getPriceOnDateUseCaseProvider),
        fx: ref.watch(fxRatesProvider),
      ),
    );
