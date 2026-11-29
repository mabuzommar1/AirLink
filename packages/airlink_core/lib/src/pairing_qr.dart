import 'dart:convert';
import 'dart:io';
import 'client.dart';

/// The receiver creates this payload. The sender scans it; a typed link or
/// six-digit code is not part of native mobile pairing.
class PairingQr {
  PairingQr({
    required this.addresses,
    required this.port,
    required this.fingerprint,
    required this.secret,
    required this.expires,
  });
  final List<String> addresses;
  final int port;
  final String fingerprint, secret;
  final DateTime expires;

  String encode() => Uri(
    scheme: 'airlink',
    host: 'pair',
    queryParameters: {
      'v': '1',
      'data': base64Url
          .encode(
            utf8.encode(
              jsonEncode({
                'addresses': addresses,
                'port': port,
                'pin': fingerprint,
                'secret': secret,
                'expires': expires.millisecondsSinceEpoch,
              }),
            ),
          )
          .replaceAll('=', ''),
    },
  ).toString();

  // During live pairing the receiver enforces expiry with its own clock. Devices
  // on an offline LAN may have different wall clocks; callers can defer this
  // check to the receiver without changing pin, secret or address validation.
  factory PairingQr.parse(
    String raw, {
    DateTime? now,
    bool checkExpiry = true,
  }) {
    if (raw.length > 4096) throw const FormatException('Invalid AirLink QR');
    try {
      final uri = Uri.parse(raw);
      if (uri.scheme != 'airlink' ||
          uri.host != 'pair' ||
          uri.queryParameters['v'] != '1') {
        throw const FormatException(
          'Scan the QR displayed by the AirLink receiver',
        );
      }
      final data =
          jsonDecode(
                utf8.decode(
                  base64Url.decode(
                    base64Url.normalize(uri.queryParameters['data']!),
                  ),
                ),
              )
              as Map;
      final result = PairingQr(
        addresses: (data['addresses'] as List).cast<String>(),
        port: data['port'] as int,
        fingerprint: data['pin'] as String,
        secret: data['secret'] as String,
        expires: DateTime.fromMillisecondsSinceEpoch(data['expires'] as int),
      );
      final clock = now ?? DateTime.now();
      if (checkExpiry && result.expires.isBefore(clock)) {
        throw const FormatException('Receiver QR expired. Generate a new QR.');
      }
      if ((checkExpiry &&
              result.expires.isAfter(clock.add(const Duration(minutes: 15)))) ||
          result.port < 1 ||
          result.port > 65535 ||
          result.addresses.isEmpty ||
          result.addresses.length > 16 ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(result.fingerprint) ||
          !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(result.secret) ||
          result.addresses.any((value) => !isLocalAddress(value))) {
        throw const FormatException('Invalid AirLink receiver QR');
      }
      return result;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Invalid AirLink QR');
    }
  }

  static bool isLocalAddress(String value) {
    final ip = InternetAddress.tryParse(value);
    if (ip == null || ip.type != InternetAddressType.IPv4) return false;
    final b = ip.rawAddress;
    return b[0] == 10 ||
        b[0] == 127 ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 169 && b[1] == 254);
  }

  PeerLink peer(String address) =>
      PeerLink(Uri(scheme: 'https', host: address, port: port), fingerprint);
}
