import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Firebase uses the Android SDK through this narrow bridge. File content,
/// names, peer addresses, pairing credentials and raw error messages are never
/// analytics parameters. Other platforms keep their offline implementation.
class AppServices extends ChangeNotifier {
  AppServices({bool? android}) : supported = android ?? Platform.isAndroid;
  static final instance = AppServices();
  static const channel = MethodChannel('app.airlink.airlink/services');
  final bool supported;
  bool ready = false, diagnostics = false, updates = false;
  bool notificationsAllowed = false, changing = false;
  String project = '';

  Future<void> initialize() async {
    if (!supported) return;
    try {
      _apply(
        await channel
            .invokeMapMethod<String, dynamic>('getState')
            .timeout(const Duration(seconds: 3)),
      );
    } catch (_) {
      /* An optional cloud service must not prevent offline transfers. */
    }
  }

  void _apply(Map<String, dynamic>? value) {
    if (value == null) return;
    ready = value['ready'] == true;
    diagnostics = value['diagnostics'] == true;
    updates = value['updates'] == true;
    notificationsAllowed = value['notificationsAllowed'] == true;
    project = value['project'] as String? ?? '';
    notifyListeners();
  }

  Future<void> setDiagnostics(bool value) => _change('setDiagnostics', value);
  Future<void> setUpdates(bool value) => _change('setUpdates', value);
  Future<void> _change(String method, bool value) async {
    if (!supported || changing) return;
    changing = true;
    notifyListeners();
    try {
      _apply(
        await channel.invokeMapMethod<String, dynamic>(method, {
          'enabled': value,
        }),
      );
    } finally {
      changing = false;
      notifyListeners();
    }
  }

  static String sizeBucket(int bytes) => bytes < 10 * 1024 * 1024
      ? 'small'
      : bytes < 1024 * 1024 * 1024
      ? 'medium'
      : 'large';
  Future<void> event(
    String name, [
    Map<String, Object> parameters = const {},
  ]) async {
    if (!supported || !ready || !diagnostics) return;
    // Deliberate allowlist on both sides of the channel. No free-form values.
    const events = {
      'screen_view',
      'transfer_started',
      'transfer_completed',
      'transfer_paused',
      'pairing_completed',
      'media_selected',
    };
    const keys = {
      'screen_name',
      'direction',
      'file_count',
      'byte_bucket',
      'language',
      'source',
    };
    const values = {
      'home',
      'send',
      'receive',
      'activity',
      'settings',
      'upload',
      'download',
      'en',
      'ar',
      'photos',
      'videos',
      'music',
      'files',
      'small',
      'medium',
      'large',
    };
    if (!events.contains(name)) return;
    final safe = <String, Object>{};
    for (final entry in parameters.entries) {
      if (keys.contains(entry.key) &&
          (entry.value is int || values.contains(entry.value))) {
        safe[entry.key] = entry.value;
      }
    }
    try {
      await channel.invokeMethod<void>('logEvent', {
        'name': name,
        'parameters': safe,
      });
    } catch (_) {
      /* Telemetry never changes a transfer's result. */
    }
  }

  Future<void> recordError(Object error, StackTrace stack) async {
    if (!supported || !ready || !diagnostics) return;
    // Error.toString() may contain a user's file path. Send the type only.
    final frames = stack
        .toString()
        .split('\n')
        .where((l) => l.trimLeft().startsWith('#'))
        .take(35)
        .join('\n');
    try {
      await channel.invokeMethod<void>('recordError', {
        'kind': error.runtimeType.toString(),
        'stack': frames,
      });
    } catch (_) {}
  }
}
