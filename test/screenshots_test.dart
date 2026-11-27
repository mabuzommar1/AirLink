import 'dart:io';
import 'dart:ui' as ui;
import 'package:airlink/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('export rendered phone and desktop screens', (tester) async {
    final output = Platform.environment['AIRLINK_SCREENSHOT_DIR'];
    if (output == null) return;
    await tester.runAsync(() async {
      final font = File(r'C:\Windows\Fonts\segoeui.ttf');
      if (await font.exists()) {
        final loader = FontLoader('Roboto')
          ..addFont(
            Future.value(ByteData.sublistView(await font.readAsBytes())),
          );
        await loader.load();
      }
      final icons = File(
        'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
      );
      if (await icons.exists()) {
        final loader = FontLoader('MaterialIcons')
          ..addFont(
            Future.value(ByteData.sublistView(await icons.readAsBytes())),
          );
        await loader.load();
      }
    });
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    Future<void> capture(String name) async {
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '$output/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      RepaintBoundary(key: key, child: const AirLinkApp(initialize: false)),
    );
    await capture('AirLink-phone-en');
    await tester.tap(find.byTooltip('العربية / English'));
    await capture('AirLink-phone-ar');
    tester.view.physicalSize = const Size(1280, 900);
    await capture('AirLink-desktop-ar');
    expect(tester.takeException(), isNull);
  });
}
