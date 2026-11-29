import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:photo_manager/photo_manager.dart';
import 'air_icon.dart';
import 'media_picker.dart';
import 'scan_receiver.dart';
import 'package:airlink_core/airlink_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'controller.dart';
import 'airlink_picker.dart';
import 'app_services.dart';
import 'ads.dart';

const neon = Color(0xFFB2FF40),
    ink = Color(0xFF080B08),
    panel = Color(0xFF171C16),
    muted = Color(0xFFA4AF9D);
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    unawaited(
      AppServices.instance.recordError(
        details.exception,
        details.stack ?? StackTrace.current,
      ),
    );
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    unawaited(AppServices.instance.recordError(error, stack));
    return false;
  };
  runApp(const AirLinkApp());
}

class AirLinkApp extends StatefulWidget {
  const AirLinkApp({super.key, this.initialize = true});
  final bool initialize;
  @override
  State<AirLinkApp> createState() => _AirLinkAppState();
}

class _AirLinkAppState extends State<AirLinkApp> {
  final c = AirLinkController();
  @override
  void initState() {
    super.initState();
    if (widget.initialize) unawaited(c.initialize());
    if (widget.initialize) unawaited(AppServices.instance.initialize());
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([c, AppServices.instance, AdConsent.instance]),
    builder: (_, _) => MaterialApp(
      title: 'AirLink',
      debugShowCheckedModeBanner: false,
      locale: Locale(c.arabic ? 'ar' : 'en'),
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: ink,
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: neon,
          brightness: Brightness.dark,
          primary: neon,
          surface: panel,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            foregroundColor: ink,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: ink,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      home: AirLinkHome(controller: c),
    ),
  );
}

class AirLinkHome extends StatefulWidget {
  const AirLinkHome({super.key, required this.controller});
  final AirLinkController controller;
  @override
  State<AirLinkHome> createState() => _AirLinkHomeState();
}

class _AirLinkHomeState extends State<AirLinkHome> {
  int selectedPage = 0, remotePage = 0;
  AirLinkController get c => widget.controller;
  String tr(String en, String ar) => c.tr(en, ar);
  @override
  void initState() {
    super.initState();
    c.approvePair = approve;
  }

  Future<bool> approve(String ip) async {
    if (!mounted) return false;
    final answer = Completer<bool>();
    late BuildContext dialogContext;
    final timer = Timer(const Duration(seconds: 40), () {
      if (!answer.isCompleted) {
        answer.complete(false);
        if (dialogContext.mounted) Navigator.pop(dialogContext);
      }
    });
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          dialogContext = ctx;
          void finish(bool value) {
            if (!answer.isCompleted) answer.complete(value);
            Navigator.pop(ctx);
          }

          return AlertDialog(
            title: Text(tr('Allow this device?', 'السماح لهذا الجهاز؟')),
            content: Text(
              tr(
                'A device at $ip scanned your QR or entered your browser code. Allow this device?',
                'مسح جهاز بعنوان $ip رمزك أو أدخل رمز المتصفح. هل تسمح لهذا الجهاز؟',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => finish(false),
                child: Text(tr('Decline', 'رفض')),
              ),
              FilledButton(
                onPressed: () => finish(true),
                child: Text(tr('Allow', 'سماح')),
              ),
            ],
          );
        },
      ).then((_) {
        if (!answer.isCompleted) answer.complete(false);
      }),
    );
    final result = await answer.future;
    timer.cancel();
    return result;
  }

  Future<void> connect([String? discovered]) async {
    if (c.busy) return;
    if (!ScanReceiverPage.supported) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Camera scanning is available on Android, iPhone and Mac. This device can display a receiver QR.',
              'مسح الكاميرا متاح على أندرويد وآيفون وماك. هذا الجهاز يستطيع عرض رمز الاستقبال.',
            ),
          ),
        ),
      );
      return;
    }
    final payload = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => ScanReceiverPage(arabic: c.arabic)),
    );
    if (payload == null || !mounted) return;
    try {
      await c.connectQr(payload);
      if (c.selected.isNotEmpty) await c.transfer();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(c.describeError(e))));
      }
    }
  }

  Future<void> chooseMedia(RequestType type, FileType fileType) async {
    if (!MediaPickerPage.supported ||
        (Platform.isIOS && type == RequestType.audio)) {
      await c.pick(type: fileType);
      return;
    }
    final assets = await Navigator.push<List<AssetEntity>>(
      context,
      MaterialPageRoute(
        builder: (_) => MediaPickerPage(arabic: c.arabic, type: type),
      ),
    );
    if (assets == null || assets.isEmpty || !mounted) return;
    final files = <(File, String)>[];
    int unavailable = 0;
    c.busy = true;
    c.status(tr('Preparing selected media…', 'جارٍ تجهيز الوسائط المحددة…'));
    try {
      for (final asset in assets) {
        if (!mounted) return;
        if (Platform.isIOS && !await asset.isLocallyAvailable()) {
          unavailable++;
          continue;
        }
        final file = await asset.originFile;
        if (file == null) {
          unavailable++;
          continue;
        }
        files.add((file, asset.title ?? file.uri.pathSegments.last));
      }
      c.busy = false;
      await c.addMediaFiles(files);
      unawaited(
        AppServices.instance.event('media_selected', {
          'file_count': files.length,
          'source': type == RequestType.image
              ? 'photos'
              : type == RequestType.video
              ? 'videos'
              : 'music',
        }),
      );
      if (mounted) setState(() => selectedPage = 0);
      if (unavailable > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                '$unavailable files are not available locally and were skipped.',
                'تم تخطي $unavailable ملفات غير متاحة محليًا.',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      c.status(c.describeError(e));
    } finally {
      c.busy = false;
      c.notifyListeners();
    }
  }

  String size(num bytes) => bytes >= 1073741824
      ? '${(bytes / 1073741824).toStringAsFixed(1)} GB'
      : bytes >= 1048576
      ? '${(bytes / 1048576).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(1)} KB';
  Widget card(Widget child, {bool green = false}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: green ? neon : panel,
      borderRadius: BorderRadius.circular(26),
      border: Border.all(color: green ? neon : const Color(0xFF30382B)),
    ),
    child: child,
  );
  Widget heading(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 36,
          height: 1.15,
          letterSpacing: -1.2,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 14),
      Text(subtitle, style: const TextStyle(color: muted, height: 1.65)),
      const SizedBox(height: 28),
    ],
  );
  Widget badge(IconData icon, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      AirIcon(icon, color: neon, size: 15),
      const SizedBox(width: 8),
      Flexible(
        child: Text(label, style: const TextStyle(fontSize: 12, color: neon)),
      ),
    ],
  );
  Widget fileRow(FileOffer f, Widget trailing) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: neon.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: const AirIcon(Icons.insert_drive_file_outlined, color: neon),
    ),
    title: Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(size(f.size)),
    trailing: trailing,
  );
  Widget pager(int total, int page, ValueChanged<int> onChanged) {
    if (total <= 50) return const SizedBox.shrink();
    return Row(
      children: [
        IconButton(
          tooltip: tr('Previous files', 'الملفات السابقة'),
          onPressed: page > 0 ? () => onChanged(page - 1) : null,
          icon: const AirIcon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            '${page * 50 + 1}–${((page + 1) * 50).clamp(0, total)} / $total',
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          tooltip: tr('Next files', 'الملفات التالية'),
          onPressed: (page + 1) * 50 < total ? () => onChanged(page + 1) : null,
          icon: const AirIcon(Icons.chevron_right),
        ),
      ],
    );
  }

  Widget action(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
    bool green,
  ) => Semantics(
    button: true,
    child: InkWell(
      onTap: c.busy || c.starting || !c.ready ? null : onTap,
      borderRadius: BorderRadius.circular(26),
      child: card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AirIcon(icon, color: green ? ink : neon, size: 38),
            const SizedBox(height: 30),
            Text(
              title,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: green ? ink : Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: TextStyle(color: green ? const Color(0xFF35451D) : muted),
            ),
          ],
        ),
        green: green,
      ),
    ),
  );
  Future<void> chooseFiles() async {
    final files = await Navigator.of(context).push<List<PickerFile>>(
      MaterialPageRoute(builder: (_) => AirLinkPicker(arabic: c.arabic)),
    );
    if (files != null && files.isNotEmpty && mounted) {
      await c.pick(pathsOverride: files.map((f) => (f.path, f.name)).toList());
    }
  }

  Widget home() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      badge(
        Icons.wifi_rounded,
        tr('LOCAL. PRIVATE. FREE.', 'محلي. خاص. مجاني.'),
      ),
      const SizedBox(height: 22),
      heading(
        tr('Your files.\nReady for takeoff.', 'ملفاتك.\nجاهزة للانطلاق.'),
        tr(
          'From your phone to anywhere nearby.\nNo internet. Just AirLink.',
          'من هاتفك إلى أي جهاز قريب.\nدون إنترنت. فقط AirLink.',
        ),
      ),
      LayoutBuilder(
        builder: (_, constraints) {
          final send = action(
            Icons.north_east_rounded,
            tr('Send files', 'إرسال الملفات'),
            tr('Choose. Connect. Send.', 'اختر. اتصل. أرسل.'),
            () => c.go(1),
            true,
          );
          final receive = action(
            Icons.south_west_rounded,
            tr('Receive files', 'استقبال الملفات'),
            tr('Let your files come to you.', 'دع ملفاتك تصل إليك.'),
            () {
              c.go(2);
              unawaited(c.host());
            },
            false,
          );
          return constraints.maxWidth > 600
              ? Row(
                  children: [
                    Expanded(child: send),
                    const SizedBox(width: 20),
                    Expanded(child: receive),
                  ],
                )
              : Column(children: [send, const SizedBox(height: 16), receive]);
        },
      ),
      const SizedBox(height: 26),
      card(
        Row(
          children: [
            const AirIcon(Icons.shield_outlined, color: neon),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                tr(
                  'Encrypted on your network.\nNo cloud. No subscriptions.',
                  'مشفّر عبر شبكتك.\nدون سحابة أو اشتراكات.',
                ),
                style: const TextStyle(height: 1.6),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 28),
      Row(
        children: [
          Expanded(
            child: Text(
              tr('Nearby devices', 'الأجهزة القريبة'),
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            tooltip: tr('Discover', 'اكتشاف'),
            onPressed: c.starting
                ? null
                : () async {
                    await c.host();
                    await c.discover();
                  },
            icon: const AirIcon(Icons.refresh),
          ),
        ],
      ),
      if (c.peers.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Text(
            tr(
              'Connect to the same Wi-Fi, then refresh.\nThe sender scans the receiver QR.',
              'اتصل بنفس شبكة Wi-Fi ثم حدّث.\nالمرسِل يمسح رمز المستقبِل.',
            ),
            style: const TextStyle(color: muted, height: 1.6),
          ),
        ),
      ...c.peers.map((s) {
        final address = s.addresses?.firstOrNull?.address ?? s.host ?? '';
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const AirIcon(Icons.devices, color: neon),
          title: Text(s.name ?? 'AirLink'),
          subtitle: Text('$address:${s.port}'),
          trailing: const AirIcon(Icons.chevron_right),
          onTap: c.busy ? null : () => connect('$address:${s.port}'),
        );
      }),
      OutlinedButton.icon(
        onPressed: c.busy ? null : () => connect(),
        icon: const AirIcon(Icons.qr_code_scanner),
        label: Text(tr('Scan receiver QR', 'مسح رمز المستقبِل')),
      ),
    ],
  );
  Widget send() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      heading(
        tr('Ready to send.', 'جاهز للإرسال.'),
        tr(
          'Choose photos, videos, music or files. Then scan the receiver QR.',
          'اختر الصور أو الفيديو أو الأغاني أو الملفات، ثم امسح رمز المستقبِل.',
        ),
      ),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          FilledButton.icon(
            onPressed: c.busy || !c.ready
                ? null
                : () => chooseMedia(RequestType.image, FileType.image),
            icon: const AirIcon(Icons.photo_library_outlined),
            label: Text(tr('Photos', 'الصور')),
          ),
          OutlinedButton.icon(
            onPressed: c.busy || !c.ready
                ? null
                : () => chooseMedia(RequestType.video, FileType.video),
            icon: const AirIcon(Icons.videocam_outlined),
            label: Text(tr('Videos', 'الفيديو')),
          ),
          OutlinedButton.icon(
            onPressed: c.busy || !c.ready
                ? null
                : () => chooseMedia(RequestType.audio, FileType.audio),
            icon: const AirIcon(Icons.music_note_outlined),
            label: Text(tr('Music', 'الأغاني')),
          ),
          OutlinedButton.icon(
            onPressed: c.busy || !c.ready ? null : () => chooseFiles(),
            icon: const AirIcon(Icons.insert_drive_file_outlined),
            label: Text(tr('Files', 'الملفات')),
          ),
          OutlinedButton.icon(
            onPressed: c.busy || !c.ready ? null : () => c.pick(folder: true),
            icon: const AirIcon(Icons.create_new_folder_outlined),
            label: Text(tr('Add folder', 'إضافة مجلد')),
          ),
        ],
      ),
      const SizedBox(height: 22),
      if (c.selected.isEmpty)
        card(
          Text(
            tr(
              'Your selected files appear here.',
              'ستظهر ملفاتك المختارة هنا.',
            ),
          ),
        ),
      if (c.selected.isNotEmpty)
        Row(
          children: [
            Expanded(
              child: Text(
                tr(
                  '${c.selected.length} selected files',
                  '${c.selected.length} ملفات محددة',
                ),
              ),
            ),
            TextButton(
              onPressed: c.busy
                  ? null
                  : () {
                      for (final f in c.selected) {
                        c.server?.shared.remove(f.offer.id);
                      }
                      c.selected.clear();
                      c.notifyListeners();
                    },
              child: Text(tr('Clear selection', 'إلغاء التحديد')),
            ),
          ],
        ),
      ...c.selected
          .skip(selectedPage * 50)
          .take(50)
          .map(
            (f) => fileRow(
              f.offer,
              IconButton(
                tooltip: tr('Remove', 'إزالة'),
                onPressed: c.busy
                    ? null
                    : () {
                        c.selected.remove(f);
                        c.server?.shared.remove(f.offer.id);
                        c.notifyListeners();
                      },
                icon: const AirIcon(Icons.close),
              ),
            ),
          ),
      pager(
        c.selected.length,
        selectedPage,
        (page) => setState(() => selectedPage = page),
      ),
      const SizedBox(height: 22),
      FilledButton.icon(
        onPressed: c.busy || c.selected.isEmpty
            ? null
            : c.client == null
            ? () => connect()
            : () => c.transfer(),
        icon: const AirIcon(Icons.qr_code_scanner),
        label: Text(
          c.client == null
              ? tr('Scan receiver QR & send', 'مسح رمز المستقبِل والإرسال')
              : tr(
                  'Send / resume to ${c.peerName}',
                  'إرسال / استكمال إلى ${c.peerName}',
                ),
        ),
      ),
      if (c.client != null)
        TextButton(
          onPressed: c.busy ? null : () => connect(),
          child: Text(tr('Scan another receiver', 'مسح رمز مستقبِل آخر')),
        ),
    ],
  );
  Widget receive() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      heading(
        tr('Ready to receive.', 'جاهز للاستقبال.'),
        tr(
          'The sender selects files, then scans this QR. Keep both devices on the same Wi-Fi or hotspot.',
          'المرسِل يحدد الملفات ثم يمسح هذا الرمز. وصّل الجهازين بنفس شبكة Wi-Fi أو نقطة الاتصال.',
        ),
      ),
      if (c.server == null)
        FilledButton.icon(
          onPressed: c.starting || !c.ready ? null : c.host,
          icon: const AirIcon(Icons.wifi),
          label: Text(tr('Start receiving', 'بدء الاستقبال')),
        )
      else
        card(
          Column(
            children: [
              badge(Icons.lock_outline, tr('TLS ENCRYPTED', 'اتصال مشفّر')),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: QrImageView(
                  data: c.pairingQr,
                  size: 230,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                tr('The sender scans this code', 'المرسِل يمسح هذا الرمز'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              TextButton(
                onPressed: c.refreshQr,
                child: Text(
                  tr(
                    'Refresh QR · valid for 10 minutes',
                    'تجديد الرمز · صالح لمدة ١٠ دقائق',
                  ),
                ),
              ),
              Text(
                tr(
                  'Approve the sender here when prompted. Keep AirLink open during the transfer.',
                  'وافق على المرسِل هنا عند ظهور الطلب، وأبقِ AirLink مفتوحًا أثناء النقل.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted, fontSize: 13, height: 1.6),
              ),
            ],
          ),
        ),
      if (c.server != null)
        ExpansionTile(
          title: Text(tr('Browser compatibility', 'التوافق مع المتصفح')),
          trailing: const AirIcon(Icons.arrow_drop_down),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    tr(
                      'For devices without AirLink only. Open the address in a browser, compare the certificate fingerprint, enter this browser code and approve here.',
                      'للأجهزة التي لا يوجد عليها AirLink فقط. افتح العنوان في المتصفح وقارن بصمة الشهادة، ثم أدخل رمز المتصفح ووافق هنا.',
                    ),
                  ),
                  const SizedBox(height: 14),
                  SelectableText(c.link, textAlign: TextAlign.center),
                  Text(
                    c.server!.code,
                    style: const TextStyle(
                      fontSize: 28,
                      color: neon,
                      letterSpacing: 5,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: c.link)),
                    icon: const AirIcon(Icons.copy),
                    label: Text(
                      tr('Copy browser address', 'نسخ عنوان المتصفح'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
    ],
  );
  Widget incomingView(IncomingTransfer incoming) {
    final status = incoming.status;
    final receiving = status == IncomingBatchStatus.receiving;
    final paused = status == IncomingBatchStatus.paused;
    final complete = status == IncomingBatchStatus.complete;
    final fresh =
        DateTime.now().difference(incoming.updatedAt) <=
        const Duration(seconds: 5);
    final speed = fresh && receiving ? incoming.bytesPerSecond : 0.0;
    final remaining = incoming.remaining;
    final verifying = incoming.files.any(
      (f) => f.status == IncomingFileStatus.verifying,
    );
    final hasFailure = incoming.files.any(
      (f) => f.status == IncomingFileStatus.failed,
    );
    String stateLabel = paused
        ? tr('Paused', 'متوقف مؤقتًا')
        : status == IncomingBatchStatus.cancelled
        ? tr('Cancelled', 'ملغى')
        : complete
        ? tr('Verified', 'تم التحقق')
        : verifying
        ? tr('Verifying…', 'جارٍ التحقق…')
        : hasFailure
        ? tr('Retry required', 'يلزم إعادة المحاولة')
        : fresh
        ? tr('Receiving', 'جارٍ الاستقبال')
        : tr('Waiting for sender', 'بانتظار المرسل');
    final eta = remaining == null
        ? '—'
        : '${remaining.inMinutes.toString().padLeft(2, '0')}:${(remaining.inSeconds % 60).toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const AirIcon(Icons.south_west_rounded, color: neon, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('Receiving files', 'استقبال الملفات'),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(stateLabel, style: const TextStyle(color: neon)),
          ],
        ),
        const SizedBox(height: 18),
        card(
          Row(
            children: [
              const AirIcon(Icons.devices, color: neon, size: 34),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      incoming.sender,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      incoming.address == incoming.sender
                          ? tr('Local network', 'الشبكة المحلية')
                          : incoming.address,
                      style: const TextStyle(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                incoming.knownQueue
                    ? tr('OVERALL PROGRESS', 'التقدم الإجمالي')
                    : tr('RECEIVED SO FAR', 'المستلم حتى الآن'),
                style: const TextStyle(
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 20,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (incoming.knownQueue)
                    Text(
                      '${(incoming.fraction * 100).round()}%',
                      style: const TextStyle(
                        color: neon,
                        fontSize: 44,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  Text(
                    incoming.knownQueue
                        ? '${size(incoming.done)} / ${size(incoming.total)}'
                        : size(incoming.done),
                    style: const TextStyle(fontSize: 18),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (incoming.knownQueue)
                LinearProgressIndicator(
                  value: incoming.fraction,
                  minHeight: 10,
                  borderRadius: BorderRadius.circular(8),
                ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 28,
                runSpacing: 14,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${size(speed)}/s',
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        tr('Transfer speed', 'سرعة النقل'),
                        style: const TextStyle(color: muted),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eta,
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        tr('Time remaining', 'الوقت المتبقي'),
                        style: const TextStyle(color: muted),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (receiving || paused)
                    FilledButton.icon(
                      onPressed: paused ? c.resumeIncoming : c.pauseIncoming,
                      icon: AirIcon(paused ? Icons.play_arrow : Icons.pause),
                      label: Text(
                        paused
                            ? tr('Resume', 'استئناف')
                            : tr('Pause', 'إيقاف مؤقت'),
                      ),
                    ),
                  if (receiving || paused)
                    OutlinedButton.icon(
                      icon: const AirIcon(Icons.close),
                      label: Text(tr('Cancel', 'إلغاء')),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(
                              tr('Cancel reception?', 'إلغاء الاستقبال؟'),
                            ),
                            content: Text(
                              tr(
                                'The sender will be disconnected. Verified files and saved chunks will remain.',
                                'سيتم قطع اتصال المرسل. ستبقى الملفات الموثقة والأجزاء المحفوظة.',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(
                                  tr('Keep receiving', 'متابعة الاستقبال'),
                                ),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: Text(
                                  tr('Cancel transfer', 'إلغاء النقل'),
                                ),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true && mounted) c.cancelIncoming();
                      },
                    ),
                  if (!receiving && !paused)
                    OutlinedButton(
                      onPressed: c.dismissIncoming,
                      child: Text(tr('Done', 'تم')),
                    ),
                ],
              ),
              if (paused)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    tr(
                      'Current chunks may finish. Resume to continue; older senders may need to retry.',
                      'قد تكتمل الأجزاء الجارية. استأنف للمتابعة؛ قد يحتاج المرسل القديم لإعادة المحاولة.',
                    ),
                    style: const TextStyle(color: muted),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Incoming files', 'الملفات الواردة'),
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              incoming.knownQueue
                  ? '${incoming.completed}/${incoming.files.length}'
                  : '${incoming.completed} ${tr('verified', 'تم التحقق')}',
              style: const TextStyle(color: muted),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final item in incoming.files) ...[
          card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const AirIcon(
                      Icons.insert_drive_file_outlined,
                      color: neon,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.offer.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (item.status == IncomingFileStatus.complete)
                      const AirIcon(Icons.verified, color: neon)
                    else
                      Text(switch (item.status) {
                        IncomingFileStatus.waiting => tr(
                          'Waiting',
                          'بالانتظار',
                        ),
                        IncomingFileStatus.verifying => tr(
                          'Verifying',
                          'التحقق',
                        ),
                        IncomingFileStatus.failed => tr('Failed', 'فشل'),
                        _ => '${(item.fraction * 100).round()}%',
                      }, style: const TextStyle(color: neon)),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  item.status == IncomingFileStatus.complete
                      ? '${size(item.offer.size)} · ${tr('SHA-256 verified', 'تم التحقق بـ SHA-256')}'
                      : '${size(item.done)} / ${size(item.offer.size)}',
                  style: const TextStyle(color: muted),
                ),
                if (item.status == IncomingFileStatus.receiving ||
                    item.status == IncomingFileStatus.verifying) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: item.status == IncomingFileStatus.verifying
                        ? null
                        : item.fraction,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget activity() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!c.busy && c.incoming != null)
        incomingView(c.incoming!)
      else
        heading(
          tr('In motion.', 'ملفاتك في الطريق.'),
          tr(
            'Real speed. Verified files. Resume when you reconnect.',
            'سرعة فعلية. ملفات موثّقة. استئناف عند إعادة الاتصال.',
          ),
        ),
      if (c.busy || c.incoming == null)
        if (c.progress case final progress?)
          card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  progress.name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 22),
                LinearProgressIndicator(
                  value: progress.fraction,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(height: 16),
                Text(
                  '${(progress.fraction * 100).toStringAsFixed(0)}% · ${size(progress.done)} / ${size(progress.total)}',
                ),
                const SizedBox(height: 8),
                Text(
                  '${size(progress.bytesPerSecond)}/s · ${progress.remaining?.inSeconds ?? '—'} ${tr('s left', 'ثانية متبقية')} · ${progress.workers} ${tr('connections', 'اتصالات')}',
                  style: const TextStyle(color: neon),
                ),
                const SizedBox(height: 18),
                if (c.busy)
                  OutlinedButton.icon(
                    onPressed: c.pause,
                    icon: const AirIcon(Icons.pause),
                    label: Text(tr('Pause', 'إيقاف مؤقت')),
                  )
                else
                  Text(
                    tr(
                      'Send or download the same file again to resume.',
                      'أرسل أو نزّل نفس الملف مجددًا للاستئناف.',
                    ),
                  ),
              ],
            ),
          ),
      const SizedBox(height: 28),
      Text(
        tr('Transfer history', 'سجل النقل'),
        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 16),
      if (c.history.isEmpty)
        Text(
          tr(
            'A fresh start. Completed transfers appear here.',
            'بداية جديدة. ستظهر عمليات النقل المكتملة هنا.',
          ),
          style: const TextStyle(color: muted),
        ),
      ...c.history.map(
        (h) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: AirIcon(
            h['direction'] == 'sent' ? Icons.north_east : Icons.south_west,
            color: neon,
          ),
          title: Text('${h['name']}'),
          subtitle: Text(
            '${h['time']}\n${h['path']}',
            style: const TextStyle(fontSize: 12),
          ),
          isThreeLine: true,
          trailing: const AirIcon(Icons.verified_outlined, size: 18),
        ),
      ),
    ],
  );
  Widget serviceSettings() {
    final service = AppServices.instance;
    Future<void> update(Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Could not update this preference. Check notification permission and try again.',
                  'تعذّر تغيير هذا الخيار. تحقق من صلاحية الإشعارات وحاول مجددًا.',
                ),
              ),
            ),
          );
        }
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Diagnostics & updates', 'الإحصائيات والتحديثات'),
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              service.ready
                  ? tr('Optional services ready', 'الخدمات الاختيارية جاهزة')
                  : tr(
                      'Cloud services unavailable. Local transfers still work.',
                      'الخدمات السحابية غير متاحة. نقل الملفات المحلي يعمل.',
                    ),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                tr(
                  'Usage statistics & error reports',
                  'إحصائيات الاستخدام وتقارير الأعطال',
                ),
              ),
              subtitle: Text(
                tr(
                  'Optional. File names, contents, device addresses and pairing credentials are not sent.',
                  'اختياري. لا نرسل أسماء الملفات أو محتواها أو عناوين الأجهزة أو بيانات الاقتران.',
                ),
              ),
              value: service.diagnostics,
              onChanged: !service.ready || service.changing
                  ? null
                  : (value) => update(() => service.setDiagnostics(value)),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Update notifications', 'إشعارات التحديثات')),
              subtitle: Text(
                tr(
                  'Notify me when a new version is available. Requires internet and Google Play services; never installs automatically.',
                  'أعلمني عند توفر إصدار جديد. يحتاج إنترنت وخدمات Google Play؛ لا يثبت تحديثات تلقائيًا.',
                ),
              ),
              value: service.updates,
              onChanged: !service.ready || service.changing
                  ? null
                  : (value) => update(() => service.setUpdates(value)),
            ),
            if (service.updates && !service.notificationsAllowed)
              Text(
                tr(
                  'Notifications are blocked in your device settings.',
                  'الإشعارات محظورة من إعدادات الجهاز.',
                ),
              ),
            if (AdConsent.instance.privacyRequired)
              TextButton(
                onPressed: () => update(AdConsent.instance.showPrivacy),
                child: Text(
                  tr('Ad privacy choices', 'خيارات خصوصية الإعلانات'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget settings() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (AppServices.instance.supported) serviceSettings(),
      heading(
        tr('Simply yours.', 'ببساطة، لك.'),
        tr(
          'Secure and fast, without switches to figure out.',
          'آمن وسريع، دون إعدادات معقدة.',
        ),
      ),
      card(
        Column(
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const AirIcon(Icons.language, color: neon),
              title: Text(tr('Language', 'اللغة')),
              trailing: TextButton(
                onPressed: () {
                  unawaited(c.toggleLanguage());
                },
                child: Text(c.arabic ? 'English' : 'العربية'),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const AirIcon(Icons.folder_outlined, color: neon),
              title: Text(tr('Received files', 'الملفات المستلمة')),
              subtitle: SelectableText(c.store?.root.path ?? '…'),
              trailing: IconButton(
                tooltip: tr('Copy path', 'نسخ المسار'),
                onPressed: () => Clipboard.setData(
                  ClipboardData(text: c.store?.root.path ?? ''),
                ),
                icon: const AirIcon(Icons.copy, size: 18),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const AirIcon(Icons.shield_outlined, color: neon),
              title: Text(tr('Security', 'الأمان')),
              subtitle: Text(
                tr(
                  'TLS + pinned certificate · pairing approval · SHA-256',
                  'TLS مع تثبيت الشهادة · موافقة الاقتران · SHA-256',
                ),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const AirIcon(Icons.speed, color: neon),
              title: Text(tr('Automatic tuning', 'الضبط التلقائي')),
              subtitle: Text(
                tr(
                  '1–4 connections · 2 MiB chunks · persistent resume',
                  '1–4 اتصالات · أجزاء 2 ميغابايت · حفظ الاستئناف',
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 22),
      Text(
        tr(
          'AirLink 1.2.1\nNo VIP. No accounts. Files transfer locally. Ads and optional diagnostics/updates use internet.\nKeep both apps open. Background operation depends on your OS. Verification temporarily needs twice the file size. The current receive allowance is 20 GiB for unfinished transfers.',
          'AirLink 1.2.1\nدون VIP أو حسابات. نقل الملفات محلي؛ الإعلانات والإحصائيات والتحديثات الاختيارية تستخدم الإنترنت.\nأبقِ التطبيقين مفتوحين. العمل في الخلفية يعتمد على النظام. يتطلب التحقق مؤقتًا ضعف حجم الملف. الحد الحالي للحجوزات غير المكتملة هو 20 غيغابايت.',
        ),
        style: const TextStyle(color: muted, height: 1.8),
      ),
      const SizedBox(height: 20),
      OutlinedButton(
        onPressed: c.busy ? null : c.disconnect,
        child: Text(tr('Disconnect all devices', 'قطع اتصال جميع الأجهزة')),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final labels = [
      tr('Home', 'الرئيسية'),
      tr('Send', 'إرسال'),
      tr('Receive', 'استقبال'),
      tr('Activity', 'النشاط'),
      tr('Settings', 'الإعدادات'),
    ];
    const icons = [
      Icons.home_outlined,
      Icons.north_east_rounded,
      Icons.south_west_rounded,
      Icons.history_rounded,
      Icons.tune_rounded,
    ];
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 40 : 22,
                vertical: 18,
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: neon,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/airlink-icon.png',
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'AirLink',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -.8,
                      ),
                    ),
                  ),
                  if (c.server != null && wide)
                    badge(Icons.circle, tr('Ready', 'جاهز')),
                  Tooltip(
                    message: 'العربية / English',
                    child: TextButton.icon(
                      onPressed: () => unawaited(c.toggleLanguage()),
                      icon: const AirIcon(Icons.language, size: 18),
                      label: Text(c.arabic ? 'English' : 'العربية'),
                    ),
                  ),
                ],
              ),
            ),
            if (c.busy || c.starting)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wide)
                    NavigationRail(
                      backgroundColor: ink,
                      selectedIndex: c.tab,
                      onDestinationSelected: c.go,
                      labelType: NavigationRailLabelType.all,
                      indicatorColor: neon.withValues(alpha: .15),
                      destinations: List.generate(
                        5,
                        (i) => NavigationRailDestination(
                          icon: AirIcon(icons[i]),
                          selectedIcon: AirIcon(icons[i], color: neon),
                          label: Text(labels[i]),
                        ),
                      ),
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 42 : 22,
                        22,
                        wide ? 60 : 22,
                        30,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1000),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              [
                                home,
                                send,
                                receive,
                                activity,
                                settings,
                              ][c.tab](),
                              if (c.tab == 0 && !c.busy && !c.starting)
                                const HomeBanner(),
                              if (c.message.isNotEmpty) ...[
                                const SizedBox(height: 24),
                                Semantics(
                                  liveRegion: true,
                                  child: card(
                                    Text(
                                      c.message,
                                      style: const TextStyle(
                                        color: neon,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              if (!c.ready) ...[
                                const SizedBox(height: 18),
                                TextButton(
                                  onPressed: c.initialize,
                                  child: Text(
                                    tr(
                                      'Initialize / retry',
                                      'تهيئة / إعادة المحاولة',
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              height: 72,
              backgroundColor: panel,
              selectedIndex: c.tab,
              onDestinationSelected: c.go,
              indicatorColor: neon.withValues(alpha: .15),
              destinations: List.generate(
                5,
                (i) => NavigationDestination(
                  icon: AirIcon(icons[i], size: 22),
                  selectedIcon: AirIcon(icons[i], color: neon, size: 22),
                  label: labels[i],
                ),
              ),
            ),
    );
  }
}
