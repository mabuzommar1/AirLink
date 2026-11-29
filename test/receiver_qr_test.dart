import 'package:airlink/receiver_qr.dart';
import 'package:airlink_core/airlink_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  testWidgets(
    'dense pairing QR fits narrow screens and keeps a four-module margin',
    (tester) async {
      final payload = PairingQr(
        addresses: List.generate(16, (i) => '192.168.1.${i + 1}'),
        port: 53317,
        fingerprint: 'ab' * 32,
        secret: 'A' * 43,
        expires: DateTime.now().add(const Duration(minutes: 10)),
      ).encode();
      for (final width in [250.0, 440.0, 900.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: ReceiverQr(data: payload),
                ),
              ),
            ),
          ),
        );
        final image = tester.widget<QrImageView>(find.byType(QrImageView));
        final modules = QrCode.fromData(
          data: payload,
          errorCorrectLevel: QrErrorCorrectLevel.L,
        ).moduleCount;
        final unit = (image.size! - image.padding.horizontal) / modules;
        expect(image.size!, lessThanOrEqualTo(width));
        expect(image.size!, lessThanOrEqualTo(440));
        expect(image.padding.left, closeTo(unit * 4, 0.001));
        expect(image.padding.top, closeTo(unit * 4, 0.001));
        if (width >= 440) expect(image.size!, greaterThan(350));
        expect(tester.takeException(), isNull);
      }
    },
  );
}
