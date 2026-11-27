import 'dart:io';
import 'package:airlink_core/airlink_core.dart';

/// Test harness only. Production always pins the host's original certificate.
/// Norton rewrites localhost TLS on this test PC. An explicit opt-in allows
/// transport tests through that proxy, pinned to its observed certificate.
Future<PeerLink> testLink(Uri uri, Identity identity) async {
  if (Platform.environment['AIRLINK_TEST_ALLOW_NORTON'] != '1') {
    return PeerLink(uri, identity.fingerprint);
  }
  String? observed;
  final probe = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..badCertificateCallback = (cert, _, _) {
      if (!cert.issuer.contains('Norton') &&
          certificateFingerprint(cert) != identity.fingerprint) {
        return false;
      }
      observed = certificateFingerprint(cert);
      return true;
    };
  try {
    final r = await probe.getUrl(uri.resolve('/v1/info'));
    await (await r.close()).drain<void>();
  } finally {
    probe.close(force: true);
  }
  if (observed == null) throw StateError('Expected test certificate callback');
  stderr.writeln(
    'TEST ONLY: transport tests pin observed localhost certificate; original host pin remains enforced by production.',
  );
  return PeerLink(uri, observed!);
}
