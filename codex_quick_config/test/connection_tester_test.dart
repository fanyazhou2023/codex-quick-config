import 'dart:convert';
import 'dart:io';

import 'package:codex_quick_config/services/connection_tester.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturedRequest {
  String path = '';
  String method = '';
  String body = '';
  String? auth;
}

class _MockServer {
  _MockServer._(this._server, this.handler);

  final HttpServer _server;
  final Future<void> Function(HttpRequest request, _CapturedRequest captured) handler;
  final List<_CapturedRequest> requests = [];

  int get port => _server.port;
  String get baseUrl => 'http://127.0.0.1:$port/v1';

  static Future<_MockServer> start(
    Future<void> Function(HttpRequest request, _CapturedRequest captured) handler,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final mock = _MockServer._(server, handler);
    server.listen((request) async {
      final captured = _CapturedRequest()
        ..path = request.uri.path
        ..method = request.method
        ..auth = request.headers.value(HttpHeaders.authorizationHeader);
      final body = await utf8.decoder.bind(request).join();
      captured.body = body;
      mock.requests.add(captured);
      try {
        await handler(request, captured);
      } catch (_) {
        try {
          request.response.statusCode = 500;
          await request.response.close();
        } catch (_) {}
      }
    });
    return mock;
  }

  Future<void> close() => _server.close(force: true);
}

Future<void> _json(HttpRequest request, int status, Object body) async {
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(body));
  await request.response.close();
}

void main() {
  test('responses wire API succeeds and reports reply + latency', () async {
    final mock = await _MockServer.start((request, captured) async {
      await _json(request, 200, {
        'id': 'resp_1',
        'output_text': 'pong',
        'output': [
          {
            'type': 'message',
            'content': [
              {'type': 'output_text', 'text': 'pong'},
            ],
          },
        ],
      });
    });
    addTearDown(mock.close);

    final result = await ConnectionTester.test(
      baseUrl: '${mock.baseUrl}/',
      model: 'deepseek-v4.1-flash',
      wireApi: 'responses',
      apiKey: 'sk-test-123',
    );

    expect(result.ok, isTrue);
    expect(result.title, '连接成功');
    expect(result.statusCode, 200);
    expect(result.latencyMs, isNotNull);
    expect(result.detail, contains('pong'));

    final captured = mock.requests.single;
    expect(captured.path, '/v1/responses');
    expect(captured.method, 'POST');
    expect(captured.auth, 'Bearer sk-test-123');
    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    expect(body['model'], 'deepseek-v4.1-flash');
    expect(body['stream'], isFalse);
  });

  test('chat wire API sends chat/completions payload', () async {
    final mock = await _MockServer.start((request, captured) async {
      await _json(request, 200, {
        'choices': [
          {
            'message': {'role': 'assistant', 'content': 'pong'},
          },
        ],
      });
    });
    addTearDown(mock.close);

    final result = await ConnectionTester.test(
      baseUrl: mock.baseUrl,
      model: 'deepseek-v4.1-flash',
      wireApi: 'chat',
      apiKey: 'sk-test-123',
    );

    expect(result.ok, isTrue);
    expect(result.detail, contains('pong'));
    final captured = mock.requests.single;
    expect(captured.path, '/v1/chat/completions');
    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    expect(body['messages'], isA<List>());
    expect(body['max_tokens'], 16);
  });

  test('401 is reported as auth failure with server message', () async {
    final mock = await _MockServer.start((request, captured) async {
      await _json(request, 401, {
        'error': {
          'message': 'invalid api key',
          'type': 'new_api_error',
        },
      });
    });
    addTearDown(mock.close);

    final result = await ConnectionTester.test(
      baseUrl: mock.baseUrl,
      model: 'deepseek-v4.1-flash',
      wireApi: 'responses',
      apiKey: 'sk-bad',
    );

    expect(result.ok, isFalse);
    expect(result.statusCode, 401);
    expect(result.title, contains('认证失败'));
    expect(result.detail, contains('invalid api key'));
  });

  test('404 with modelNotFound explains the model is unavailable', () async {
    final mock = await _MockServer.start((request, captured) async {
      await _json(request, 404, {
        'error': 'modelNotFound',
        'message': 'Model deepseek-x is not configured for any group',
      });
    });
    addTearDown(mock.close);

    final result = await ConnectionTester.test(
      baseUrl: mock.baseUrl,
      model: 'deepseek-x',
      wireApi: 'responses',
      apiKey: 'sk-test',
    );

    expect(result.ok, isFalse);
    expect(result.statusCode, 404);
    expect(result.title, contains('接口不存在'));
    expect(result.detail, contains('deepseek-x'));
  });

  test('200 payload carrying an error field is treated as failure', () async {
    final mock = await _MockServer.start((request, captured) async {
      await _json(request, 200, {
        'error': {'message': 'quota exceeded', 'code': 'insufficient_quota'},
      });
    });
    addTearDown(mock.close);

    final result = await ConnectionTester.test(
      baseUrl: mock.baseUrl,
      model: 'm',
      wireApi: 'responses',
      apiKey: 'sk',
    );

    expect(result.ok, isFalse);
    expect(result.title, contains('接口返回错误'));
    expect(result.detail, contains('quota exceeded'));
  });

  test('timeout is reported clearly', () async {
    final mock = await _MockServer.start((request, captured) async {
      await Future<void>.delayed(const Duration(seconds: 5));
      try {
        await _json(request, 200, {'output_text': 'late'});
      } catch (_) {}
    });
    addTearDown(mock.close);

    final result = await ConnectionTester.test(
      baseUrl: mock.baseUrl,
      model: 'm',
      wireApi: 'responses',
      apiKey: 'sk',
      timeout: const Duration(milliseconds: 500),
    );

    expect(result.ok, isFalse);
    expect(result.title, '连接超时');
  });

  test('unreachable host is reported as connection failure', () async {
    final result = await ConnectionTester.test(
      baseUrl: 'http://127.0.0.1:1/v1',
      model: 'm',
      wireApi: 'responses',
      apiKey: 'sk',
      timeout: const Duration(seconds: 3),
    );

    expect(result.ok, isFalse);
    expect(result.title, '无法连接服务器');
  });

  test('validates input before sending requests', () async {
    final noModel = await ConnectionTester.test(
      baseUrl: 'https://aiapix.cn/v1',
      model: ' ',
      wireApi: 'responses',
      apiKey: 'sk',
    );
    expect(noModel.ok, isFalse);
    expect(noModel.title, '缺少模型 ID');

    final noBase = await ConnectionTester.test(
      baseUrl: '',
      model: 'm',
      wireApi: 'responses',
      apiKey: 'sk',
    );
    expect(noBase.ok, isFalse);
    expect(noBase.title, '缺少 Base URL');

    final badUrl = await ConnectionTester.test(
      baseUrl: 'ftp://example.com',
      model: 'm',
      wireApi: 'responses',
      apiKey: 'sk',
    );
    expect(badUrl.ok, isFalse);
    expect(badUrl.title, 'Base URL 无效');

    final builtin = await ConnectionTester.test(
      baseUrl: '',
      model: 'gpt-6.1-sol',
      wireApi: 'responses',
      apiKey: '',
      providerId: 'openai',
    );
    expect(builtin.ok, isFalse);
    expect(builtin.title, '无法测试');
  });
}
