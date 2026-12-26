// En iPad el contenido va en una columna centrada y la interfaz, algo más
// grande; en un teléfono no cambia nada. Ver ContentColumn y WideScreenZoom.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/opaque_page_transitions.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/wide_screen_zoom.dart';

const _phone = Size(402, 874);
const _pad11 = Size(834, 1194);
const _pad13 = Size(1032, 1376);
const _pad13Landscape = Size(1376, 1032);

void main() {
  late MediaQueryData seen;
  var taps = 0;
  final page = GlobalKey();
  final button = GlobalKey();

  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 25);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => WideScreenZoom(child: child!),
        home: ContentColumn(
          // Anidada, como una pestaña adentro del shell.
          child: ContentColumn(
            child: _Page(
              key: page,
              buttonKey: button,
              onMedia: (m) => seen = m,
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    );
  }

  /// Lo que ocupa la pantalla dibujada, en puntos del dispositivo.
  Rect drawn(WidgetTester tester) {
    final box = page.currentContext!.findRenderObject()! as RenderBox;
    return Rect.fromPoints(
      box.localToGlobal(Offset.zero),
      box.localToGlobal(box.size.bottomRight(Offset.zero)),
    );
  }

  testWidgets('teléfono: igual que siempre', (tester) async {
    await pump(tester, _phone);
    expect(drawn(tester), Offset.zero & _phone);
    expect(seen.size, _phone);
    expect(seen.padding.top, 25);
    expect(seen.devicePixelRatio, 1);
  });

  for (final (name, size, zoom) in [
    ('iPad 11"', _pad11, 834 / AppDimens.zoomFromWidth),
    ('iPad 13"', _pad13, AppDimens.maxZoom),
    ('iPad 13" apaisado', _pad13Landscape, AppDimens.maxZoom),
  ]) {
    testWidgets('$name: columna centrada, de arriba a abajo', (tester) async {
      await pump(tester, size);
      final rect = drawn(tester);
      expect(rect.width, moreOrLessEquals(AppDimens.contentMaxWidth * zoom));
      expect(rect.center.dx, moreOrLessEquals(size.width / 2));
      expect(rect.top, moreOrLessEquals(0));
      expect(rect.bottom, moreOrLessEquals(size.height, epsilon: 0.01));
      expect(seen.size.width, AppDimens.contentMaxWidth);
      expect(seen.padding.top, moreOrLessEquals(25 / zoom));

      final before = taps;
      await tester.tap(find.byKey(button));
      expect(taps, before + 1);
    });
  }

  testWidgets('cambiar el tamaño de la ventana no remonta la pantalla', (
    tester,
  ) async {
    await pump(tester, _pad13);
    final state = page.currentState;
    await tester.enterText(find.byType(TextField), 'NVDA');
    await pump(tester, _phone);
    expect(page.currentState, same(state));
    expect(find.text('NVDA'), findsOneWidget);
  });
}

class _Page extends StatefulWidget {
  const _Page({
    super.key,
    required this.buttonKey,
    required this.onMedia,
    required this.onTap,
  });

  final Key buttonKey;
  final ValueChanged<MediaQueryData> onMedia;
  final VoidCallback onTap;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  Widget build(BuildContext context) {
    widget.onMedia(MediaQuery.of(context));
    return Scaffold(
      body: Column(
        children: [
          const TextField(),
          const Spacer(),
          Align(
            alignment: Alignment.bottomRight,
            child: TextButton(
              key: widget.buttonKey,
              onPressed: widget.onTap,
              child: const Text('ok'),
            ),
          ),
        ],
      ),
    );
  }
}
