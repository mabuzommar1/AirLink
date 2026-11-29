# Android Firebase and AdMob in AirLink 1.2

Firebase Android app `app.airlink.airlink` is configured in project `wameed-87bd4`. The supplied client configuration is in `android/app/google-services.json`, with the unrelated Wameed client entry removed. This is a Firebase client configuration, not an Admin SDK service-account key.

Firebase uses the official Android Analytics, Crashlytics and Messaging SDKs through the existing Kotlin/Flutter platform bridge. Gradle uses Google Services 4.6.0, Crashlytics 3.0.8 and Firebase BoM 35.2.0. This avoids adding a Firebase desktop C++ runtime to the offline desktop application. The Dart UI and transfer engine remain Flutter/Dart.

## User choices

Under Settings → Diagnostics & updates, the user can enable:

- Usage statistics and error reports. This is off until enabled. Events include screen names, transfer direction, file counts and coarse size buckets. No filenames, file content, peer IP addresses, pairing secrets or raw filesystem error messages are analytics fields. Dart errors are reported as non-fatal error types with stack frames; the native Android SDK handles native Java/Kotlin crash reporting. Native Flutter engine C/C++ crash symbolication is not configured.
- Update notifications. This requests notification permission on Android 13+ and subscribes to `airlink_updates`. FCM persists topic operations while offline. Internet and Google Play services are required for delivery. Turning it off unsubscribes and deletes the FCM token. It does not install APK updates automatically.

Do not equate Analytics usage counts with APK downloads. Firebase Analytics in the console must be enabled for this project, and a real event / crash must be received before dashboard reporting can be considered verified.

## Sending an update announcement

1. Install the new Android app, open Settings, and enable Update notifications.
2. In this Firebase project's Messaging console, compose a notification and target topic `airlink_updates`.
3. Send a test announcement and check foreground and background delivery on a connected Android device. This code change does not send an announcement to existing users.

Notification taps open AirLink. No remote message can trigger automatic APK installation or execute a remote download.

## Ads

- Android AdMob App ID: `ca-app-pub-7281323779944158~1986449090`
- Android banner unit: `ca-app-pub-7281323779944158/4860024441`
- A responsive banner is shown only on Home, separated from the navigation controls. No full-screen ads interrupt transfers.
- UMP consent information is refreshed before requests, required forms are displayed on Home, and `canRequestAds()` gates initialization. When required, ad privacy choices remain accessible from Settings. Publish the applicable Privacy & messaging message in the AdMob console for this App ID.
- No ad or Firebase failure prevents local transfers. An offline/unfilled banner is hidden and retries with a bounded delay while Home is mounted.
- Debug builds use Google's test banner. CI release APKs also use test ads. For a release-mode test: `flutter build apk --release --dart-define=AIRLINK_TEST_ADS=true`. An ordinary `flutter build apk --release` uses the supplied real banner ID. Test devices must use test ads; never click your own production ads.

Firebase/AdMob are configured only for Android. No Apple Firebase config or iOS AdMob IDs were supplied. iOS/macOS/Windows/Linux file transfer source remains independent of these Android services.

## Verification limits

Automated tests check diagnostics opt-in, allowed event fields, no raw error-message upload, disabled services on desktop, safe handling of service failures, and consent/offline ad initialization gates. They do not prove that a production ad has filled, that an Analytics event has arrived, that a native crash report has arrived, or that an FCM message has been delivered. Those need an actual device and the service dashboards.
