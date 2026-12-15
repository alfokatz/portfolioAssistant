import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';

final newsExplainClientProvider = Provider<NewsExplainClient>(
  (_) => NewsExplainClient(),
);

/// El resumen de Porty de una nota. Queda en memoria la sesión (no
/// autoDispose): volver a la misma nota no lo pide de nuevo. La caché
/// fuerte es la del servidor, compartida.
final newsExplanationProvider =
    FutureProvider.family<NewsExplanation?, NewsExplainRequest>(
      (ref, request) => ref.read(newsExplainClientProvider).explain(request),
    );
