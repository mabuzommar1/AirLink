import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:airlink_core/airlink_core.dart';
import 'air_icon.dart';

class ScanReceiverPage extends StatefulWidget {
  const ScanReceiverPage({super.key, required this.arabic});
  final bool arabic;
  static bool get supported =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  @override
  State<ScanReceiverPage> createState() => _ScanReceiverPageState();
}

class _ScanReceiverPageState extends State<ScanReceiverPage> {
  final camera = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
    cameraResolution: const Size(1920, 1080),
    autoZoom: true,
  );
  bool finished = false;
  String error = '';
  String tr(String en, String ar) => widget.arabic ? ar : en;
  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        onPressed: () => Navigator.pop(context),
        icon: const AirIcon(Icons.close),
      ),
      title: Text(tr('Scan receiver QR', 'مسح رمز المستقبِل')),
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(22),
          child: Text(
            tr(
              'On the other device, open AirLink → Receive. Scan its QR here.',
              'على الجهاز الآخر، افتح AirLink ← استقبال. امسح رمزه هنا.',
            ),
            textAlign: TextAlign.center,
          ),
        ),
        Expanded(
          child: MobileScanner(
            controller: camera,
            onDetect: (capture) async {
              if (finished) return;
              final raw = capture.barcodes.firstOrNull?.rawValue;
              if (raw == null) return;
              try {
                PairingQr.parse(raw, checkExpiry: false);
              } catch (_) {
                setState(
                  () => error = tr(
                    'Scan a current AirLink receiver QR.',
                    'امسح رمز استقبال AirLink صالحًا.',
                  ),
                );
                return;
              }
              finished = true;
              await camera.stop();
              if (context.mounted) Navigator.pop(context, raw);
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr(
                    'Camera unavailable. Allow camera access in the device settings, then try again.',
                    'الكاميرا غير متاحة. اسمح بالوصول للكاميرا من إعدادات الجهاز ثم حاول مجددًا.',
                  ),
                ),
              ),
            ),
          ),
        ),
        if (error.isNotEmpty)
          Padding(padding: const EdgeInsets.all(20), child: Text(error)),
      ],
    ),
  );
}
