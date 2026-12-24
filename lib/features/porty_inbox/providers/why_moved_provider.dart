import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_messages_provider.dart';

/// Hasta cuándo un mensaje `why_moved` cuenta como "ya recolectado" para el
/// chat (`get_news` no vuelve a buscar en la web).
const whyMovedFreshness = Duration(hours: 48);

/// Los titulares textuales del último mensaje `why_moved` de [ticker] de las
/// últimas 48 h (de `porty_inbox`, ya cargado). Vacío si no hay mensaje; un
/// mensaje sin titulares también da vacío (el chat usa `why_moved_none`).
/// Reloj inyectable para tests.
final whyMovedClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final whyMovedHeadlinesProvider = Provider.family<List<PortyHeadline>, String>((
  ref,
  ticker,
) {
  final now = ref.read(whyMovedClockProvider)();
  final wanted = ticker.trim().toUpperCase();
  PortyMessage? latest;
  for (final m in ref.watch(portyMessagesProvider).messages) {
    if (!m.isWhyMoved) continue;
    if (m.whyMovedTicker?.toUpperCase() != wanted) continue;
    if (now.difference(m.createdAt) > whyMovedFreshness) continue;
    if (latest == null || m.createdAt.isAfter(latest.createdAt)) latest = m;
  }
  return latest?.headlines ?? const [];
});
