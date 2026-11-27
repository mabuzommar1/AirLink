import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

const chunkSize = 2 * 1024 * 1024;
const maxFileSize = 1024 * 1024 * 1024 * 1024; // 1 TiB; disk quota applies too.
String randomToken([int bytes = 32]) => base64Url
    .encode(List<int>.generate(bytes, (_) => Random.secure().nextInt(256)))
    .replaceAll('=', '');

String safeRelativePath(String input) {
  final parts = input.replaceAll('\\', '/').split('/');
  if (input.isEmpty ||
      input.length > 1024 ||
      parts.first.toLowerCase() == '.airlink-partials' ||
      parts.length > 24 ||
      parts.any(
        (p) =>
            p.isEmpty ||
            p == '.' ||
            p == '..' ||
            p.endsWith('.') ||
            p.endsWith(' ') ||
            RegExp(r'[<>:"|?*\x00-\x1f]').hasMatch(p) ||
            RegExp(
              r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',
              caseSensitive: false,
            ).hasMatch(p),
      )) {
    throw const FormatException('Unsafe file or folder name');
  }
  return parts.join('/');
}

class FileOffer {
  FileOffer({required this.name, required this.size, required this.digest}) {
    safeRelativePath(name);
    if (size < 0 ||
        size > maxFileSize ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      throw const FormatException('Invalid file metadata');
    }
  }
  final String name;
  final int size;
  final String digest;
  String get id =>
      sha256.convert(utf8.encode('$name\n$size\n$digest')).toString();
  int get chunks => (size / chunkSize).ceil();
  int lengthOf(int index) {
    if (index < 0 || index >= chunks) {
      throw RangeError('Invalid chunk index');
    }
    return min(chunkSize, size - index * chunkSize);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'size': size,
    'sha256': digest,
    'chunkSize': chunkSize,
  };
  factory FileOffer.fromJson(Map<String, dynamic> j) => FileOffer(
    name: j['name'] as String,
    size: j['size'] as int,
    digest: j['sha256'] as String,
  );
}

class TransferProgress {
  const TransferProgress(
    this.name,
    this.done,
    this.total,
    this.bytesPerSecond,
    this.workers,
  );
  final String name;
  final int done, total, workers;
  final double bytesPerSecond;
  double get fraction => total == 0 ? 1 : (done / total).clamp(0, 1);
  Duration? get remaining => bytesPerSecond <= 0
      ? null
      : Duration(seconds: ((total - done) / bytesPerSecond).ceil());
}

/// Additive increase / multiplicative decrease, capped to bound RAM and sockets.
class AdaptiveWindow {
  int workers = 2;
  double _previous = 0;
  void sample(double bytesPerSecond, {bool failed = false}) {
    if (failed) {
      workers = max(1, workers ~/ 2);
    } else if (_previous == 0 || bytesPerSecond > _previous * 1.08) {
      workers = min(4, workers + 1);
    } else if (bytesPerSecond < _previous * .65) {
      workers = max(1, workers - 1);
    }
    _previous = bytesPerSecond;
  }
}

class TransferCancelled implements Exception {
  @override
  String toString() =>
      'Transfer paused. Partial chunks are saved; retry to resume.';
}
