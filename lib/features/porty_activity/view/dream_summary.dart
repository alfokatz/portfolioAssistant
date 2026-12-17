import 'package:easy_localization/easy_localization.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';

/// "Ordené tu memoria: junté 3 y borré 2 viejas" a partir de los
/// argumentos de la corrida de dreaming (los ceros se omiten). Se usa en
/// "Lo que hizo Porty" y en "Lo que Porty sabe de vos".
String dreamSummary(PortyActivityItem item) {
  final parts = <String>[
    if (item.dreamMerged > 0)
      'porty_dream_part_merged'.plural(item.dreamMerged),
    if (item.dreamUpdated > 0)
      'porty_dream_part_updated'.plural(item.dreamUpdated),
    if (item.dreamDeleted > 0)
      'porty_dream_part_deleted'.plural(item.dreamDeleted),
  ];
  if (parts.isEmpty) {
    return item.labelArgs['style_changed'] == true
        ? 'porty_dream_summary_style'.tr()
        : 'porty_dream_summary_none'.tr();
  }
  final joined =
      parts.length == 1
          ? parts.first
          : '${parts.sublist(0, parts.length - 1).join(', ')} '
              '${'porty_dream_and'.tr()} ${parts.last}';
  return 'porty_dream_summary'.tr(namedArgs: {'parts': joined});
}
