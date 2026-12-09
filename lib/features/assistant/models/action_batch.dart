import 'package:easy_localization/easy_localization.dart';
import 'package:portfolio_assistant/domain/entities/closed_position.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/tools/action_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/insight_tools.dart';
import 'package:portfolio_assistant/features/assistant/utils/action_request_check.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:uuid/uuid.dart';

/// Cómo terminó de ejecutarse una propuesta (una por una, también dentro de
/// la hoja). Las fallas no deshacen lo que salió bien.
sealed class ActionOutcome {
  const ActionOutcome();
}

/// Se hizo. [record] es el registro de "Lo que hizo Porty" (con su inverso);
/// `null` si la acción se hizo pero no se pudo anotar (sin red al registrar):
/// el recibo la muestra hecha, sin "Deshacer".
final class ActionDone extends ActionOutcome {
  const ActionDone({this.record, this.closedPosition});

  final PortyActionRecord? record;

  /// Venta: la posición cerrada que quedó registrada.
  final ClosedPosition? closedPosition;
}

/// No se pudo; [message] es para el usuario.
final class ActionFailed extends ActionOutcome {
  const ActionFailed(this.message);

  final String message;
}

/// El plan no la incluye: no se hizo y queda pendiente. El paywall se abre
/// una sola vez, al terminar (no en el medio de la hoja).
final class ActionNeedsPlan extends ActionOutcome {
  const ActionNeedsPlan({
    required this.reason,
    required this.source,
    required this.feature,
  });

  final PaywallReason reason;
  final String source;
  final PlanFeature? feature;
}

/// Qué lugar tiene una propuesta en la hoja (S8 de la revisión de
/// compliance).
enum BatchLine {
  /// La pidió el usuario en este turno: va marcada.
  requested,

  /// La agregó Porty: va sin marcar y dice "Idea de Porty".
  idea,

  /// Un plan, meta o ajuste con valores que eligió el modelo: no se aprueba
  /// de a lote ("Falta un dato tuyo para guardar esto"); se revisa en su
  /// card.
  needsInput,

  /// Una compra o venta que el usuario no contó en la charla: nunca se
  /// ofrece en la hoja; queda solo en su card.
  outsideSheet,
}

/// Una propuesta de la respuesta y su lugar en la hoja.
class BatchItem {
  const BatchItem({required this.proposal, required this.line});

  final ActionProposal proposal;
  final BatchLine line;

  /// Entra en la hoja (con casilla).
  bool get inSheet => line == BatchLine.requested || line == BatchLine.idea;

  /// Viene marcada.
  bool get preChecked => line == BatchLine.requested;
}

/// Las propuestas de una respuesta, agrupadas. Con 2 o más que entran en la
/// hoja, debajo de la respuesta aparece la barra "N acciones · Revisar y
/// aprobar"; con una sola, todo sigue como con la card suelta.
///
/// Vive en `AssistantState` (no en un `State` de widget) por lo mismo que
/// `ActionProposalProgress`: la fila se desmonta al scrollear.
class ActionBatch {
  const ActionBatch({
    required this.id,
    required this.surfaceId,
    required this.items,
    this.turnId,
    this.outcomes = const {},
    this.running = false,
    this.sheetRan = false,
  });

  /// Identifica la hoja (`batch_id` de lo que registra).
  final String id;
  final String surfaceId;

  /// El turno de la respuesta (une el registro con `ai_turn_usage`).
  final String? turnId;

  /// En el orden en que Porty las propuso: es el orden en que se ejecutan.
  final List<BatchItem> items;

  /// Cómo terminó cada propuesta que se ejecutó (por `proposal_id`), sea
  /// por la hoja o por su card.
  final Map<String, ActionOutcome> outcomes;

  /// La hoja se está ejecutando (evita el doble toque, junto con el
  /// `saving` de cada propuesta).
  final bool running;

  /// La hoja ya se ejecutó una vez.
  final bool sheetRan;

  List<BatchItem> get sheetItems => [
    for (final i in items)
      if (i.inSheet) i,
  ];

  BatchItem? itemOf(String proposalId) {
    for (final i in items) {
      if (i.proposal.id == proposalId) return i;
    }
    return null;
  }

  bool contains(String proposalId) => itemOf(proposalId) != null;

  /// Las que entran en la hoja y siguen pendientes según [progressOf].
  List<BatchItem> openSheetItems(
    ActionProposalProgress Function(String proposalId) progressOf,
  ) => [
    for (final i in sheetItems)
      if (progressOf(i.proposal.id).status == ActionProposalStatus.pending) i,
  ];

  /// La barra se ofrece: hoja sin ejecutar y 2 o más propuestas pendientes
  /// que entran en ella.
  bool showsBar(ActionProposalProgress Function(String) progressOf) =>
      !sheetRan && !running && openSheetItems(progressOf).length >= 2;

  ActionBatch copyWith({
    Map<String, ActionOutcome>? outcomes,
    bool? running,
    bool? sheetRan,
  }) => ActionBatch(
    id: id,
    surfaceId: surfaceId,
    turnId: turnId,
    items: items,
    outcomes: outcomes ?? this.outcomes,
    running: running ?? this.running,
    sheetRan: sheetRan ?? this.sheetRan,
  );

  /// Arma el grupo de [surfaceId] con las propuestas `ok` de [calls] (las
  /// tool calls del turno). `null` si no hay ninguna.
  ///
  /// [userText] es lo que escribió el usuario en ese turno: de ahí sale qué
  /// pidió y qué agregó Porty (ver [ActionRequestCheck]).
  static ActionBatch? build({
    required String surfaceId,
    required String userText,
    required List<ToolCallRecord> calls,
    String? turnId,
    String? id,
  }) {
    final seen = <String>{};
    final items = <BatchItem>[];
    for (final call in calls) {
      if (!ActionTools.proposalTools.contains(call.name)) continue;
      if (InsightTools.suppressesProposal(calls, call.name)) continue;
      final p = ActionProposal.fromToolResult(call.result);
      if (p == null || !seen.add(p.id)) continue;
      items.add(BatchItem(proposal: p, line: _lineFor(p, userText)));
    }
    if (items.isEmpty) return null;
    return ActionBatch(
      id: id ?? const Uuid().v4(),
      surfaceId: surfaceId,
      turnId: turnId,
      items: items,
    );
  }

  static BatchLine _lineFor(ActionProposal p, String userText) {
    final requested = ActionRequestCheck.requested(p, userText);
    final isTrade = p.kind == ActionKind.buy || p.kind == ActionKind.sell;
    // Registrar una compra o venta solo si el usuario la contó (S8 c).
    if (isTrade && !requested) return BatchLine.outsideSheet;
    if (!ActionRequestCheck.valuesFromUser(p, userText)) {
      return BatchLine.needsInput;
    }
    return requested ? BatchLine.requested : BatchLine.idea;
  }
}

/// El texto de una acción hecha: clave de `porty_action_*` y sus
/// argumentos, ya formateados. Es lo que se guarda en `porty_actions`
/// (nunca texto libre) y lo que muestra el recibo.
class ActionLabel {
  const ActionLabel(this.key, this.args);

  final String key;
  final Map<String, String> args;

  String get text => key.tr(namedArgs: args);

  factory ActionLabel.forDraft(ActionDraft d) {
    final kind = portyKindOf(d.kind);
    final op = d.manageOp?.wire;
    final key = PortyActionLabels.keyFor(kind, op: op);
    final shares = d.shares;
    final goal = d.targetLabel;
    return ActionLabel(
      PortyActionLabels.isValidKey(key) ? key : 'porty_action_unknown',
      {
        if (d.ticker.isNotEmpty) 'ticker': d.ticker,
        if (shares != null) 'quantity': AppNumberFormat.shares(shares),
        if (goal != null) 'goal': goal,
        if (goal != null) 'title': goal,
        if (d.manageTarget.params['broker'] != null)
          'broker': switch (d.manageTarget.params['broker']) {
            'binance' => 'Binance',
            'snaptrade' => 'qa_ma_broker_others'.tr(),
            _ => 'eToro',
          },
      },
    );
  }
}

/// La línea del recibo de una acción que falló. Es neutra: el rótulo de lo
/// hecho ("Compra registrada: …") se contradice con "No pude hacer esto".
/// Con el sujeto de la acción ("3 VOO"), o sin él si no tiene.
String failedReceiptLine(ActionProposal proposal, ActionDraft? draft) {
  final args = draft == null ? const <String, String>{} : ActionLabel.forDraft(draft).args;
  final ticker = args['ticker'] ?? proposal.ticker;
  final quantity = args['quantity'];
  final subject =
      quantity != null && ticker.isNotEmpty
          ? '$quantity $ticker'
          : ticker.isNotEmpty
          ? ticker
          : args['goal'] ?? args['broker'] ?? proposal.targetLabel;
  if (subject == null || subject.isEmpty) {
    return 'batch_receipt_failed_plain'.tr();
  }
  final isTrade =
      (draft?.kind ?? proposal.kind) == ActionKind.buy ||
      (draft?.kind ?? proposal.kind) == ActionKind.sell;
  return (isTrade ? 'batch_receipt_failed_trade' : 'batch_receipt_failed_line')
      .tr(namedArgs: {'subject': subject});
}

/// Cuántas propuestas terminaron cómo, para `assistant_proposal_result`.
({int approved, int failed, int cancelled}) outcomeCounts(
  ActionBatch batch,
  ActionProposalProgress Function(String) progressOf,
) {
  var approved = 0;
  var failed = 0;
  var cancelled = 0;
  for (final i in batch.items) {
    switch (progressOf(i.proposal.id).status) {
      case ActionProposalStatus.done:
        approved++;
      case ActionProposalStatus.failed:
        failed++;
      case ActionProposalStatus.cancelled || ActionProposalStatus.pending:
        cancelled++;
      case ActionProposalStatus.saving:
        break;
    }
  }
  return (approved: approved, failed: failed, cancelled: cancelled);
}

/// El tipo con el que se registra la acción en `porty_actions`.
PortyActionKind portyKindOf(ActionKind kind) => switch (kind) {
  ActionKind.buy => PortyActionKind.buy,
  ActionKind.sell => PortyActionKind.sell,
  ActionKind.delete => PortyActionKind.delete,
  ActionKind.alert => PortyActionKind.alert,
  ActionKind.watch => PortyActionKind.watch,
  ActionKind.manage => PortyActionKind.manage,
};

/// Lo que se confirma de [p] tal como la propuso Porty (sin ediciones de la
/// card). `null` si le falta un dato para poder guardarla (un precio que no
/// se pudo traer, el lote a borrar…): en la hoja va como "falta un dato".
ActionDraft? draftFromProposal(ActionProposal p) {
  ActionDraft make({double? shares, List<String> lotIds = const []}) =>
      ActionDraft(
        proposalId: p.id,
        kind: p.kind,
        ticker: p.ticker,
        shares: shares,
        price: p.price,
        date: p.date,
        lotIds: lotIds,
        alertCondition: p.alertCondition,
        alertTarget: p.alertTarget,
        alertRepeatDaily: p.alertRepeatDaily,
        watchNotify: p.watchNotify,
        manageOp: p.manageOp,
        targetId: p.targetId,
        targetLabel: p.targetLabel,
        params: p.params,
      );
  switch (p.kind) {
    case ActionKind.buy || ActionKind.sell:
      final price = p.price;
      if (price == null || price <= 0 || p.date == null) return null;
      if (p.priceSource == PriceSource.missing) return null;
      final shares =
          p.unit == AmountUnit.usd
              ? (p.amountUsd == null ? null : p.amountUsd! / price)
              : p.shares;
      return shares == null || shares <= 0 ? null : make(shares: shares);
    case ActionKind.delete:
      return p.lots.length == 1 ? make(lotIds: [p.lots.first.id]) : null;
    case ActionKind.alert:
      final target = p.alertTarget;
      return target == null || target <= 0 || p.alertCondition == null
          ? null
          : make();
    case ActionKind.watch:
      return make();
    case ActionKind.manage:
      return p.manageOp == null ? null : make();
  }
}

/// Esta acción no tiene inverso en v1 (ventas, borrados, bróker...): la
/// hoja lo avisa antes de aprobar.
bool neverUndoable(ActionProposal p) {
  if (p.kind == ActionKind.sell || p.kind == ActionKind.delete) return true;
  return switch (p.manageOp) {
    ManageOp.goalDelete ||
    ManageOp.memoryClear ||
    ManageOp.brokerSync ||
    ManageOp.brokerConnect ||
    ManageOp.brokerDisconnect ||
    ManageOp.scheduleCancel => true,
    ManageOp.settingsChange =>
      p.manageTarget.changes.containsKey(AppSettingKeys.language),
    _ => false,
  };
}
