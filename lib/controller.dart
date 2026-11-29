import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:airlink_core/airlink_core.dart';
import 'package:disk_space_2/disk_space_2.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nsd/nsd.dart' as nsd;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'app_services.dart';

class AirLinkController extends ChangeNotifier {
  AirLinkServer? server;
  AirLinkClient? client;
  TransferStore? store;
  nsd.Discovery? discovery;
  nsd.Registration? registration;
  final selected = <SharedFile>[];
  final history = <Map<String, dynamic>>[];
  List<FileOffer> remoteFiles = [];
  List<String> addresses = [];
  File? _historyFile;
  File? _settingsFile;
  TransferProgress? progress;
  IncomingTransfer? incoming;
  Timer? _incomingRefresh;

  bool busy = false, starting = false, ready = false, arabic = false;
  int tab = 0;
  String _message = '', peerName = '';
  final Map<String, (String, String)> _translations = {};
  String get message {
    final pair = _translations[_message];
    return pair == null ? _message : (arabic ? pair.$2 : pair.$1);
  }

  set message(String value) => _message = value;
  bool _disposed = false;
  Future<bool> Function(String) approvePair = (_) async => false;
  String tr(String en, String ar) {
    if (_translations.length > 2000) _translations.clear();
    _translations[en] = (en, ar);
    _translations[ar] = (en, ar);
    return arabic ? ar : en;
  }

  Future<void> toggleLanguage() async {
    arabic = !arabic;
    notifyListeners();
    try {
      await _settingsFile?.writeAsString(
        jsonEncode({'language': arabic ? 'ar' : 'en'}),
      );
    } catch (_) {}
  }

  String describeError(Object error) {
    debugPrint('AirLink: $error');
    final text = error.toString().toLowerCase();
    if (error is TransferCancelled) {
      return tr(
        'Paused. Send or download the same file to resume.',
        'متوقف مؤقتًا. أرسل أو نزّل نفس الملف للاستئناف.',
      );
    }
    if (error is HandshakeException || text.contains('certificate')) {
      return tr(
        'The receiver certificate does not match the QR. Refresh the QR on the receiver and scan again.',
        'شهادة المستقبِل لا تطابق الرمز. جدّد رمز QR على المستقبِل وامسحه مجددًا.',
      );
    }
    if (text.contains('expired code') || text.contains('incorrect')) {
      return tr(
        'The receiver QR or browser code expired. Refresh the QR on the receiver.',
        'رمز المستقبِل أو رمز المتصفح غير صالح أو منتهي. جدّد رمز QR على المستقبِل.',
      );
    }
    if (text.contains('declined')) {
      return tr(
        'Pairing was declined on the other device.',
        'تم رفض الاقتران على الجهاز الآخر.',
      );
    }
    if (text.contains('storage') ||
        text.contains('free space') ||
        error is FileSystemException) {
      return tr(
        'Storage is unavailable or insufficient. Free space and retry.',
        'التخزين غير متاح أو المساحة غير كافية. أفرغ مساحة ثم أعد المحاولة.',
      );
    }
    if (text.contains('sha-256')) {
      return tr(
        'File verification failed. Retry to resend the damaged parts.',
        'فشل التحقق من الملف. أعد المحاولة لإرسال الأجزاء التالفة.',
      );
    }
    if (text.contains('folder') || text.contains('10,000')) {
      return tr(
        'This folder cannot be read here. Choose smaller folders or individual files.',
        'يتعذر قراءة هذا المجلد هنا. اختر مجلدات أصغر أو ملفات منفردة.',
      );
    }
    if (error is FormatException) {
      return tr(
        'Check the full HTTPS link and the selected file names.',
        'تحقق من رابط HTTPS الكامل وأسماء الملفات المختارة.',
      );
    }
    if (error is SocketException ||
        error is TimeoutException ||
        error is HttpException) {
      return tr(
        'Connection interrupted. Keep both devices on the same network and retry to resume.',
        'انقطع الاتصال. أبقِ الجهازين على نفس الشبكة وأعد المحاولة للاستئناف.',
      );
    }
    return tr(
      'The operation could not finish. Check the connection and storage, then retry.',
      'تعذر إكمال العملية. تحقق من الاتصال والتخزين ثم أعد المحاولة.',
    );
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  void status(String s) {
    message = s;
    notifyListeners();
  }

  void go(int value) {
    if (value == 2 &&
        server != null &&
        DateTime.now().isAfter(server!.codeExpires)) {
      server!.rotateCode();
    }
    tab = value;
    const screens = ['home', 'send', 'receive', 'activity', 'settings'];
    if (value >= 0 && value < screens.length) {
      unawaited(
        AppServices.instance.event('screen_view', {
          'screen_name': screens[value],
          'language': arabic ? 'ar' : 'en',
        }),
      );
    }
    notifyListeners();
    if (value == 2 && server != null) {
      unawaited(refreshQr(rotate: false));
    }
  }

  String get link => server == null || addresses.isEmpty
      ? ''
      : 'https://${addresses.first}:${server!.port}/#${server!.identity.fingerprint}';
  String get pairingQr => server == null
      ? ''
      : PairingQr(
          addresses: addresses.where(PairingQr.isLocalAddress).toList(),
          port: server!.port,
          fingerprint: server!.identity.fingerprint,
          secret: server!.qrSecret,
          expires: server!.codeExpires,
        ).encode();

  Future<void> refreshQr({bool rotate = true}) async {
    final receiver = server;
    if (receiver == null) return;
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      addresses = interfaces
          .expand((i) => i.addresses)
          .where((a) => !a.isLoopback && PairingQr.isLocalAddress(a.address))
          .map((a) => a.address)
          .toSet()
          .toList();
      if (!identical(receiver, server)) return;
      if (addresses.isEmpty) {
        addresses = ['127.0.0.1'];
      }
      if (rotate || DateTime.now().isAfter(receiver.codeExpires)) {
        receiver.rotateCode();
      }
      notifyListeners();
    } catch (e) {
      status(describeError(e));
    }
  }

  Future<void> connectQr(String payload) async {
    final qr = PairingQr.parse(payload, checkExpiry: false);
    Object? failure;
    for (final address in qr.addresses) {
      try {
        await connect(qr.peer(address).full, '', qrToken: qr.secret);
        return;
      } on SocketException catch (e) {
        failure = e;
      } on TimeoutException catch (e) {
        failure = e;
      }
    }
    throw failure ?? const SocketException('Receiver is unreachable');
  }

  Future<void> addMediaFiles(List<(File, String)> files) async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      await host();
      if (server == null) return;
      for (final (file, name) in files) {
        status(tr('Preparing $name…', 'جارٍ تجهيز $name…'));
        final item = await server!.share(file, relativeName: name);
        selected.removeWhere((f) => f.offer.id == item.offer.id);
        selected.add(item);
      }
      tab = 1;
      status(
        tr(
          '${selected.length} files ready to send.',
          '${selected.length} ملفات جاهزة للإرسال.',
        ),
      );
    } catch (e) {
      status(describeError(e));
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  List<nsd.Service> get peers =>
      discovery?.services
          .where(
            (s) =>
                s.port != server?.port ||
                !(s.addresses?.any((a) => addresses.contains(a.address)) ??
                    false),
          )
          .toList() ??
      [];
  Future<void> initialize() async {
    try {
      final support = await getApplicationSupportDirectory();
      _settingsFile = File(p.join(support.path, 'settings.json'));
      try {
        final settings = jsonDecode(await _settingsFile!.readAsString()) as Map;
        arabic = settings['language'] == 'ar';
      } catch (_) {
        arabic = false;
      }
      final documents = await getApplicationDocumentsDirectory();
      final root = Directory(p.join(documents.path, 'AirLink Received'));
      store = TransferStore(
        root,
        freeSpace: () async {
          if (Platform.isMacOS) return null;
          try {
            final mb = await DiskSpace.getFreeDiskSpaceForPath(root.path);
            return mb == null ? null : (mb * 1048576).floor();
          } catch (_) {
            return null;
          }
        },
      );
      await store!.initialize();
      _historyFile = File(p.join(support.path, 'history.json'));
      try {
        history.addAll(
          (jsonDecode(await _historyFile!.readAsString()) as List)
              .cast<Map<String, dynamic>>(),
        );
      } catch (_) {}
      ready = true;
      notifyListeners();
      await host();
    } catch (e) {
      status(describeError(e));
    }
  }

  Future<void> host() async {
    if (server != null || starting || !ready) return;
    starting = true;
    status(tr('Preparing secure connection…', 'جارٍ تجهيز الاتصال الآمن…'));
    try {
      final support = await getApplicationSupportDirectory();
      final identity = await Identity.load(
        Directory(p.join(support.path, 'identity')),
      );
      final next = AirLinkServer(
        identity: identity,
        store: store!,
        name: Platform.localHostname,
        browserPage: await rootBundle.loadString('assets/gateway.html'),
        approvePair: (ip) => approvePair(ip),
        onReceived: (file) {
          status(
            tr(
              'Received and SHA-256 verified.',
              'تم الاستقبال والتحقق بواسطة SHA-256.',
            ),
          );
          unawaited(record(file.uri.pathSegments.last, 'received', file.path));
        },
        onIncoming: (value) {
          final previous = incoming;
          incoming = value;
          if (!busy &&
              (previous == null ||
                  (previous.status == IncomingBatchStatus.complete ||
                          previous.status == IncomingBatchStatus.cancelled) &&
                      value.status == IncomingBatchStatus.receiving)) {
            tab = 3;
          }
          if (value.status == IncomingBatchStatus.receiving) {
            _incomingRefresh ??= Timer.periodic(
              const Duration(milliseconds: 250),
              (_) {
                if (incoming == null ||
                    incoming!.status != IncomingBatchStatus.receiving) {
                  _incomingRefresh?.cancel();
                  _incomingRefresh = null;
                } else {
                  notifyListeners();
                }
              },
            );
          } else {
            _incomingRefresh?.cancel();
            _incomingRefresh = null;
          }
          if (previous == null ||
              previous.status != value.status ||
              previous.completed != value.completed ||
              previous.files.length != value.files.length) {
            notifyListeners();
          }
        },
      );
      try {
        await next.start();
      } on SocketException {
        await next.start(port: 0);
      }
      server = next;
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      addresses = interfaces
          .expand((i) => i.addresses)
          .where((a) => !a.isLoopback && PairingQr.isLocalAddress(a.address))
          .map((a) => a.address)
          .toList();
      if (addresses.isEmpty) addresses = ['127.0.0.1'];
      status(
        tr(
          'Ready. Keep AirLink open during transfer.',
          'جاهز. أبقِ AirLink مفتوحًا أثناء النقل.',
        ),
      );
      try {
        registration = await nsd.register(
          nsd.Service(
            name: 'AirLink-${randomToken(4)}',
            type: '_airlink._tcp',
            port: next.port,
          ),
        );
      } catch (_) {
        status(
          tr(
            'Ready. Discovery unavailable; use the link or QR.',
            'جاهز. الاكتشاف غير متاح؛ استخدم الرابط أو QR.',
          ),
        );
      }
      await discover();
    } catch (e) {
      status(describeError(e));
    } finally {
      starting = false;
      notifyListeners();
    }
  }

  Future<void> discover() async {
    try {
      if (discovery != null) await nsd.stopDiscovery(discovery!);
      discovery = await nsd.startDiscovery(
        '_airlink._tcp',
        ipLookupType: nsd.IpLookupType.v4,
      );
      discovery!.addListener(notifyListeners);
    } catch (_) {
      status(
        tr(
          'Use a full secure link when discovery is unavailable.',
          'استخدم الرابط الآمن الكامل عند تعذر الاكتشاف.',
        ),
      );
    }
    notifyListeners();
  }

  Future<void> pick({
    bool folder = false,
    FileType type = FileType.any,
    List<(String, String)>? pathsOverride,
  }) async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      await host();
      if (server == null) return;
      final paths = <(File, String)>[];
      if (pathsOverride != null) {
        for (final (path, name) in pathsOverride) {
          paths.add((File(path), name));
        }
      } else if (folder) {
        final directoryUri = await FilePicker.pickDirectory();
        if (directoryUri == null) return;
        if (directoryUri.scheme != 'file') {
          throw const FormatException(
            'This provider does not expose folders as files. Select individual files instead.',
          );
        }
        final directory = directoryUri.toFilePath();
        await for (final entry in Directory(
          directory,
        ).list(recursive: true, followLinks: false)) {
          if (entry is File) {
            paths.add((
              entry,
              p
                  .join(
                    p.basename(directory),
                    p.relative(entry.path, from: directory),
                  )
                  .replaceAll('\\', '/'),
            ));
            if (paths.length > 10000) {
              throw const FormatException(
                'Select a folder with fewer than 10,000 files.',
              );
            }
          }
        }
      } else {
        final result = await FilePicker.pickFiles(type: type);
        for (final f in result) {
          if (f.path != null) paths.add((File(f.path!), f.name));
        }
      }
      for (final (file, name) in paths) {
        status(tr('Preparing $name…', 'جارٍ تجهيز $name…'));
        final item = await server!.share(file, relativeName: name);
        selected.removeWhere((f) => f.offer.id == item.offer.id);
        selected.add(item);
      }
      tab = 1;
      status(
        tr(
          '${selected.length} files ready to send.',
          '${selected.length} ملفات جاهزة للإرسال.',
        ),
      );
    } catch (e) {
      status(describeError(e));
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> connect(String link, String code, {String? qrToken}) async {
    if (busy) return;
    busy = true;
    notifyListeners();
    AirLinkClient? next;
    try {
      next = AirLinkClient(PeerLink.parse(link));
      status(
        tr('Approve on the other device…', 'وافق على الطلب على الجهاز الآخر…'),
      );
      final name = qrToken == null
          ? await next.pair(code)
          : await next.pairQr(qrToken);
      final catalog = await next.files();
      client?.close();
      client = next;
      next = null;
      peerName = name;
      unawaited(AppServices.instance.event('pairing_completed'));
      remoteFiles = catalog;
      status(tr('Connected to $name', 'متصل بـ $name'));
    } catch (e) {
      next?.close();
      status(describeError(e));
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> refreshFiles() async {
    try {
      remoteFiles = await client!.files();
      notifyListeners();
    } catch (e) {
      status(describeError(e));
    }
  }

  Future<void> transfer({FileOffer? download}) async {
    if (client == null || busy || store == null) return;
    busy = true;
    unawaited(
      AppServices.instance.event('transfer_started', {
        'direction': download == null ? 'upload' : 'download',
        'file_count': download == null ? selected.length : 1,
        'byte_bucket': AppServices.sizeBucket(
          download?.size ?? selected.fold<int>(0, (n, f) => n + f.offer.size),
        ),
      }),
    );
    progress = null;
    tab = 3;
    notifyListeners();
    final activeClient = client!;
    try {
      try {
        await WakelockPlus.enable();
      } catch (_) {}
      void report(TransferProgress value) {
        progress = value;
        if (value.done == value.total) {
          message = tr('Verifying file…', 'جارٍ التحقق من الملف…');
        }
        notifyListeners();
      }

      if (download != null) {
        final file = await activeClient.download(
          download,
          store!,
          onProgress: report,
        );
        await record(download.name, 'received', file.path);
      } else {
        final queue = selected.toList();
        activeClient.paused = false;
        for (var offset = 0; offset < queue.length; offset += 50) {
          if (activeClient.paused) throw TransferCancelled();
          final batch = queue.skip(offset).take(50).toList();
          await activeClient.announceUploads(
            batch.map((item) => item.offer).toList(),
            Platform.localHostname,
          );
          for (final item in batch) {
            if (activeClient.paused) throw TransferCancelled();
            await activeClient.upload(
              item.file,
              item.offer,
              onProgress: report,
            );
            await record(item.offer.name, 'sent', item.file.path);
          }
        }
      }
      status(
        tr(
          'Complete. SHA-256 verified.',
          'اكتمل النقل. تم التحقق بواسطة SHA-256.',
        ),
      );
    } catch (e) {
      status(describeError(e));
    } finally {
      try {
        await WakelockPlus.disable();
      } catch (_) {}
      busy = false;
      notifyListeners();
    }
  }

  void pauseIncoming() => server?.pauseIncoming();
  void resumeIncoming() => server?.resumeIncoming();
  void cancelIncoming() => server?.cancelIncoming();
  void dismissIncoming() {
    if (incoming?.status == IncomingBatchStatus.receiving ||
        incoming?.status == IncomingBatchStatus.paused) {
      return;
    }
    incoming = null;
    _incomingRefresh?.cancel();
    _incomingRefresh = null;
    notifyListeners();
  }

  void pause() {
    unawaited(AppServices.instance.event('transfer_paused'));
    client?.paused = true;
    status(
      tr('Pausing after current chunks…', 'جارٍ التوقف بعد الأجزاء الحالية…'),
    );
  }

  Future<void> record(String name, String direction, String path) async {
    unawaited(
      AppServices.instance.event('transfer_completed', {
        'direction': direction == 'sent' ? 'upload' : 'download',
        'file_count': 1,
      }),
    );
    history.insert(0, {
      'name': name,
      'direction': direction,
      'path': path,
      'time': DateTime.now().toIso8601String(),
    });
    if (history.length > 200) history.removeRange(200, history.length);
    try {
      await _historyFile?.writeAsString(jsonEncode(history));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> disconnect() async {
    client?.close();
    client = null;
    remoteFiles = [];
    peerName = '';
    await server?.close();
    server = null;
    incoming = null;
    _incomingRefresh?.cancel();
    if (registration != null) {
      await nsd.unregister(registration!);
      registration = null;
    }
    selected.clear();
    status(
      tr('Disconnected. Sessions revoked.', 'تم قطع الاتصال وإلغاء الجلسات.'),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _incomingRefresh?.cancel();
    client?.close();
    unawaited(server?.close() ?? Future<void>.value());
    if (discovery != null) unawaited(nsd.stopDiscovery(discovery!));
    if (registration != null) unawaited(nsd.unregister(registration!));
    super.dispose();
  }
}
