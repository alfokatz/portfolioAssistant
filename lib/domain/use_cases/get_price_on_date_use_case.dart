import 'package:dartz/dartz.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/base/base_use_case.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/utils/price_on_date.dart';
import 'package:portfolio_assistant/infraestructure/repositories/quote_repository_impl.dart';

class GetPriceOnDateParams {
  final String ticker;
  final DateTime date;

  GetPriceOnDateParams({
    required this.ticker,
    required this.date,
  });
}

/// El cierre de una fecha (o del último día con mercado). 0 = no se sabe: la
/// pantalla deja el precio vacío para que lo escriba el usuario.
class GetPriceOnDateUseCase extends BaseUseCase<double, GetPriceOnDateParams> {
  final QuoteRepository quoteRepository;

  GetPriceOnDateUseCase({required this.quoteRepository});

  @override
  Future<Either<HttpError, double>> call({
    required GetPriceOnDateParams params,
  }) async {
    final result = await quoteRepository.getHistoricalDaily(params.ticker);
    return result.map(
      (candles) => PriceOnDate.closeOn(candles, params.date) ?? 0,
    );
  }
}

final getPriceOnDateUseCaseProvider = Provider(
  (ref) => GetPriceOnDateUseCase(
    quoteRepository: ref.watch(quoteRepositoryProvider),
  ),
);

