import 'package:airlink/ads.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class FakeConsent implements ConsentInformation {
  FakeConsent({this.fail = false, this.allowed = false});
  final bool fail, allowed;
  @override
  void requestConsentInfoUpdate(
    ConsentRequestParameters p,
    OnConsentInfoUpdateSuccessListener success,
    OnConsentInfoUpdateFailureListener failure,
  ) {
    if (fail) {
      failure(FormError(errorCode: 1, message: 'offline'));
    } else {
      success();
    }
  }

  @override
  Future<bool> canRequestAds() async => allowed;
  @override
  Future<PrivacyOptionsRequirementStatus>
  getPrivacyOptionsRequirementStatus() async =>
      PrivacyOptionsRequirementStatus.required;
  @override
  Future<ConsentStatus> getConsentStatus() async => ConsentStatus.required;
  @override
  Future<bool> isConsentFormAvailable() async => true;
  @override
  Future<void> reset() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final original = ConsentInformation.instance;
  final nativeCalls = <MethodCall>[];
  const channel = MethodChannel('plugins.flutter.io/google_mobile_ads');
  setUp(() {
    nativeCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          nativeCalls.add(call);
          return null;
        });
  });
  tearDown(() {
    ConsentInformation.instance = original;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  test('offline consent with no grant never initializes ads', () async {
    ConsentInformation.instance = FakeConsent(fail: true);
    final consent = AdConsent(android: true);
    expect(await consent.prepare(() => true), isFalse);
    expect(consent.ready, isFalse);
    expect(consent.privacyRequired, isTrue);
    expect(nativeCalls, isEmpty);
    consent.dispose();
  });
  test('leaving home defers consent forms and ad initialization', () async {
    ConsentInformation.instance = FakeConsent(allowed: true);
    final consent = AdConsent(android: true);
    expect(await consent.prepare(() => false), isFalse);
    expect(nativeCalls, isEmpty);
    consent.dispose();
  });
}
