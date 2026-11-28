import 'dart:math';
import 'package:airlink/media_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.fluttercandies/photo_manager');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = (call.arguments as Map?) ?? {};
          switch (call.method) {
            case 'requestPermissionExtend':
              return PermissionState.authorized.index;
            case 'getAssetPathList':
              return {
                'data': [
                  {
                    'id': 'camera',
                    'name': 'Camera',
                    'isAll': false,
                    'assetCount': 215,
                  },
                  {
                    'id': 'screenshots',
                    'name': 'Screenshots',
                    'isAll': false,
                    'assetCount': 1,
                  },
                ],
              };
            case 'getAssetCountFromPath':
              return args['id'] == 'camera' ? 215 : 1;
            case 'getAssetListPaged':
              final count = args['id'] == 'camera' ? 215 : 1;
              final start = (args['page'] as int) * (args['size'] as int);
              return {
                'data': [
                  for (
                    int i = start;
                    i < min(start + (args['size'] as int), count);
                    i++
                  )
                    {
                      'id': '${args['id']}-$i',
                      'title': 'Photo $i.jpg',
                      'type': 1,
                      'width': 100,
                      'height': 100,
                    },
                ],
              };
            case 'getThumb':
              return null;
            case 'getSystemVersion':
            case 'systemVersion':
              return '16';
            default:
              return null;
          }
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
  testWidgets(
    'select all includes unloaded pages and deselects only current album',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaPickerPage(arabic: false, type: RequestType.image),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Photo 0.jpg'), findsOneWidget);
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('Add 215 selected'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Screenshots').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('Add 216 selected'), findsOneWidget);
      await tester.tap(find.text('Deselect all'));
      await tester.pumpAndSettle();
      expect(find.text('Add 215 selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
