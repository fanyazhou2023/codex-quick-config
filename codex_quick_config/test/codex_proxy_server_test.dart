import 'dart:convert';
import 'dart:io';

import 'package:codex_quick_config/services/codex_proxy_server.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal upstream that mimics a Responses SSE stream with usage.
class _MockUpstream {
  late HttpServer server;
  final List<Map<String, dynamic>> received = [];
  final List<Map<String, String>> headers = [];

  String get baseUrl => 'http://127.0.0.1:${server.port}/v1';

  Future<void> start({bool stream = true}) async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final map = jsonDecode(body) as Map<String, dynamic>;
      received.add(map);
      headers.add({
        'authorization': request.headers.value('authorization') ?? '',
        'path': request.uri.path,
      });
      final model = map['model'] as String? ?? '';
      if (stream) {
        request.response.statusCode = 200;
        request.response.headers.set('Content-Type', 'text/event-stream');
        final events = [
          'event: response.created\n'
              'data: {"type":"response.created","response":{"id":"r1","usage":null}}\n\n',
          'event: response.output_text.delta\n'
              'data: {"type":"response.output_text.delta","delta":"hello"}\n\n',
          'event: response.completed\n'
              'data: {"type":"response.completed","response":{"id":"r1","model":"$model",'
              '"usage":{"input_tokens":42,"output_tokens":65,"total_tokens":107,'
              '"input_tokens_details":{"cached_tokens":12},'
              '"output_tokens_details":{"reasoning_tokens":7}}}}\n\n',
        ];
        for (final e in events) {
          request.response.add(utf8.encode(e));
          await request.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await request.response.close();
      } else {
        request.response.statusCode = 200;
        request.response.headers.set('Content-Type', 'application/json');
        request.response.write(jsonEncode({
          'id': 'r1',
          'model': model,
          'output_text': 'hi',
          'usage': {
            'input_tokens': 10,
            'output_tokens': 5,
            'total_tokens': 15,
          },
        }));
        await request.response.close();
      }
    });
  }

  Future<void> stop() => server.close(force: true);
}

Future<HttpClientResponse> _post(
  String url,
  Map<String, dynamic> body, {
  String? bearer,
}) async {
  final client = HttpClient();
  final request = await client.postUrl(Uri.parse(url));
  request.headers.set('Content-Type', 'application/json');
  if (bearer != null) {
    request.headers.set('Authorization', 'Bearer $bearer');
  }
  final payload = utf8.encode(jsonEncode(body));
  request.contentLength = payload.length;
  request.add(payload);
  final response = await request.close();
  return response;
}

void main() {
  late _MockUpstream upstream;
  late CodexProxyServer proxy;
  late List<ProxyRequestLog> logs;

  setUp(() async {
    upstream = _MockUpstream();
    await upstream.start();
    logs = [];
    proxy = CodexProxyServer(
      port: 0,
      onUsage: (entry) async => logs.add(entry),
    );
    await proxy.start();
  });

  tearDown(() async {
    await proxy.stop();
    await upstream.stop();
  });

  test('routes each model to its own upstream + api key', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-aaa',
      ),
      ProxyRoute(
        model: 'deepseek-b',
        providerId: 'prov_b',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-bbb',
      ),
    ]);

    final r1 = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
      'stream': true,
    });
    await r1.drain<void>();
    final r2 = await _post('${proxy.baseUrl}/responses', {
      'model': 'deepseek-b',
      'input': 'hi',
      'stream': true,
    });
    await r2.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(upstream.received[0]['model'], 'gpt-a');
    expect(upstream.received[1]['model'], 'deepseek-b');
    expect(upstream.headers[0]['authorization'], 'Bearer sk-aaa');
    expect(upstream.headers[1]['authorization'], 'Bearer sk-bbb');
    expect(upstream.headers[0]['path'], '/v1/responses');
  });

  test('records token usage from streamed response.completed', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-aaa',
      ),
    ]);

    final response = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
      'stream': true,
    });
    final text = await utf8.decoder.bind(response).join();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(text, contains('response.completed'));
    expect(text, contains('response.output_text.delta'));
    expect(logs.length, 1);
    final usage = logs.single.parsed;
    expect(usage.inputTokens, 42);
    expect(usage.cachedInputTokens, 12);
    expect(usage.outputTokens, 65);
    expect(usage.reasoningOutputTokens, 7);
    expect(usage.totalTokens, 107);
    expect(logs.single.model, 'gpt-a');
    expect(logs.single.providerId, 'prov_a');
    expect(logs.single.success, isTrue);
  });

  test('non-streaming JSON usage is recorded too', () async {
    await upstream.stop();
    upstream = _MockUpstream();
    await upstream.start(stream: false);
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-aaa',
      ),
    ]);

    final response = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
      'stream': false,
    });
    final text = await utf8.decoder.bind(response).join();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(text, contains('"output_text":"hi"'));
    expect(logs.length, 1);
    expect(logs.single.parsed.inputTokens, 10);
    expect(logs.single.parsed.outputTokens, 5);
    expect(logs.single.parsed.totalTokens, 15);
  });

  test('unknown model returns 404 proxy_unknown_model and logs failure', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-aaa',
      ),
    ]);

    // No routes at all: nothing can be forwarded.
    proxy.updateRoutes(const []);
    final response = await _post('${proxy.baseUrl}/responses', {
      'model': 'nope',
      'input': 'hi',
    });
    final text = await utf8.decoder.bind(response).join();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(response.statusCode, 404);
    expect(text, contains('proxy_unknown_model'));
    expect(logs.length, 1);
    expect(logs.single.success, isFalse);
    expect(logs.single.model, 'nope');
  });

  test('unlisted model falls back to the configured default route', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-aaa',
      ),
      ProxyRoute(
        model: 'deepseek-v4.1-flash',
        providerId: 'prov_ds',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-ds',
      ),
    ]);
    proxy.defaultModel = 'deepseek-v4.1-flash';

    // Model picked in Codex that isn't a saved preset: still routed (to the
    // default model's provider) instead of 404 "模型不可用".
    final r = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-6.1-sol',
      'input': 'hi',
    });
    await r.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(r.statusCode, 200);
    expect(upstream.received.single['model'], 'deepseek-v4.1-flash');
    expect(upstream.headers.single['authorization'], 'Bearer sk-ds');
    expect(proxy.traffic.first.model, 'gpt-6.1-sol');
    expect(proxy.traffic.first.note, contains('默认模型'));
  });

  test('date-suffixed model name resolves to the matching saved route', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'deepseek-v4.1-flash',
        providerId: 'prov_ds',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-ds',
      ),
    ]);

    final r = await _post('${proxy.baseUrl}/responses', {
      'model': 'deepseek-v4.1-flash-1214',
      'input': 'hi',
    });
    await r.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(r.statusCode, 200);
    expect(upstream.received.single['model'], 'deepseek-v4.1-flash');
    expect(upstream.headers.single['authorization'], 'Bearer sk-ds');
    expect(proxy.traffic.first.note, contains('未保存为自定义模型'));
  });

  test('route table update takes effect without restart', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-old',
      ),
    ]);
    final r1 = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    });
    await r1.drain<void>();

    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-new',
      ),
      ProxyRoute(
        model: 'claude-c',
        providerId: 'prov_c',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-ccc',
      ),
    ]);
    final r2 = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    });
    await r2.drain<void>();
    final r3 = await _post('${proxy.baseUrl}/responses', {
      'model': 'claude-c',
      'input': 'hi',
    });
    await r3.drain<void>();

    expect(upstream.headers[0]['authorization'], 'Bearer sk-old');
    expect(upstream.headers[1]['authorization'], 'Bearer sk-new');
    expect(upstream.received[2]['model'], 'claude-c');
    expect(upstream.headers[2]['authorization'], 'Bearer sk-ccc');
  });

  test('GET /models lists the routable models', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-aaa',
      ),
      ProxyRoute(
        model: 'claude-c',
        providerId: 'prov_c',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-ccc',
      ),
    ]);
    final client = HttpClient();
    final request = await client.getUrl(Uri.parse('${proxy.baseUrl}/models'));
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    final data = (jsonDecode(text) as Map)['data'] as List;
    expect(response.statusCode, 200);
    expect(data.map((e) => e['id']), containsAll(['gpt-a', 'claude-c']));
    client.close(force: true);
  });

  group('usage parsing', () {
    test('chat completions prompt/completion tokens normalize', () {
      final parsed = CodexProxyServer.parseUsageMap({
        'prompt_tokens': 20,
        'completion_tokens': 8,
        'total_tokens': 28,
        'prompt_tokens_details': {'cached_tokens': 4},
      });
      expect(parsed!.inputTokens, 20);
      expect(parsed.outputTokens, 8);
      expect(parsed.totalTokens, 28);
      expect(parsed.cachedInputTokens, 4);
    });

    test('relay billing_usage nesting is unwrapped', () {
      final parsed = CodexProxyServer.parseUsageMap({
        'input_tokens': 0,
        'output_tokens': 0,
        'total_tokens': 0,
        'billing_usage': {
          'openai_usage': {
            'prompt_tokens': 42,
            'completion_tokens': 65,
            'total_tokens': 107,
            'prompt_tokens_details': {'cached_tokens': 0},
            'completion_tokens_details': {'reasoning_tokens': 61},
          },
        },
      });
      expect(parsed!.inputTokens, 42);
      expect(parsed.outputTokens, 65);
      expect(parsed.totalTokens, 107);
      expect(parsed.reasoningOutputTokens, 61);
    });

    test('non-usage SSE event returns null', () {
      expect(
        CodexProxyServer.parseUsageEventData(
          '{"type":"response.output_text.delta","delta":"x"}',
        ),
        isNull,
      );
    });
  });

  test('captures live traffic: request body, streamed response and completion', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-aaa',
      ),
    ]);
    final response = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hello world',
      'stream': true,
    });
    await response.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(proxy.traffic.length, 1);
    final entry = proxy.traffic.single;
    expect(entry.method, 'POST');
    expect(entry.endpoint, '/responses');
    expect(entry.model, 'gpt-a');
    expect(entry.providerId, 'prov_a');
    expect(entry.stream, isTrue);
    expect(entry.upstreamUrl, contains('/v1/responses'));
    expect(entry.requestBody, contains('hello world'));
    expect(entry.requestBody, contains('"model": "gpt-a"'));
    expect(entry.statusCode, 200);
    expect(entry.finished, isTrue);
    expect(entry.success, isTrue);
    expect(entry.durationMs, isNotNull);
    expect(entry.responseBody, contains('response.output_text.delta'));
    expect(entry.responseBody, contains('response.completed'));
    expect(entry.responseBytes, greaterThan(0));
  });

  test('traffic records upstream failures and unknown models', () async {
    // No routes -> unknown model falls through to a 404 entry.
    final bad = await _post('${proxy.baseUrl}/responses', {
      'model': 'nope',
      'input': 'hi',
    });
    await bad.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(proxy.traffic.length, 1);
    expect(proxy.traffic.first.model, 'nope');
    expect(proxy.traffic.first.statusCode, 404);
    expect(proxy.traffic.first.success, isFalse);
    expect(proxy.traffic.first.error, contains('未配置模型'));

    // Unreachable upstream -> 502 entry with error text.
    await upstream.stop();
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: 'http://127.0.0.1:1/v1',
        apiKey: 'sk-aaa',
      ),
    ]);
    final failed = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    });
    await failed.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(proxy.traffic.length, 2);
    expect(proxy.traffic.first.success, isFalse);
    expect(proxy.traffic.first.error, isNotEmpty);
  });

  test('clearTraffic empties the live log', () async {
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-aaa',
      ),
    ]);
    final r = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    });
    await r.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(proxy.traffic, isNotEmpty);
    proxy.clearTraffic();
    expect(proxy.traffic, isEmpty);
  });

  _accessKeyAndPortTests();
}

void _accessKeyAndPortTests() {
  test('access key rejects requests without or with wrong bearer token', () async {
    final upstream = _MockUpstream();
    await upstream.start();
    final usageLogs = <ProxyRequestLog>[];
    final proxy = CodexProxyServer(
      port: 0,
      accessKey: 'sk-proxy-key-123',
      onUsage: (entry) async => usageLogs.add(entry),
    );
    await proxy.start();
    addTearDown(() async {
      await proxy.stop();
      await upstream.stop();
    });
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-upstream',
      ),
    ]);

    final noKey = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    });
    expect(noKey.statusCode, 401);
    await noKey.drain<void>();

    final wrongKey = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    }, bearer: 'sk-wrong');
    expect(wrongKey.statusCode, 401);
    await wrongKey.drain<void>();

    final models = await HttpClient()
        .getUrl(Uri.parse('${proxy.baseUrl}/models'))
        .then((r) => r.close());
    expect(models.statusCode, 401);
    await models.drain<void>();

    expect(upstream.received, isEmpty);
    expect(proxy.traffic.length, 3);
    expect(proxy.traffic.every((e) => e.unauthorized), isTrue);
    expect(proxy.traffic.first.statusCode, 401);
    // Rejected requests must not be recorded as token usage.
    expect(usageLogs, isEmpty);

    final ok = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
      'stream': true,
    }, bearer: 'sk-proxy-key-123');
    expect(ok.statusCode, 200);
    await ok.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(upstream.received.length, 1);
    expect(upstream.headers.single['authorization'], 'Bearer sk-upstream');
    expect(usageLogs.length, 1);
  });

  test('unsupported paths return 404 and are recorded in the traffic log', () async {
    final usageLogs = <ProxyRequestLog>[];
    final proxy = CodexProxyServer(
      port: 0,
      onUsage: (entry) async => usageLogs.add(entry),
    );
    await proxy.start();
    addTearDown(proxy.stop);

    final client = HttpClient();
    final req = await client.getUrl(Uri.parse('${proxy.baseUrl}/health'));
    final res = await req.close();
    expect(res.statusCode, 404);
    await res.drain<void>();
    client.close(force: true);

    expect(proxy.traffic.length, 1);
    expect(proxy.traffic.single.statusCode, 404);
    expect(proxy.traffic.single.error, contains('unsupported'));
    expect(usageLogs, isEmpty);
  });

  test('applySettings activates a new key without restart and rebinds port', () async {
    final upstream = _MockUpstream();
    await upstream.start();
    final proxy = CodexProxyServer(port: 0);
    await proxy.start();
    addTearDown(() async {
      await proxy.stop();
      await upstream.stop();
    });
    proxy.updateRoutes([
      ProxyRoute(
        model: 'gpt-a',
        providerId: 'prov_a',
        baseUrl: upstream.baseUrl,
        apiKey: 'sk-upstream',
      ),
    ]);

    final before = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    }, bearer: 'new-key');
    expect(before.statusCode, 200);
    await before.drain<void>();

    // Same port, new key: takes effect immediately with no rebind.
    await proxy.applySettings(port: proxy.effectivePort, accessKey: 'new-key');
    final denied = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    });
    expect(denied.statusCode, 401);
    await denied.drain<void>();
    final allowed = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    }, bearer: 'new-key');
    expect(allowed.statusCode, 200);
    await allowed.drain<void>();

    // New port: the listener restarts on a free port and the old one stops.
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final freePort = probe.port;
    await probe.close();
    final oldUrl = proxy.baseUrl;
    await proxy.applySettings(port: freePort, accessKey: 'new-key');
    expect(proxy.isRunning, isTrue);
    expect(proxy.effectivePort, freePort);
    expect(proxy.baseUrl, 'http://127.0.0.1:$freePort/v1');

    var oldReachable = true;
    try {
      final stale = await _post('$oldUrl/responses', {
        'model': 'gpt-a',
        'input': 'hi',
      }, bearer: 'new-key');
      await stale.drain<void>();
    } catch (_) {
      oldReachable = false;
    }
    expect(oldReachable, isFalse);

    final moved = await _post('${proxy.baseUrl}/responses', {
      'model': 'gpt-a',
      'input': 'hi',
    }, bearer: 'new-key');
    expect(moved.statusCode, 200);
    await moved.drain<void>();
  });
}
