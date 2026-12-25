// A stand-in for Google's sign-in and Drive, for trying sync by hand without an
// account. Start it, then start two copies of the app:
//
//   dart run tool/fake_google.dart 5599
//   melora.exe --data-dir=D:\one --google=http://127.0.0.1:5599 --device=One
//   melora.exe --data-dir=D:\two --google=http://127.0.0.1:5599 --device=Two
//
// It can also misbehave. Open these addresses on the port after its own:
//   /files  what is stored        /log     what was asked since the last look
//   /fail?with=503  every Drive request fails, until /fail without a number
//   /expire  access runs out      /revoke  as if access was taken away
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../test/support/fake_google.dart';

Future<void> main(List<String> arguments) async {
  final port = int.parse(arguments.firstOrNull ?? '5599');
  final google = await FakeGoogle.start(port: port)
    ..interactive = true;
  int? failure;
  google.onDrive = (_, _) async => failure == null ? null : (failure, failure == 503 ? 'backendError' : 'forbidden');

  final control = await HttpServer.bind(InternetAddress.loopbackIPv4, port + 1);
  stdout.writeln('Stand-in for Google at ${google.base}, controls on port ${port + 1}');
  await for (final request in control) {
    final answer = switch (request.uri.path) {
      '/files' => [
        for (final file in google.files)
          {'id': file.id, 'of': file.owner, 'bytes': file.bytes.length, 'about': file.properties},
      ],
      '/log' => [...google.log],
      '/fail' => failure = int.tryParse(request.uri.queryParameters['with'] ?? ''),
      '/expire' => _did(google.expireAccess),
      '/revoke' => _did(google.revoke),
      _ => 'unknown',
    };
    if (request.uri.path == '/log') google.log.clear();
    request.response.write(const JsonEncoder.withIndent(' ').convert(answer));
    unawaited(request.response.close());
  }
}

String _did(void Function() what) {
  what();
  return 'done';
}
