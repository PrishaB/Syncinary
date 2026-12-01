import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';

/// Retries temporary tile connection failures without hiding persistent errors.
/// Browser connection resets arrive as ClientException, not HTTP status codes.
class MapTileClient extends http.BaseClient {
  MapTileClient({
    http.Client? client,
    Duration Function(int)? retryDelay,
    this.requestTimeout = const Duration(seconds: 12),
  }) {
    _client = RetryClient(
      client ?? http.Client(),
      retries: 2,
      when: (response) => const {502, 503, 504}.contains(response.statusCode),
      whenError: (error, _) =>
          !_closed &&
          error is http.ClientException &&
          error is! http.RequestAbortedException,
      delay:
          retryDelay ??
          (attempt) => Duration(milliseconds: 400 * (attempt + 1)),
    );
  }

  late final RetryClient _client;
  final Duration requestTimeout;
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final abort = Completer<void>();
    final timedRequest =
        http.AbortableRequest(
            request.method,
            request.url,
            abortTrigger: abort.future,
          )
          ..headers.addAll(request.headers)
          ..followRedirects = request.followRedirects
          ..maxRedirects = request.maxRedirects;
    // Tile requests are GETs, but preserve the original body/cancellation too.
    timedRequest.bodyBytes = await request.finalize().toBytes();
    if (request case http.Abortable(:final abortTrigger?)) {
      unawaited(
        abortTrigger.then((_) {
          if (!abort.isCompleted) abort.complete();
        }),
      );
    }
    try {
      // Bound the entire response, not just the headers: a stalled image body
      // otherwise leaves the map loading forever and never triggers fallback.
      return await (() async {
        final response = await _client.send(timedRequest);
        final bytes = await response.stream.toBytes();
        return http.StreamedResponse(
          Stream.value(bytes),
          response.statusCode,
          headers: response.headers,
          contentLength: bytes.length,
          request: request,
          reasonPhrase: response.reasonPhrase,
          isRedirect: response.isRedirect,
          persistentConnection: response.persistentConnection,
        );
      })().timeout(requestTimeout);
    } on TimeoutException {
      if (!abort.isCompleted) abort.complete();
      // A timeout is a real failure, not a normal offscreen-tile cancellation.
      throw http.ClientException('Map tile request timed out', request.url);
    }
  }

  @override
  void close() {
    _closed = true;
    _client.close();
  }
}
