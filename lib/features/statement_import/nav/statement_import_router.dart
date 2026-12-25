import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/statement_import/domain/statement_import_result.dart';
import 'package:portfolio_assistant/features/statement_import/view/statement_import_screen.dart';

/// Ruta de nivel superior (fuera del shell de tabs): se llega desde la Home
/// vacía y desde Ajustes, y "atrás" vuelve a donde estaba el usuario.
class StatementImportRouter {
  static const routeName = 'StatementImport';
  static const path = '/import';

  /// `?write=1`: abre directo en "Escribilo" (contarle a Porty qué tiene).
  static const writeParam = 'write';

  /// `extra: {source: 'chat'}`: se abrió desde el chat y al cerrar devuelve
  /// un [StatementImportResult] (O4).
  static const sourceKey = 'source';

  /// API para el chat: abre la importación con el aviso O7 y devuelve el
  /// resultado resumido (`null` = cerró sin importar). Nada más vuelve.
  static Future<StatementImportResult?> openFromChat(BuildContext context) =>
      context.pushNamed<StatementImportResult>(
        routeName,
        extra: const {sourceKey: 'chat'},
      );

  static GoRoute getRoute() => GoRoute(
    name: routeName,
    path: path,
    pageBuilder:
        (context, state) => MaterialPage<void>(
          key: state.pageKey,
          name: routeName,
          child: StatementImportScreen(
            startWriting: state.uri.queryParameters[writeParam] == '1',
            source: StatementImportSource.parse(
              state.extra is Map ? (state.extra as Map)[sourceKey] : null,
            ),
          ),
        ),
  );
}
