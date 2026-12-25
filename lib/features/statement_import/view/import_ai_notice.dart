import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Aviso de importación (O7): la captura o el PDF se mandan a OpenAI, que
/// puede conservarlos hasta 30 días. Se muestra antes de abrir el selector
/// de archivos y una sola vez por versión del texto: si el aviso cambia, se
/// sube [version] y vuelve a aparecer.
abstract final class ImportAiNotice {
  static const version = 1;
  static const prefsKey = 'import_ai_notice_version';

  /// `true` si el usuario ya aceptó esta versión (o la acepta ahora).
  /// "Ahora no" devuelve `false` y el llamador no abre el selector.
  static Future<bool> ensureAccepted(BuildContext context) async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if ((prefs.getInt(prefsKey) ?? 0) >= version) return true;
    } catch (_) {
      // Sin preferencias legibles se muestra el aviso (falla cerrado).
    }
    if (!context.mounted) return false;
    final accepted = await ConfirmSheet.show(
      context,
      title: 'import_ai_notice_title'.tr(),
      body: 'import_ai_notice'.tr(),
      confirmLabel: 'import_ai_notice_accept'.tr(),
      cancelLabel: 'import_ai_notice_skip'.tr(),
      destructive: false,
    );
    if (accepted) {
      try {
        await prefs?.setInt(prefsKey, version);
      } catch (_) {}
    }
    return accepted;
  }
}
