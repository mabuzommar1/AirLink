# AirLink

Flutter/Dart local file transfer application with a black/neon-green interface, paper-plane mark, English by default, and an explicit **العربية** button at the top. Arabic switches the entire layout to RTL. A language explicitly chosen by the user is remembered. No accounts, subscriptions, VIP tier, analytics, cloud relay, or internet dependency at runtime.

## Use

1. Open AirLink on devices connected to the same Wi-Fi or a hotspot. Keep the apps open.
2. Tap Send files to open the in-app AirLink picker. Browse categories, search, select several files, and tap Next. On Android, grant media permissions; use Import files only when a document is not visible. Android lists readable single-APK launcher apps, not split APKs. On other platforms the same picker displays accessible local files and supports explicit system imports. Nearby AirLink devices appear automatically where the OS supports mDNS. Tap a device, compare its certificate fingerprint with the receiver screen, enter its six-digit code, and approve the request on the receiver. Alternatively, paste its full pinned HTTPS link.
3. Send files, or refresh the peer's file list and download. Selected files are also available through this device's HTTPS browser link.
4. For a computer with no app installed, open the QR/link in a browser. Compare the self-signed certificate's SHA-256 fingerprint with the host before continuing. Enter the code, then approve on the host. The page supports file/folder uploads and browser downloads.
5. After a long interruption or restart, select/send/download the same file again. Saved valid chunks are reused. Short connection failures retry automatically. This version does not silently restart a queue after the OS kills the app.

Received files are saved under **AirLink Received** in the application's documents directory. The Settings screen shows the exact path. On iOS the documents directory is exposed to Files through file sharing.

## Receiving progress

When another AirLink sends files, the receiver opens Activity with the incoming queue. It displays committed bytes, a verified/receiving/waiting state for each file, current transfer speed and estimated remaining time. Updated native senders announce queues in groups of up to 50; older clients and browser uploads show only files already announced, so no guessed overall percentage is displayed. Only verified files are marked completed. Receiver pause rejects new requests while in-flight chunks may finish; updated native senders wait and retry automatically, whereas older senders/browser may need to retry after Resume. Cancel revokes the sender's session, retains already verified files and saved chunks, and requires re-pairing to resume. A native receiver accepts one active incoming queue at a time.

## Implementation

- TLS native server; native clients pin the exact certificate SHA-256. Discovery is untrusted: the public identity probe sends no code/token and requires an explicit visual fingerprint comparison before pairing. Pasting/scanning a full host link supplies the out-of-band pin directly.
- Cryptographically random six-digit pairing codes expire after 10 minutes; host approval expires after 40 seconds; 5 attempts per source/minute; at most 16 authenticated 12-hour sessions. Disconnect revokes sessions.
- 2 MiB atomic disk chunks, persisted manifests, bounded streaming, retry/backoff, adaptive 1–4 connections, range downloads, SHA-256 validation before publication, same-content deduplication, serialized collision-safe finalization, and folder-relative paths with traversal/reserved-name checks.
- Hashing/key generation run in Dart isolates. Browser hashing runs in a worker with incremental SHA-256; it never reads a whole file into memory. UI updates are limited to periodic progress/chunk events. File lists use pages of 50 entries.
- Disk free-space preflight on Android/iOS/Windows/Linux where the plugin supplies it; macOS relies on the receive allowance and actual I/O errors. The default temporary receive allowance is 20 GiB, including a second copy during final verification (approximately 10 GiB maximum unfinished payload). Change the `TransferStore` quota in the controller to adjust this deployment limit. It is unrelated to payment.
- Browser sessions remain in memory. Browser download URLs use 30-second, one-use tickets rather than session credentials. The gateway is same-origin only, has no external assets, and does not enable permissive CORS.

## Build and verify

Developed using Flutter 3.47.9 / Dart 3.13.7. Commit/use `pubspec.lock` for repeatability. Dependencies were selected from their current published APIs; no universal speed claim is made.

```sh
flutter pub get
flutter analyze
flutter test
cd packages/airlink_core
dart pub get
dart test
dart run bin/benchmark.dart benchmark.json
cd ../..
node tool/gateway_hash_test.cjs
flutter build windows --release
flutter build apk --release
```

Windows builds need Visual Studio C++ tools. If Windows has no symbolic-link privilege, after dependency resolution run `tool/windows_junctions.ps1` and rerun `flutter pub get`. It creates junctions only inside generated plugin directories. It does not change Windows settings.

The default Android release signing currently uses the local debug key for test distribution. Supply a private release keystore before Play publishing; no signing key is included in the source package. iOS/macOS need an Apple development machine and signing identity. Linux needs the Flutter Linux toolchain and desktop plugin prerequisites.

The browser implementation is **assets/gateway.html**, served by a running native host. It is not a separately hosted Flutter Web app. The generated `web/` launcher scaffold is not a supported build target for this native `dart:io` application.

## Compatibility and remaining validation

Configured targets: Android 7/API 24+, iOS 15+, macOS 12+, Windows 10+ (mDNS plugin requires 1903+), and Linux source. These are source/toolchain requirements, not evidence that every device has been tested.

- Windows release was built and its actual Arabic UI/startup inspected. Automated Flutter phone/desktop/RTL/large-text checks, core protocol tests and browser hash-worker vectors are included. See the delivered verification report for exact results/artifacts.
- No Android/iOS/macOS/Linux hardware transfer matrix or Wi-Fi throughput/battery/FPS test is claimed. Apple builds cannot be produced on Windows. Android build availability is reported separately.
- Native mDNS is implemented through `nsd` for Android/iOS/macOS/Windows. Linux uses manual pinned links; browsers cannot browse mDNS directly. Guest Wi-Fi/client isolation, VPN interfaces and firewalls can prevent discovery or transfer. The receiver lists alternative IPv4 addresses. IPv6-only LAN hosting is not implemented in the Flutter UI.
- The QR is displayed for an external camera to open the browser gateway; an in-app camera scanner is not included.
- Folder sending requires the picker to expose readable filesystem paths. Some Android document-tree/content providers cannot do this; choose multiple individual files instead. Empty directories, symbolic links, split-APK extraction and unrestricted iOS filesystem access are not supported. Android media selected inside AirLink may be staged in private cache, requiring additional space; clear the application cache only after transfers have finished.
- Background services/OS background transfer integrations are not implemented. Outgoing native transfers request a wake lock, but both apps should stay in the foreground; the OS can suspend receiving. No Wi-Fi Direct/hotspot creation is automated.
- Browser uploads are chunked/resumable/verified. Browser downloads use the browser download manager; AirLink-side whole-file verification, parallel range resume and folder hierarchy preservation for browser downloads require the native app.
- Original conversation images and previous Java sources were not returned by the conversation tool or located in the searched project/download folders. This implementation follows the supplied black/neon-green/paper-plane direction. Pixel-exact matching to the original attachments is unverified; the supplied icon is a reconstruction.
- An HTTPS-inspecting antivirus initially replaced local TLS certificates on the development PC. Production pinning correctly refused them. An explicitly opted-in test-only proxy harness exists in `packages/airlink_core/test/support.dart`; it is not used by the application. Later strict tests passed without that opt-in. Never disable certificate checks in production to work around interception.

## العربية

اللغة الافتراضية هي الإنجليزية للجميع، وزر **العربية** ظاهر أعلى الشاشة. عند اختيار العربية يتغير اتجاه الواجهة إلى اليمين لليسار ويصبح الزر **English**. يُحفظ اختيار المستخدم فقط، ولا تُختار العربية تلقائيًا بناءً على لغة الجهاز.

شغّل الجهازين على نفس الشبكة، اختر الملفات، تحقق من بصمة الجهاز ورمز الاقتران، ثم وافق على الطلب في جهاز الاستقبال. يمكن فتح رابط الاستقبال على المتصفح دون تثبيت برنامج إضافي. بعد الانقطاع أعد إرسال نفس الملفات لاستكمال الأجزاء المحفوظة. أبقِ التطبيقين مفتوحين أثناء النقل. لا توجد VIP أو اشتراكات.

صور الواجهات المرفقة ناتجة عن رسم واجهات Flutter المبرمجة؛ ليست صورًا ملتقطة من هواتف فعلية. اقرأ تقرير التحقق لمعرفة النسخ التي بُنيت فعلًا والقيود المتبقية.
