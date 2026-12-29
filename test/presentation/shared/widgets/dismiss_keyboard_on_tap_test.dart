import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/dismiss_keyboard_on_tap.dart';

/// Tocar afuera de un campo baja el teclado (el numérico de iOS no tiene
/// tecla para cerrarlo); tocar un botón, el mismo campo o scrollear, no.
void main() {
  late FocusNode focus;
  var pressed = 0;

  Future<void> pump(WidgetTester tester) async {
    focus = FocusNode();
    addTearDown(focus.dispose);
    pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => DismissKeyboardOnTap(child: child!),
        home: Scaffold(
          body: ListView(
            children: [
              TextField(
                key: const Key('field'),
                focusNode: focus,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 300, child: Text('fondo')),
              FilledButton(
                onPressed: () => pressed++,
                child: const Text('Agregar'),
              ),
              const SizedBox(height: 1200),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('tocar afuera del campo baja el teclado', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.tap(find.text('fondo'));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('tocar el mismo campo no lo baja', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('un botón sigue funcionando con el teclado arriba', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    await tester.tap(find.text('Agregar'));
    await tester.pump();
    expect(pressed, 1);
  });

  testWidgets('scrollear no baja el teclado', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    await tester.drag(find.text('fondo'), const Offset(0, -40));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  });

  group('HideKeyboardOnPop', () {
    late GlobalKey<NavigatorState> nav;

    Future<List<String>> pumpNav(WidgetTester tester, Widget home) async {
      nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [HideKeyboardOnPop()],
          builder: (context, child) => DismissKeyboardOnTap(child: child!),
          home: Scaffold(body: home),
        ),
      );
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.textInput,
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.textInput,
          null,
        ),
      );
      return calls;
    }

    // Sin campos de por medio: así todo `hide` que se ve lo pidió el
    // observer (con un campo, Flutter también manda el suyo).
    testWidgets('volver de una pantalla pide bajar el teclado, y otra vez '
        'cuando terminó de irse', (tester) async {
      final calls = await pumpNav(tester, const Text('home'));
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('form')),
      );
      await tester.pumpAndSettle();
      expect(calls, isEmpty);

      nav.currentState!.pop();
      await tester.pump();
      expect(calls, ['TextInput.hide']);
      await tester.pumpAndSettle();
      expect(calls, ['TextInput.hide', 'TextInput.hide']);
    });

    testWidgets('con un campo enfocado en la pantalla que se va, el teclado '
        'se baja', (tester) async {
      final calls = await pumpNav(tester, const Text('home'));
      final focus = FocusNode();
      addTearDown(focus.dispose);
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: TextField(focusNode: focus)),
        ),
      );
      await tester.pumpAndSettle();
      focus.requestFocus();
      await tester.pumpAndSettle();
      calls.clear();

      nav.currentState!.pop();
      await tester.pump();
      expect(focus.hasFocus, isFalse);
      await tester.pumpAndSettle();
      expect(calls.last, 'TextInput.hide');
    });

    testWidgets('cerrar un diálogo no pide bajarlo', (tester) async {
      final calls = await pumpNav(tester, const Text('home'));
      showDialog<void>(
        context: nav.currentContext!,
        builder: (_) => const Text('fecha'),
      );
      await tester.pumpAndSettle();
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
    });

    testWidgets('si la pantalla a la que se vuelve recupera su campo, el '
        'teclado queda', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final calls = await pumpNav(tester, TextField(focusNode: focus));
      focus.requestFocus();
      await tester.pumpAndSettle();
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('otra')),
      );
      await tester.pumpAndSettle();
      calls.clear();
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      expect(calls, isNot(contains('TextInput.hide')));
    });

    testWidgets('con el teclado arriba y ningún campo, un toque lo baja', (
      tester,
    ) async {
      final calls = await pumpNav(tester, const Text('home'));
      await tester.tap(find.text('home'));
      expect(calls, isEmpty);

      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.tap(find.text('home'));
      expect(calls, ['TextInput.hide']);
    });
  });
}
