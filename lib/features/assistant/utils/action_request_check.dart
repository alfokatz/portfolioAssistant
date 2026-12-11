import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';

/// S8 de la revisión de compliance (H13): la hoja de varias acciones solo
/// premarca lo que el usuario **pidió en ese turno**. Lo que Porty agregó
/// por su cuenta va sin marcar ("Idea de Porty"), y los valores que eligió
/// el modelo en un plan, una meta o un ajuste no se aprueban de a lote.
///
/// El modelo no declara nada (no hay campo en las tools ni regla en el
/// prompt): la app lo decide mirando el mensaje del usuario de ese turno.
/// Es deliberadamente conservador: ante la duda, "no lo pidió" (sin marcar,
/// o fuera de la hoja). Un falso "idea" cuesta un toque; un falso "pedido"
/// es aprobar por inercia algo que nadie pidió.
///
/// Todas las pistas son bilingües (es/en) y se buscan en el texto sin tildes
/// ni mayúsculas.
abstract final class ActionRequestCheck {
  /// Minúsculas y sin tildes: "Comprá" y "compra" quedan iguales.
  static String normalize(String text) {
    const from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const to = 'aaaaaeeeeiiiiooooouuuunc';
    final b = StringBuffer();
    for (final r in text.toLowerCase().runes) {
      final c = String.fromCharCode(r);
      final i = from.indexOf(c);
      b.write(i >= 0 ? to[i] : c);
    }
    return b.toString();
  }

  /// ¿[word] aparece como palabra entera en [normalized]?
  static bool mentions(String normalized, String word) {
    final w = normalize(word).trim();
    if (w.isEmpty) return false;
    return RegExp(
      '(?<![a-z0-9])${RegExp.escape(w)}(?![a-z0-9])',
    ).hasMatch(normalized);
  }

  /// ¿El usuario pidió esta propuesta en [userText]? Hace falta que nombre
  /// sobre qué (ticker, empresa o meta) **y** que use un verbo de esa
  /// acción. Un ticker suelto ("tengo MELI") no alcanza para una alerta.
  static bool requested(ActionProposal p, String userText) {
    final text = normalize(userText);
    if (text.trim().isEmpty) return false;
    return switch (p.kind) {
      ActionKind.buy => _about(p, text) && _buyCue.hasMatch(text),
      ActionKind.sell => _about(p, text) && _sellCue.hasMatch(text),
      ActionKind.delete => _about(p, text) && _deleteCue.hasMatch(text),
      ActionKind.alert => _about(p, text) && _alertCue.hasMatch(text),
      ActionKind.watch => _about(p, text) && _watchCue.hasMatch(text),
      ActionKind.manage => _manageRequested(p, text),
    };
  }

  /// ¿Los valores de la propuesta los escribió el usuario? Solo importa en
  /// plan de cartera, metas y ajustes (S8 b): ahí un valor elegido por el
  /// modelo es una sugerencia, no un pedido. Las demás propuestas no llevan
  /// valores del modelo (su precio sale del cierre, su ticker del usuario).
  static bool valuesFromUser(ActionProposal p, String userText) {
    final text = normalize(userText);
    final op = p.manageOp;
    if (p.kind != ActionKind.manage || op == null) return true;
    final target = p.manageTarget;
    final numbers = _numbersIn(text);
    switch (op) {
      case ManageOp.allocationSave:
        return _allocationFromUser(target, text, numbers);
      case ManageOp.goalHoldings:
        final tickers = target.tickers;
        if (tickers.isEmpty) return _clearCue.hasMatch(text);
        return tickers.every((t) => mentions(text, t));
      case ManageOp.goalOutsideSavings:
        final amount = target.amount;
        return amount != null && _hasNumber(numbers, amount);
      case ManageOp.goalContribution:
        // El monto lo escribió el usuario (el signo no: "saqué 50" es -50).
        final amount = target.amount;
        return amount != null && _hasNumber(numbers, amount.abs());
      case ManageOp.settingsChange:
        final changes = target.changes;
        return changes.isNotEmpty &&
            changes.entries.every((e) => _settingFromUser(e.key, e.value, text));
      default:
        return true;
    }
  }

  // ---------------------------------------------------------------- pedido

  static bool _about(ActionProposal p, String text) {
    if (p.ticker.isNotEmpty && mentions(text, p.ticker)) return true;
    // "Apple Inc." → "apple".
    final name = p.companyName;
    if (name != null) {
      final first = normalize(name).split(RegExp(r'[^a-z0-9]+')).first;
      if (first.length >= 4 && mentions(text, first)) return true;
    }
    return false;
  }

  static bool _aboutLabel(ActionProposal p, String text) {
    final label = p.targetLabel;
    if (label == null) return false;
    final words =
        normalize(label)
            .split(RegExp(r'[^a-z0-9]+'))
            .where((w) => w.length >= 4)
            .toList();
    return words.isNotEmpty && words.every((w) => mentions(text, w));
  }

  static bool _manageRequested(ActionProposal p, String text) {
    final op = p.manageOp;
    if (op == null) return false;
    return switch (op.link) {
      ManageLink.watchlist => _about(p, text) && _watchlistCue.hasMatch(text),
      ManageLink.alerts =>
        (_about(p, text) || _aboutLabel(p, text)) &&
            _alertManageCue.hasMatch(text),
      ManageLink.goal || ManageLink.goals =>
        _aboutLabel(p, text) || _goalCue.hasMatch(text),
      ManageLink.allocation => _allocationCue.hasMatch(text),
      ManageLink.settings => _settingsCue.hasMatch(text),
      ManageLink.memory => _memoryCue.hasMatch(text),
      ManageLink.broker => _brokerCue.hasMatch(text),
      ManageLink.agenda => _agendaCue.hasMatch(text),
    };
  }

  // Pistas por acción (sobre texto normalizado).
  static final _buyCue = RegExp(
    r'compr|bought|buy|purchas|\bsum[eao]|agreg|regist|\bcarg|aport|invert|'
    r'invirt|adquir|\badded\b|\blog\b|\blogged\b|anot',
  );
  static final _sellCue = RegExp(r'vend|\bsold\b|\bsell|cerr[eao]|liquid');
  static final _deleteCue = RegExp(
    r'borr|elimin|delet|remov|\bsac[aeo]|quit|equivoc|mistake|wrong',
  );
  static final _alertCue = RegExp(
    r'alert|avis|notific|notif|cuando|\bsi (baja|sube|llega|toca|cae|pasa|supera)|'
    r'\bif\b.{0,40}(hit|reach|drop|fall|rise|cross|above|below|go)|'
    r'\bping\b|let me know|warn|tell me',
  );
  static final _watchCue = RegExp(
    r'segu|vigil|watch|follow|\blista|monitor|track|\bojo\b',
  );
  static final _watchlistCue = RegExp(
    r'segu|watch|follow|avis|notif|dej[aeo]|quit|unfollow|stop|sac[aeo]|'
    r'apag|prend|activ|desactiv|turn (on|off)|mute',
  );
  static final _alertManageCue = RegExp(
    r'alert|paus|reactiv|resum|borr|elimin|delet|remov|\bsac[aeo]|quit',
  );
  static final _goalCue = RegExp(
    r'\bmeta|\bgoal|objetivo|cumpl|logr|achiev|inversion|holding|ahorr|saving|'
    r'cuent[ao]|vincul|asoci|link|aport|contribut|deposit|\bpus[eo]\b|\bput\b',
  );
  static final _allocationCue = RegExp(
    r'\bplan\b|reparto|distribuc|allocation|rebalanc|cartera objetivo|'
    r'target|aviso|recordatorio|aporte|\bremind',
  );
  static final _settingsCue = RegExp(
    r'ajuste|configur|setting|\btema\b|oscuro|claro|\bdark|\blight|theme|'
    r'vibra|haptic|notific|aviso|idioma|language|moneda|currency|silencio|'
    r'quiet|sensib|sensitiv|monto|informe|reporte|report',
  );
  static final _memoryCue = RegExp(
    r'olvid|forget|borr|clear|erase|delete|memoria|memory|\bsab[eo]s|\bknow',
  );
  // Avisos agendados: pedirlos ("avisame cada lunes", "recordame…", "remind
  // me every…") o gestionarlos (pausar, reactivar, cancelar, borrar); y lo
  // que Porty vigila ("vigilá…", "keep an eye on…", "dejá de vigilar").
  static final _agendaCue = RegExp(
    r'avis|recuerd|record[ae]|agend|program|notific|\bcada\b|todos los|'
    r'todas las|diari|seman|mensual|\bremind|schedule|notify|\bevery\b|'
    r'\beach\b|daily|weekly|monthly|\bping\b|let me know|'
    r'paus|reactiv|resum|cancel|borr|elimin|delet|remov|\bsac[aeo]|quit|'
    r'detener|\bstop|vigil|monitor|\bwatch|eye on|dej[aeá] de|no me avis',
  );
  static final _brokerCue = RegExp(
    r'sincron|actualiz|\bsync|conect|connect|desconect|disconnect|broker|'
    r'etoro|binance|ibkr|interactive|schwab|cuenta',
  );
  static final _clearCue = RegExp(
    r'ning|\bnone\b|\bno\b.{0,20}(inversion|holding)|todas?|sac[aeo]|quit|'
    r'desvincul|unlink|remove|clear',
  );

  // ----------------------------------------------------------------- valores

  static bool _allocationFromUser(
    ManageTarget t,
    String text,
    List<double> numbers,
  ) {
    final p = t.params;
    if (t.targets.isNotEmpty) {
      for (final e in t.targets.entries) {
        if (!mentions(text, e.key) || !_hasNumber(numbers, e.value)) {
          return false;
        }
      }
    }
    for (final key in const ['threshold', 'contribution_day']) {
      final v = p[key];
      if (v is num && v != 0 && !_hasNumber(numbers, v.toDouble())) {
        return false;
      }
    }
    final amount = p['contribution_amount'];
    if (amount is num && !_hasNumber(numbers, amount.toDouble())) return false;
    if (p['frequency'] != null &&
        !RegExp(r'seman|week|mens|\bmes\b|month|lunes|monday').hasMatch(text)) {
      return false;
    }
    if (p['notify'] is bool && !RegExp(r'avis|notif|alert').hasMatch(text)) {
      return false;
    }
    // Sin ningún dato propio (solo targets vacíos y nada más), no hay nada
    // que el usuario haya escrito.
    return t.targets.isNotEmpty ||
        p.keys.any(
          (k) => const {
            'threshold',
            'contribution_day',
            'contribution_amount',
            'frequency',
            'notify',
          }.contains(k),
        );
  }

  static final _settingKeywords = <String, RegExp>{
    AppSettingKeys.notifications: RegExp(r'notific|aviso|notif'),
    AppSettingKeys.priceAlerts: RegExp(r'alert|precio|price'),
    AppSettingKeys.bigMoves: RegExp(r'movimiento|big move|fuert|swing|moves'),
    AppSettingKeys.portfolioMoves: RegExp(r'cartera|portfolio'),
    AppSettingKeys.weeklyReport: RegExp(r'informe|reporte|report|semanal|weekly'),
    AppSettingKeys.earnings: RegExp(r'resultado|earnings|balance'),
    AppSettingKeys.showAmounts: RegExp(r'monto|amount|importe|bloque|lock'),
    AppSettingKeys.sensitivity: RegExp(r'sensib|sensitiv'),
    AppSettingKeys.quietHours: RegExp(r'silencio|quiet|molest|disturb|descanso'),
    AppSettingKeys.currency: RegExp(r'moneda|currency|divisa|peso|usd|dolar|euro'),
    AppSettingKeys.theme: RegExp(r'\btema\b|oscuro|claro|\bdark|\blight|theme|\bmodo'),
    AppSettingKeys.haptics: RegExp(r'vibra|haptic'),
    AppSettingKeys.language: RegExp(r'idioma|language|ingles|english|espanol|spanish'),
  };

  static final _offCue = RegExp(
    r'apag|desactiv|\bsac[aeo]|\boff\b|disable|turn off|\bsin\b|no quiero|'
    r'dej[aeo] de|stop|mute',
  );
  static final _onCue = RegExp(
    r'prend|activ|\bon\b|enable|turn on|\bpon[eé]?\b|habilit|quiero',
  );

  static bool _settingFromUser(String key, Object? value, String text) {
    final keyword = _settingKeywords[key];
    if (keyword == null || !keyword.hasMatch(text)) return false;
    if (AppSettingKeys.toggles.contains(key) && value is bool) {
      final off = _offCue.hasMatch(text);
      final on = _onCue.hasMatch(text);
      // Sin ninguna pista de si lo prende o lo apaga, el valor lo puso el
      // modelo. Si las dos pistas están, no se puede saber: tampoco.
      if (off == on) return false;
      return value ? on : off;
    }
    switch (key) {
      case AppSettingKeys.sensitivity:
        return switch (value) {
          'high' => RegExp(r'alt|high|mas sensible|more').hasMatch(text),
          'low' => RegExp(r'baj|low|menos|less').hasMatch(text),
          _ => RegExp(r'normal|medi|default').hasMatch(text),
        };
      case AppSettingKeys.quietHours:
        if (value == 'off') return _offCue.hasMatch(text);
        final hours = RegExp(r'\d{1,2}')
            .allMatches('$value')
            .map((m) => double.parse(m.group(0)!))
            .toList();
        final numbers = _numbersIn(text);
        return hours.isNotEmpty && hours.every((h) => _hasNumber(numbers, h));
      case AppSettingKeys.currency:
        final code = '$value'.toLowerCase();
        return mentions(text, code) ||
            RegExp(r'dolar|dollar|peso|euro|real').hasMatch(text);
      case AppSettingKeys.theme:
        return switch (value) {
          'dark' => RegExp(r'oscur|dark|noche|night').hasMatch(text),
          'light' => RegExp(r'clar|light').hasMatch(text),
          _ => RegExp(r'sistema|system|auto').hasMatch(text),
        };
      case AppSettingKeys.language:
        return value == 'en'
            ? RegExp(r'ingles|english').hasMatch(text)
            : RegExp(r'espanol|spanish').hasMatch(text);
    }
    return false;
  }

  // ----------------------------------------------------------------- números

  /// Los números del texto, con las lecturas posibles de "1.234,5" y
  /// "1,234.5".
  static List<double> _numbersIn(String text) {
    final out = <double>[];
    for (final m in RegExp(r'\d+(?:[.,]\d+)*').allMatches(text)) {
      final raw = m.group(0)!;
      for (final candidate in {
        raw.replaceAll(',', '.'),
        raw.replaceAll('.', '').replaceAll(',', '.'),
        raw.replaceAll(',', ''),
      }) {
        final v = double.tryParse(candidate);
        if (v != null) out.add(v);
      }
    }
    return out;
  }

  static bool _hasNumber(List<double> numbers, double v) =>
      numbers.any((n) => (n - v).abs() <= 0.005 + v.abs() * 1e-6);
}
