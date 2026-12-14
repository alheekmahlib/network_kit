import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_kit/network_kit.dart';

/// محوّل HTTP وهمي يُرجع ردودًا حسب الرابط، ويسجّل الطلبات.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.routes);

  /// رابط ← (رمز الحالة، الجسم). رابط غير مسجّل يرمي خطأ اتصال.
  final Map<String, (int, Object)> routes;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final route = routes[options.uri.toString()];
    if (route == null) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'unreachable',
      );
    }
    final body = jsonEncode(route.$2);
    return ResponseBody.fromString(
      body,
      route.$1,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        Headers.contentLengthHeader: ['${utf8.encode(body).length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ApiClient _client(_FakeAdapter adapter) {
  ApiClient.configure(
    ApiClientConfig(
      baseUrl: 'https://primary.test/',
      httpClientAdapter: adapter,
      enableLogging: false,
    ),
  );
  return ApiClient();
}

void main() {
  group('ApiClient.request', () {
    test('returns Right with decoded JSON from baseUrl + endpoint', () async {
      final adapter = _FakeAdapter({
        'https://primary.test/data.json': (200, {'ok': true}),
      });

      final result = await _client(adapter)
          .request(endpoint: 'data.json', method: HttpMethod.get);

      expect(result.isRight, isTrue);
      expect(result.right, {'ok': true});
      expect(adapter.requests.single.method, 'GET');
    });

    test('keeps 4xx as data like the original client', () async {
      final adapter = _FakeAdapter({
        'https://primary.test/missing': (404, {'error': 'nope'}),
      });

      final result = await _client(adapter)
          .request(endpoint: 'missing', method: HttpMethod.get);

      expect(result.right, {'error': 'nope'});
    });

    test('uses fallbackUrl when the primary fails', () async {
      final adapter = _FakeAdapter({
        'https://primary.test/data.json': (500, {}),
        'https://gitlab.test/data.json': (200, {'from': 'gitlab'}),
      });

      final result = await _client(adapter).request(
        endpoint: 'data.json',
        method: HttpMethod.get,
        fallbackUrl: 'https://gitlab.test/data.json',
      );

      expect(result.right, {'from': 'gitlab'});
      expect(adapter.requests, hasLength(2));
    });

    test('returns Left 500 when primary fails without fallback', () async {
      final adapter = _FakeAdapter({
        'https://primary.test/data.json': (500, {}),
      });

      final result = await _client(adapter)
          .request(endpoint: 'data.json', method: HttpMethod.get);

      expect(result.isLeft, isTrue);
      expect(result.left.code, ResponseCode.INTERNAL_SERVER_ERROR);
    });

    test('adds bearer token without mutating the caller headers', () async {
      final adapter = _FakeAdapter({'https://primary.test/me': (200, {})});
      final headers = {'X-App': 'quran'};

      await _client(adapter).request(
        endpoint: 'me',
        method: HttpMethod.post,
        headers: headers,
        token: 'abc',
      );

      final sent = adapter.requests.single;
      expect(sent.headers['Authorization'], 'Bearer abc');
      expect(sent.headers['X-App'], 'quran');
      expect(headers.containsKey('Authorization'), isFalse);
    });

    test('a cancelled request does not try the fallback', () async {
      final adapter = _FakeAdapter({
        'https://gitlab.test/data.json': (200, {}),
      });
      final token = CancelToken()..cancel();

      final result = await _client(adapter).request(
        endpoint: 'data.json',
        method: HttpMethod.get,
        fallbackUrl: 'https://gitlab.test/data.json',
        cancelToken: token,
      );

      expect(result.left.code, ResponseCode.CANCEL);
      expect(adapter.requests, isEmpty);
    });
  });

  group('ApiClient.downloadFile', () {
    test('falls back to the second URL and reports progress', () async {
      final adapter = _FakeAdapter({
        'https://gitlab.test/file.json': (200, [1, 2, 3]),
      });
      var progressCalls = 0;

      final result = await _client(adapter).downloadFile(
        url: 'https://github.test/file.json',
        fallbackUrl: 'https://gitlab.test/file.json',
        onProgress: (_, _) => progressCalls++,
      );

      expect(result.right, [1, 2, 3]);
      expect(progressCalls, greaterThan(0));
    });

    test('returns Left when both URLs fail', () async {
      final result = await _client(_FakeAdapter({})).downloadFile(
        url: 'https://github.test/file.json',
        fallbackUrl: 'https://gitlab.test/file.json',
      );

      expect(result.isLeft, isTrue);
    });
  });

  test('configure replaces the singleton', () {
    ApiClient.configure(const ApiClientConfig(baseUrl: 'https://a.test/'));
    final first = ApiClient();
    ApiClient.configure(const ApiClientConfig(baseUrl: 'https://b.test/'));

    expect(identical(first, ApiClient()), isFalse);
    expect(ApiClient().dio.options.baseUrl, 'https://b.test/');
  });

  group('ErrorHandler', () {
    final options = RequestOptions(path: '/');

    test('maps timeouts to negative codes', () {
      expect(
        ErrorHandler.handle(
          DioException.connectionTimeout(
            timeout: Duration.zero,
            requestOptions: options,
          ),
        ).failure.code,
        ResponseCode.CONNECT_TIMEOUT,
      );
      expect(
        ErrorHandler.handle(
          DioException.receiveTimeout(
            timeout: Duration.zero,
            requestOptions: options,
          ),
        ).failure.code,
        ResponseCode.RECIEVE_TIMEOUT,
      );
    });

    test('maps unknown status codes to their own code', () {
      final failure = ErrorHandler.handle(
        DioException.badResponse(
          statusCode: 418,
          requestOptions: options,
          response: Response(
            requestOptions: options,
            statusCode: 418,
            statusMessage: 'teapot',
          ),
        ),
      ).failure;

      expect(failure.code, 418);
      expect(failure.message, 'teapot');
    });

    test('non-Dio errors become DEFAULT', () {
      expect(
        ErrorHandler.handle(StateError('x')).failure.code,
        ResponseCode.DEFAULT,
      );
    });
  });
}
