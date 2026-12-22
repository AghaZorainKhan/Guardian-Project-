import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:guardian/main.dart';
import 'widget_test.dart' show MemoryStore;

void main() {
  testWidgets('Capture demo screens', (tester) async {
    final fonts = Platform.environment['GUARDIAN_FONTS']!;
    for (final entry in {
      'Roboto': 'Roboto-Regular.ttf',
      'MaterialIcons': 'MaterialIcons-Regular.otf',
    }.entries) {
      final f = FontLoader(entry.key)
        ..addFont(
          Future.value(
            File('$fonts/${entry.value}').readAsBytesSync().buffer.asByteData(),
          ),
        );
      await tester.runAsync(() => f.load());
    }
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: Guardian(MemoryStore(), {
          'people': [
            {'name': 'Demo contact', 'phone': '0000000000', 'selected': true},
          ],
        }, {}),
      ),
    );
    for (final page in ['Home', 'Journey', 'Circle', 'Dark', 'Welcome']) {
      if (page == 'Dark') {
        await tester.tap(find.text('Home'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Change theme'));
      } else if (page == 'Welcome') {
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: Guardian(
              MemoryStore(),
              {},
              {},
              key: UniqueKey(),
              preferences: {},
            ),
          ),
        );
      } else {
        await tester.tap(find.text(page));
      }
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('docs/$page.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        img.dispose();
      });
    }
    await tester.pumpWidget(const SizedBox());
  });
}
