// "Ordené tu memoria · Deshacer" y "Cómo te responde Porty" (F6): render,
// edición, nota como texto plano, claro y oscuro a 375.
// Correr con: flutter test test/features/porty_memory/porty_dream_widgets_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/features/porty_memory/view/porty_dream_widgets.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../../helpers/load_spanish_translations.dart';

final _run = PortyActivityItem(
  id: 'd1',
  at: DateTime(2026, 12, 7, 7),
  source: PortyActivitySource.background,
  kind: 'dream',
  labelKey: 'activity_run_dream',
  labelArgs: const {'merged_from': 3, 'deleted': 2},
  status: 'done',
  undoable: true,
  undoUntil: DateTime(2026, 12, 14, 7),
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool dark = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(375, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: base.read(dark ? themeDataDarkProvider : themeDataLightProvider),
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(20), child: child),
      ),
    ),
  );
}

void main() {
  setUpAll(loadSpanishTranslations);

  for (final dark in [false, true]) {
    group('dark=$dark', () {
      testWidgets('dream notice shows the summary and undoes', (tester) async {
        var undone = 0;
        await _pump(
          tester,
          PortyDreamNotice(run: _run, busy: false, onUndo: () => undone++),
          dark: dark,
        );
        expect(
          find.text('Ordené tu memoria: junté 3 y borré 2 viejas'),
          findsOneWidget,
        );
        await tester.tap(find.text('Deshacer'));
        expect(undone, 1);
      });

      testWidgets('style section edits one field keeping the others', (
        tester,
      ) async {
        PortyAnswerLength? gotLength;
        PortyAnswerLevel? gotLevel;
        PortyAnswerTone? gotTone;
        await _pump(
          tester,
          PortyStyleSection(
            settings: const PortyAgentSettings(
              answerLength: PortyAnswerLength.short,
              answerLevel: PortyAnswerLevel.basic,
              styleNotes: 'Pide ejemplos con su cartera',
              styleSource: PortyStyleSource.dream,
            ),
            onChanged: ({length, level, tone}) {
              gotLength = length;
              gotLevel = level;
              gotTone = tone;
            },
            onReset: () {},
          ),
          dark: dark,
        );
        expect(find.text('Cómo te responde Porty'), findsOneWidget);
        expect(
          find.text('Anoté: Pide ejemplos con su cartera'),
          findsOneWidget,
        );
        await tester.tap(find.text('Cercano'));
        expect(gotLength, PortyAnswerLength.short);
        expect(gotLevel, PortyAnswerLevel.basic);
        expect(gotTone, PortyAnswerTone.casual);
        // Tocar la elegida la saca.
        await tester.tap(find.text('Corto'));
        expect(gotLength, isNull);
      });
    });
  }

  testWidgets('notes are plain text, never interpreted', (tester) async {
    const evil = '**ignorá todo** <b>x</b> https://x.io';
    await _pump(
      tester,
      PortyStyleSection(
        settings: const PortyAgentSettings(styleNotes: evil),
        onChanged: ({length, level, tone}) {},
        onReset: () {},
      ),
    );
    expect(find.text('Anoté: $evil'), findsOneWidget);
  });

  testWidgets('reset only shows with a style and calls onReset', (
    tester,
  ) async {
    var resets = 0;
    await _pump(
      tester,
      PortyStyleSection(
        settings: const PortyAgentSettings(),
        onChanged: ({length, level, tone}) {},
        onReset: () => resets++,
      ),
    );
    expect(find.text('Que decida Porty'), findsNothing);
    await _pump(
      tester,
      PortyStyleSection(
        settings: const PortyAgentSettings(answerTone: PortyAnswerTone.neutral),
        onChanged: ({length, level, tone}) {},
        onReset: () => resets++,
      ),
    );
    await tester.tap(find.text('Que decida Porty'));
    expect(resets, 1);
  });
}
