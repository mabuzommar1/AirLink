import 'dart:convert';
import 'dart:io';
import 'package:airlink_core/airlink_core.dart';

Future<void> main(List<String> args) async {
  final root = await Directory.systemTemp.createTemp('airlink-gateway-test-');
  final identity = await Identity.load(Directory('${root.path}/identity'));
  final store = TransferStore(Directory('${root.path}/received'));
  final server = AirLinkServer(
    identity: identity,
    store: store,
    name: 'Browser test host',
    browserPage: await File(args[1]).readAsString(),
    approvePair: (_) async => true,
  );
  await server.start(port: 0, address: InternetAddress.loopbackIPv4);
  final source = File('${root.path}/from-native.bin');
  await source.writeAsBytes(List.generate(65537, (i) => i % 251));
  final offer = (await server.share(source)).offer;
  await File(args[0]).writeAsString(
    jsonEncode({
      'url': 'https://127.0.0.1:${server.port}',
      'code': server.code,
      'certificate': identity.certificate,
      'fingerprint': identity.fingerprint,
      'received': store.root.path,
      'shared': offer.toJson(),
    }),
  );
  stdout.writeln('Gateway TLS fixture ready. Create the .stop marker to stop.');
  final stop = File('${args[0]}.stop');
  final deadline = DateTime.now().add(const Duration(minutes: 10));
  while (!await stop.exists() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  await server.close();
  await root.delete(recursive: true);
}
