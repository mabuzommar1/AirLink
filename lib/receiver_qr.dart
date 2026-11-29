import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Keep dense pairing codes large and leave the required four-module quiet zone.
class ReceiverQr extends StatelessWidget {
  const ReceiverQr({super.key, required this.data});
  final String data;

  @override
  Widget build(BuildContext context) {
    final qr = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.L,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final limit = math.min(constraints.maxWidth, 440.0);
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final totalModules = qr.moduleCount + 8;
        final pixelsPerModule = (limit * ratio / totalModules).floor().clamp(
          1,
          100,
        );
        final moduleSize = pixelsPerModule / ratio;
        return Center(
          child: QrImageView.withQr(
            qr: qr,
            size: moduleSize * totalModules,
            padding: EdgeInsets.all(moduleSize * 4),
            backgroundColor: Colors.white,
          ),
        );
      },
    );
  }
}
