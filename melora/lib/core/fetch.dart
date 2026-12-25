import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// The answer is larger than anything that was asked for.
class TooLargeException implements Exception {
  const TooLargeException();
}

/// Sends a request and reads the whole answer, all within [limit].
///
/// After a PC has slept or a phone has frozen the app, an answer may never come.
/// So whatever isn't there in time is given up with a [TimeoutException], and
/// the connection is closed. The same goes for more than [largest] bytes, and
/// for when [cancel] completes.
Future<http.Response> fetchWithin(
  http.Client client,
  Duration limit,
  String method,
  Uri uri, {
  Map<String, String> headers = const {},
  List<int>? body,
  bool follow = true,
  int? largest,
  Future<void>? cancel,
}) async {
  final stop = Completer<void>();
  void halt() {
    if (!stop.isCompleted) stop.complete();
  }

  unawaited(cancel?.then((_) => halt()));
  final request = http.AbortableRequest(method, uri, abortTrigger: stop.future)
    ..followRedirects = follow
    ..headers.addAll(headers);
  if (body != null) request.bodyBytes = body;

  Future<http.Response> all() async {
    final answer = await client.send(request);
    if (largest != null && (answer.contentLength ?? 0) > largest) throw const TooLargeException();
    final bytes = BytesBuilder(copy: false);
    await for (final part in answer.stream) {
      bytes.add(part);
      if (largest != null && bytes.length > largest) throw const TooLargeException();
    }
    return http.Response.bytes(
      bytes.takeBytes(),
      answer.statusCode,
      request: answer.request,
      headers: answer.headers,
      isRedirect: answer.isRedirect,
      reasonPhrase: answer.reasonPhrase,
    );
  }

  try {
    return await all().timeout(limit);
  } catch (_) {
    halt();
    rethrow;
  }
}
