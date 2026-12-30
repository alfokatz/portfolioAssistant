import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/repositories/fx_rates.dart';
import 'package:portfolio_assistant/domain/use_cases/add_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_current_price_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_price_on_date_use_case.dart';
import 'package:portfolio_assistant/domain/utils/position_draft_math.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/yahoo_quote_remote_data_source.dart';
import 'package:portfolio_assistant/presentation/flows/position/providers/price_entry_loader.dart';
import 'package:portfolio_assistant/presentation/flows/position/states/add_position_state.dart';
import 'package:portfolio_assistant/presentation/flows/position/states/price_entry.dart';

class AddPositionProvider extends StateNotifier<AddPositionState> {
  AddPositionProvider({
    required AddPositionArgs args,
    required this.getPriceOnDateUseCase,
    required this.getCurrentPriceUseCase,
    this.fx = const NoFxRates(),
  }) : super(
         AddPositionState(
           purchaseDate: DateTime.now(),
           datePicked: args.prefilledPrice != null,
           tickerText: args.prefilledTicker ?? '',
           quantityText: args.prefilledQuantity?.toString() ?? '',
           priceText: args.prefilledPrice?.toString() ?? '',
           // El precio que trae Porty del chat ya está en dólares.
           entry: PriceEntry(inNative: args.prefilledPrice == null),
         ),
       );

  final GetPriceOnDateUseCase getPriceOnDateUseCase;
  final GetCurrentPriceUseCase getCurrentPriceUseCase;
  final FxRates fx;

  /// El usuario escribió el precio a mano: ya no se completa solo.
  bool _priceEditedByUser = false;

  Future<void> setPurchaseDate(DateTime date) async {
    state = state.copyWith(purchaseDate: date, datePicked: true);
    await fetchPriceForDate();
  }

  Future<void> fetchPriceForDate() async {
    final ticker = state.tickerText.trim();
    if (ticker.isEmpty || !state.datePicked) return;

    state = state.copyWith(loadingPrice: true);

    final result = await getPriceOnDateUseCase.call(
      params: GetPriceOnDateParams(ticker: ticker, date: state.purchaseDate),
    );

    final entry = await _loadEntry(ticker);
    if (!mounted) return;
    result.fold(
      (_) => _setPriceOfDate(null, entry),
      (price) => _setPriceOfDate(price > 0 ? price : null, entry),
    );

    await fetchCurrentPrice();
  }

  /// El precio de la fecha elegida. Lo que escribió el usuario no se pisa; si
  /// no se sabe el de ese día, el campo queda vacío (dejar el de hoy sería
  /// inventar la ganancia).
  void _setPriceOfDate(double? usd, PriceEntry entry) {
    state = state.copyWith(
      loadingPrice: false,
      entry: entry,
      priceText:
          _priceEditedByUser
              ? null
              : usd == null
              ? ''
              : entry.textFromUsd(usd),
    );
  }

  Future<void> fetchCurrentPrice() async {
    final ticker = state.tickerText.trim();
    if (ticker.isEmpty) return;

    state = state.copyWith(loadingCurrent: true);

    final result = await getCurrentPriceUseCase.call(params: ticker);
    final entry = await _loadEntry(ticker);
    if (!mounted) return;

    result.fold(
      (_) =>
          state = state.copyWith(
            loadingCurrent: false,
            clearCurrentPrice: true,
            entry: entry,
          ),
      (price) =>
          state = state.copyWith(
            loadingCurrent: false,
            currentPrice: price,
            entry: entry,
            // Con la fecha de hoy (sin elegir otra), el precio de compra es el
            // actual, salvo que el usuario lo haya escrito él.
            priceText:
                !state.datePicked &&
                        PositionDraftMath.acceptsFetchedPrice(
                          fetched: price,
                          editedByUser: _priceEditedByUser,
                        )
                    ? entry.textFromUsd(price)
                    : null,
          ),
    );
  }

  Future<PriceEntry> _loadEntry(String ticker) => loadPriceEntry(
    fx,
    ticker: ticker,
    date: state.purchaseDate,
    inNative: state.entry.inNative,
  );

  /// Escribir en la moneda en la que cotiza o en dólares: el precio que ya
  /// estaba se pasa a la otra.
  void setPriceInNative(bool value) {
    final before = state.entry;
    final usd = purchasePrice();
    final entry = before.withChoice(value);
    final amount =
        state.mode == BuyInputMode.usd
            ? PositionDraftMath.positive(state.quantityText)
            : null;
    state = state.copyWith(
      entry: entry,
      // Un monto en plata va en la misma moneda que el precio.
      quantityText:
          amount == null ? null : entry.textFromUsd(before.toUsd(amount)),
      priceText: usd == null ? null : entry.textFromUsd(usd),
    );
  }

  void setMode(BuyInputMode mode) {
    state = state.copyWith(mode: mode);
  }

  void setTickerText(String value) {
    state = state.copyWith(tickerText: value);
  }

  void setQuantityText(String value) {
    state = state.copyWith(quantityText: value);
  }

  /// Lo que el usuario escribe en el precio (no el autocompletado).
  void setPriceText(String value) {
    _priceEditedByUser = true;
    state = state.copyWith(priceText: value);
  }

  /// Lo que dice el campo, en la moneda elegida.
  double? enteredPrice() => PositionDraftMath.positive(state.priceText);

  /// El precio de compra en dólares: lo que se guarda.
  double? purchasePrice() {
    final entered = enteredPrice();
    return entered == null ? null : state.entry.toUsd(entered);
  }

  double? shares() => PositionDraftMath.shares(
    amountText: state.quantityText,
    isUsd: state.mode == BuyInputMode.usd,
    // El monto y el precio están en la misma moneda.
    price: enteredPrice(),
  );

  Future<AddPositionSaveResult> save({
    required AddPositionUseCase addPositionUseCase,
  }) async {
    final shareCount = shares();
    final price = purchasePrice();
    if (shareCount == null || price == null) {
      return const AddPositionSaveResult.invalidInput();
    }

    state = state.copyWith(saving: true);

    final result = await addPositionUseCase.call(
      params: AddPositionParams(
        ticker: state.tickerText,
        quantity: shareCount,
        purchasePrice: price,
        purchaseDate: state.purchaseDate,
      ),
    );

    state = state.copyWith(saving: false);

    return result.fold(
      AddPositionSaveResult.failure,
      (_) => const AddPositionSaveResult.success(),
    );
  }
}

sealed class AddPositionSaveResult {
  const AddPositionSaveResult();

  const factory AddPositionSaveResult.invalidInput() =
      AddPositionInvalidInputResult;
  const factory AddPositionSaveResult.success() = AddPositionSuccessResult;
  const factory AddPositionSaveResult.failure(HttpError error) =
      AddPositionFailureResult;
}

final class AddPositionInvalidInputResult extends AddPositionSaveResult {
  const AddPositionInvalidInputResult();
}

final class AddPositionSuccessResult extends AddPositionSaveResult {
  const AddPositionSuccessResult();
}

final class AddPositionFailureResult extends AddPositionSaveResult {
  const AddPositionFailureResult(this.error);

  final HttpError error;
}

final addPositionProvider = StateNotifierProvider.autoDispose
    .family<AddPositionProvider, AddPositionState, AddPositionArgs>(
      (ref, args) => AddPositionProvider(
        args: args,
        getPriceOnDateUseCase: ref.watch(getPriceOnDateUseCaseProvider),
        getCurrentPriceUseCase: ref.watch(getCurrentPriceUseCaseProvider),
        fx: ref.watch(fxRatesProvider),
      ),
    );
