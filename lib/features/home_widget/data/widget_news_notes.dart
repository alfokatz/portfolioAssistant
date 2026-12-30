import 'package:portfolio_assistant/features/home_widget/data/widget_items_cache.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_local_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Qué pasó en cada noticia del widget, por url: sale de los resúmenes que
/// Noticias ya guardó en el teléfono. No pide nada a la red (no gasta).
Map<String, String> widgetNewsNotes({
  required SharedPreferences prefs,
  required String uid,
  required String lang,
  required WidgetItemsCacheEntry? entry,
  required DateTime Function() now,
}) {
  if (entry == null) return const {};
  return NewsLocalCache(preferences: prefs, userId: uid, clock: now).readShorts(
    [
      for (final i in entry.items)
        if (i.isNews && i.url != null) i.url!,
    ],
    lang,
  );
}
