import 'package:airlink/app_services.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  bool diagnostics = false;
  setUp(() {
    calls.clear();
    diagnostics = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppServices.channel, (call) async {
          calls.add(call);
          if (call.method == 'setDiagnostics') {
            diagnostics = (call.arguments as Map)['enabled'] == true;
          }
          if (call.method == 'getState' ||
              call.method == 'setDiagnostics' ||
              call.method == 'setUpdates') {
            return {
              'ready': true,
              'diagnostics': diagnostics,
              'updates': false,
              'notificationsAllowed': false,
              'project': 'test-project',
            };
          }
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppServices.channel, null),
  );
  test(
    'diagnostics require opt-in and allowlisted fields never include file data',
    () async {
      final service = AppServices(android: true);
      await service.initialize();
      await service.event('transfer_started', {'file_count': 1});
      expect(calls.where((c) => c.method == 'logEvent'), isEmpty);
      await service.setDiagnostics(true);
      await service.event('transfer_started', {
        'file_count': 2,
        'direction': 'upload',
        'filename': 'private.jpg',
        'screen_name': '/private/path',
        'secret': 'pairing-secret',
      });
      final args = calls.last.arguments as Map;
      expect(args['parameters'], {'file_count': 2, 'direction': 'upload'});
      final before = calls.length;
      await service.event('arbitrary_name', {'file_count': 2});
      expect(calls.length, before);
      await service.recordError(
        FileSystemExceptionForTest(),
        StackTrace.fromString(
          '#0 App.transfer (package:airlink/controller.dart:5:1)',
        ),
      );
      expect(
        (calls.last.arguments as Map)['kind'],
        'FileSystemExceptionForTest',
      );
      expect(calls.last.arguments.toString(), isNot(contains('private-photo')));
      service.dispose();
    },
  );
  test(
    'unsupported platforms make no calls; optional initialization failure is contained',
    () async {
      final desktop = AppServices(android: false);
      await desktop.initialize();
      expect(calls, isEmpty);
      desktop.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            AppServices.channel,
            (_) async => throw PlatformException(code: 'UNAVAILABLE'),
          );
      final android = AppServices(android: true);
      await android.initialize();
      expect(android.ready, isFalse);
      android.dispose();
    },
  );
}

class FileSystemExceptionForTest implements Exception {
  @override
  String toString() => 'Could not read /private-photo/personal.jpg';
}
