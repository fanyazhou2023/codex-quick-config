import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/proxy_traffic_entry.dart';

/// Maps incoming model ids to an upstream provider. Returned target is a
/// snapshot so edits in the UI take effect on the next request without
/// restarting the proxy.
class ProxyRoute {
  const ProxyRoute({
    required this.model,
    required this.providerId,
    required this.baseUrl,
    required this.apiKey,
    this.wireApi = 'responses',
  });

  final String model;
  final String providerId;
  final String baseUrl;
  final String apiKey;
  final String wireApi;
}

/// Parsed token accounting from a response body (SSE or plain JSON).
class ParsedUsage {
  const ParsedUsage({
    this.inputTokens = 0,
    this.cachedInputTokens = 0,
    this.outputTokens = 0,
    this.reasoningOutputTokens = 0,
    this.totalTokens = 0,
    this.terminalEvent = '',
  });

  final int inputTokens;
  final int cachedInputTokens;
  final int outputTokens;
  final int reasoningOutputTokens;
  final int totalTokens;
  final String terminalEvent;

  bool get isEmpty =>
      inputTokens == 0 &&
      cachedInputTokens == 0 &&
      outputTokens == 0 &&
      reasoningOutputTokens == 0 &&
      totalTokens == 0;

  static const ParsedUsage zero = ParsedUsage();
}

class ProxyRequestLog {
  const ProxyRequestLog({
    required this.at,
    required this.model,
    required this.providerId,
    required this.endpoint,
    required this.stream,
    required this.statusCode,
    required this.success,
    required this.durationMs,
    this.parsed = ParsedUsage.zero,
    this.error = '',
    this.requestBytes = 0,
    this.responseBytes = 0,
  });

  final DateTime at;
  final String model;
  final String providerId;
  final String endpoint;
  final bool stream;
  final int statusCode;
  final bool success;
  final int durationMs;
  final ParsedUsage parsed;
  final String error;
  final int requestBytes;
  final int responseBytes;
}

class _PendingContext {
  _PendingContext(this.route, this.endpoint, this.stream, this.requestBytes)
      : startedAt = DateTime.now(),
        stopwatch = Stopwatch()..start();

  final ProxyRoute route;
  final String endpoint;
  final bool stream;
  final int requestBytes;
  final DateTime startedAt;
  final Stopwatch stopwatch;
  int responseBytes = 0;
  final StringBuffer errorText = StringBuffer();

  /// Live traffic record shown in the message log dialog (may be null when
  /// traffic capture is disabled).
  ProxyTrafficEntry? traffic;

  /// Model name exactly as Codex sent it (may differ from [route].model when
  /// the route was resolved by prefix or fallback).
  String requestedModel = '';

  /// Human-readable note shown in the traffic log when the request was routed
  /// through a fallback instead of an exact saved route.
  String routeNote = '';
}

/// Local OpenAI-compatible proxy so Codex Desktop can switch models without
/// restarting: every request is routed by its `model` field to the matching
/// upstream provider, and token usage is recorded for each call.
class CodexProxyServer {
  CodexProxyServer({
    this.host = '127.0.0.1',
    int port = defaultPort,
    String accessKey = '',
    this.onUsage,
    this.onRequest,
    this.log,
  })  : _port = port,
        _accessKey = accessKey.trim();

  static const int defaultPort = 17890;

  final String host;

  /// Listening port. Use [applySettings] / [setPort] to change it at runtime.
  int get port => _port;
  int _port;

  /// Optional access key required from Codex. When non-empty, requests without
  /// `Authorization: Bearer <key>` are rejected with 401 so other local
  /// programs cannot spend the saved upstream API keys.
  String get accessKey => _accessKey;
  String _accessKey = '';
  set accessKey(String value) => _accessKey = value.trim();

  /// Called whenever a proxied request finishes (success or failure).
  Future<void> Function(ProxyRequestLog logEntry)? onUsage;
  void Function(ProxyRequestLog logEntry)? onRequest;
  void Function(String message)? log;

  /// Called when a traffic entry starts, streams data, or finishes so the UI
  /// can refresh the live message log.
  void Function(ProxyTrafficEntry entry)? onTraffic;

  /// Maximum number of traffic entries kept in memory (newest kept).
  static const int maxTrafficEntries = 100;
  static const int maxCapturedBodyChars = 200000;

  final List<ProxyTrafficEntry> _traffic = <ProxyTrafficEntry>[];
  int _trafficSeq = 0;

  /// Live traffic records, newest first.
  List<ProxyTrafficEntry> get traffic => List.unmodifiable(_traffic);

  void clearTraffic() {
    _traffic.clear();
  }

  HttpServer? _server;
  List<ProxyRoute> _routes = const [];
  final Set<String> _knownModels = <String>{};
  String _defaultModel = '';

  bool get isRunning => _server != null;
  int get effectivePort => _server?.port ?? port;

  /// Address Codex should use. Always loopback even when listening on
  /// 0.0.0.0 so the URL stays directly usable on this machine.
  String get baseUrl => 'http://$_clientHost:$effectivePort/v1';

  String get _clientHost {
    final h = host.trim();
    if (h == '0.0.0.0' || h == '::' || h.isEmpty) return '127.0.0.1';
    return h;
  }

  List<ProxyRoute> get routes => _routes;

  /// Model named in config.toml (`model = ...`). Used when Codex sends a
  /// request for a model the saved list doesn't have (e.g. a model chosen in
  /// Codex's own picker that the user hasn't saved as a preset yet), so the
  /// request still reaches its upstream instead of a 404 "模型不可用".
  set defaultModel(String value) => _defaultModel = value.trim();
  String get defaultModel => _defaultModel;

  /// Models the proxy can currently route (for UI listing).
  Set<String> get routableModels => _knownModels;

  /// Replaces the routing table. Takes effect immediately for subsequent
  /// requests; in-flight requests keep their own snapshot.
  void updateRoutes(List<ProxyRoute> routes) {
    final unique = <String, ProxyRoute>{};
    for (final r in routes) {
      final key = r.model.trim();
      if (key.isEmpty) continue;
      unique[key] = ProxyRoute(
        model: key,
        providerId: r.providerId.trim(),
        baseUrl: r.baseUrl.trim(),
        apiKey: r.apiKey.trim(),
        wireApi: r.wireApi.trim(),
      );
    }
    _routes = unique.values.toList(growable: false);
    _knownModels
      ..clear()
      ..addAll(unique.keys);
  }

  /// Applies the configured access key and port while running. Restarts the
  /// listener when the port changes so the new URL takes effect at once.
  Future<void> applySettings({
    required int port,
    required String accessKey,
  }) async {
    final previousPort = _port;
    _accessKey = accessKey.trim();
    _port = port;
    if (_server != null && previousPort != port) {
      await stop();
      await start();
    }
  }

  Future<void> start() async {
    if (_server != null) return;
    HttpServer server;
    final bindAddress = host.trim() == '0.0.0.0'
        ? InternetAddress.anyIPv4
        : (InternetAddress.tryParse(host) ?? InternetAddress.loopbackIPv4);
    try {
      server = await HttpServer.bind(bindAddress, _port, shared: false);
    } on SocketException {
      if (_port == 0) rethrow;
      // Fall back to an ephemeral port when the fixed one is taken.
      log?.call('port $_port is in use, falling back to an ephemeral port');
      server = await HttpServer.bind(bindAddress, 0);
    }
    server.autoCompress = false;
    server.idleTimeout = const Duration(seconds: 120);
    _server = server;
    server.listen(_handleRequest, onError: (Object e) {
      log?.call('proxy listen error: $e');
    });
    log?.call('proxy listening on $baseUrl');
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
      log?.call('proxy stopped');
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;
    // Codex calls /v1/responses against the configured base_url.
    final endpoint = path.endsWith('/responses')
        ? '/responses'
        : (path.endsWith('/chat/completions') ? '/chat/completions' : path);

    if (_accessKey.isNotEmpty && !_isAuthorized(request)) {
      await _recordRejected(request, 401, '未授权：缺少或错误的代理访问密钥（401）');
      await _sendJson(request.response, HttpStatus.unauthorized, {
        'error': {
          'message': 'Codex Proxy: 未授权，请在请求头携带 Authorization: Bearer <代理密钥>',
          'type': 'proxy_unauthorized',
        },
      });
      return;
    }

    if (request.method == 'GET' && path.endsWith('/models')) {
      await _handleModels(request);
      return;
    }
    if (request.method != 'POST' ||
        (endpoint != '/responses' && endpoint != '/chat/completions')) {
      final message = 'Codex Proxy: unsupported ${request.method} $path';
      await _recordRejected(request, HttpStatus.notFound, message);
      await _sendJson(request.response, HttpStatus.notFound, {
        'error': {'message': message, 'type': 'proxy_not_found'},
      });
      return;
    }

    final Uint8List bodyBytes;
    try {
      bodyBytes = await _readAll(request);
    } catch (e) {
      await _sendJson(request.response, HttpStatus.badRequest, {
        'error': {'message': '读取请求体失败：$e', 'type': 'proxy_read_error'},
      });
      return;
    }

    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is! Map) throw const FormatException('JSON 不是对象');
      payload = decoded.cast<String, dynamic>();
    } catch (e) {
      await _sendJson(request.response, HttpStatus.badRequest, {
        'error': {'message': '请求体不是有效 JSON：$e', 'type': 'proxy_bad_json'},
      });
      return;
    }

    final requestedModel = '${payload['model'] ?? ''}'.trim();
    final route = _resolveRoute(requestedModel, payload);
    final routeViaFallback =
        route != null && route.model != requestedModel;

    if (route == null) {
      final message = requestedModel.isEmpty
          ? '请求缺少 model 字段'
          : '代理未配置模型「$requestedModel」对应的服务商';
      final ctx = _PendingContext(
        ProxyRoute(
          model: requestedModel,
          providerId: '',
          baseUrl: '',
          apiKey: '',
        ),
        endpoint,
        payload['stream'] == true,
        bodyBytes.length,
      );
      _beginTraffic(
        ctx,
        method: request.method,
        endpoint: endpoint,
        requestBody: _prettyJson(payload),
        upstreamUrl: '',
      );
      ctx.errorText.write(message);
      ctx.traffic?.error = message;
      await _complete(ctx, HttpStatus.notFound, false, message);
      await _sendJson(request.response, HttpStatus.notFound, {
        'error': {'message': message, 'type': 'proxy_unknown_model'},
      });
      return;
    }

    final upstreamBody = _rewriteModel(payload, route);
    final stream = payload['stream'] == true;
    final ctx = _PendingContext(route, endpoint, stream, bodyBytes.length);
    ctx.requestedModel = requestedModel;
    if (routeViaFallback) {
      ctx.routeNote = '模型「$requestedModel」未保存为自定义模型，已按默认模型「${route.model}」转发';
    }

    final upstreamBase = route.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final upstreamUri = Uri.parse('$upstreamBase$endpoint');
    _beginTraffic(
      ctx,
      method: request.method,
      endpoint: endpoint,
      requestBody: _prettyJson(payload),
      upstreamUrl: upstreamUri.toString(),
    );

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 300);

    HttpClientRequest upstream;
    try {
      upstream = await client.postUrl(upstreamUri);
      upstream.headers.set('Content-Type', 'application/json');
      upstream.headers.set('Accept',
          stream ? 'text/event-stream' : 'application/json');
      if (route.apiKey.isNotEmpty) {
        upstream.headers.set('Authorization', 'Bearer ${route.apiKey}');
      }
      // The relay sits behind Cloudflare which rejects some default agents.
      upstream.headers.set('User-Agent', 'curl/8.5.0');
      final forwarded = <String>[
        'openai-beta',
        'session_id',
        'x-codex-turn-metadata',
        'x-codex-beta-features',
        'x-client-request-id',
        'originator',
      ];
      for (final name in forwarded) {
        final value = request.headers.value(name);
        if (value != null && value.isNotEmpty) upstream.headers.set(name, value);
      }
      final encoded = utf8.encode(upstreamBody);
      upstream.contentLength = encoded.length;
      upstream.add(encoded);
    } catch (e) {
      client.close(force: true);
      ctx.errorText.write('无法连接上游：$e');
      ctx.traffic?.error = '无法连接上游：$e';
      await _complete(ctx, HttpStatus.badGateway, false, '无法连接上游：$e');
      await _sendJson(request.response, HttpStatus.badGateway, {
        'error': {'message': '无法连接上游：$e', 'type': 'proxy_upstream_error'},
      });
      return;
    }

    HttpClientResponse upstreamResponse;
    try {
      upstreamResponse = await upstream.close();
    } catch (e) {
      client.close(force: true);
      ctx.errorText.write('上游请求失败：$e');
      ctx.traffic?.error = '上游请求失败：$e';
      await _complete(ctx, HttpStatus.badGateway, false, '上游请求失败：$e');
      await _sendJson(request.response, HttpStatus.badGateway, {
        'error': {'message': '上游请求失败：$e', 'type': 'proxy_upstream_error'},
      });
      return;
    }

    final status = upstreamResponse.statusCode;
    final contentType = upstreamResponse.headers.value('content-type') ?? '';
    final isSse = contentType.toLowerCase().contains('text/event-stream');

    final clientResponse = request.response;
    clientResponse.statusCode = status;
    if (contentType.isNotEmpty) {
      clientResponse.headers.set('Content-Type', contentType);
    }
    if (isSse) {
      clientResponse.headers.set('Cache-Control', 'no-cache');
      clientResponse.bufferOutput = false;
    }

    if (isSse || stream) {
      // Relay the stream chunk by chunk; parse each SSE `data:` line for usage.
      await _pipeStream(upstreamResponse, clientResponse, ctx, status);
    } else {
      await _relayBuffered(upstreamResponse, clientResponse, ctx, status);
    }
    client.close(force: true);
  }

  Future<void> _relayBuffered(
    HttpClientResponse upstream,
    HttpResponse clientResponse,
    _PendingContext ctx,
    int status,
  ) async {
    try {
      final bytes = await _readAll(upstream);
      ctx.responseBytes = bytes.length;
      final text = utf8.decode(bytes, allowMalformed: true);
      final parsed = parseUsagePayload(text, preferSse: false);
      ctx.traffic
        ?..statusCode = status
        ..responseBytes = bytes.length
        ..responseBody = _prettyBody(text, isSse: false);
      clientResponse.add(bytes);
      await clientResponse.close();
      final ok = status >= 200 && status < 300;
      if (!ok) ctx.errorText.write(_extractErrorSnippet(text));
      await _complete(
        ctx,
        status,
        ok,
        ok ? '' : ctx.errorText.toString(),
        parsedOverride: parsed,
      );
    } catch (e) {
      ctx.errorText.write('$e');
      ctx.traffic?.error = '$e';
      try {
        clientResponse.add(utf8.encode(jsonEncode({
          'error': {'message': '代理转发失败：$e', 'type': 'proxy_relay_error'},
        })));
      } catch (_) {}
      try {
        await clientResponse.close();
      } catch (_) {}
      await _complete(ctx, status, false, ctx.errorText.toString());
    }
  }

  Future<void> _pipeStream(
    HttpClientResponse upstream,
    HttpResponse clientResponse,
    _PendingContext ctx,
    int status,
  ) async {
    final lineBuffer = StringBuffer();
    ParsedUsage parsed = ParsedUsage.zero;

    void consumeLine(String line) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith(':')) return;
      if (!trimmed.startsWith('data:')) return;
      final data = trimmed.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') return;
      final usage = parseUsageEventData(data);
      if (usage != null) parsed = usage;
    }

    try {
      final traffic = ctx.traffic;
      traffic?.statusCode = status;
      final buffer = StringBuffer();
      await for (final chunk in upstream) {
        ctx.responseBytes += chunk.length;
        try {
          clientResponse.add(chunk);
          await clientResponse.flush();
        } catch (_) {
          // Client closed the connection; keep draining the upstream so the
          // usage event still arrives for accounting.
        }
        final text = utf8.decode(chunk, allowMalformed: true);
        if (traffic != null &&
            buffer.length < maxCapturedBodyChars) {
          buffer.write(text);
          traffic.responseBody = buffer.toString();
          traffic.responseBytes = ctx.responseBytes;
          onTraffic?.call(traffic);
        }
        lineBuffer.write(text);
        final buf = lineBuffer.toString();
        final lastBreak = buf.lastIndexOf('\n');
        if (lastBreak >= 0) {
          final complete = buf.substring(0, lastBreak);
          lineBuffer
            ..clear()
            ..write(buf.substring(lastBreak + 1));
          for (final line in complete.split('\n')) {
            consumeLine(line);
          }
        }
      }
      if (lineBuffer.isNotEmpty) consumeLine(lineBuffer.toString());
      if (traffic != null && buffer.length >= maxCapturedBodyChars) {
        traffic.responseBody = '${buffer.toString()}\n…（已截断，仅保留前 $maxCapturedBodyChars 字符）';
      }
      try {
        await clientResponse.close();
      } catch (_) {}
      final ok = status >= 200 && status < 300;
      if (!ok) ctx.errorText.write('HTTP $status');
      await _complete(
        ctx,
        status,
        ok,
        ok ? '' : ctx.errorText.toString(),
        parsedOverride: parsed,
      );
    } catch (e) {
      ctx.errorText.write('$e');
      ctx.traffic?.error = '$e';
      try {
        await clientResponse.close();
      } catch (_) {}
      await _complete(
        ctx,
        status,
        false,
        ctx.errorText.toString(),
        parsedOverride: parsed,
      );
    }
  }

  /// Records a request rejected before routing (401/404) so it shows up in the
  /// message log; such requests never carry token usage.
  Future<void> _recordRejected(
    HttpRequest request,
    int status,
    String message,
  ) async {
    final path = request.uri.path;
    final entry = ProxyTrafficEntry(
      id: ++_trafficSeq,
      at: DateTime.now(),
      method: request.method,
      endpoint: path,
      model: '',
      providerId: '',
      upstreamUrl: '',
      stream: false,
      requestBody: '',
      statusCode: status,
      durationMs: 0,
      error: message,
      unauthorized: status == HttpStatus.unauthorized,
    );
    _traffic.insert(0, entry);
    while (_traffic.length > maxTrafficEntries) {
      _traffic.removeLast();
    }
    onTraffic?.call(entry);
    onRequest?.call(ProxyRequestLog(
      at: entry.at,
      model: '',
      providerId: '',
      endpoint: path,
      stream: false,
      statusCode: status,
      success: false,
      durationMs: 0,
      error: message,
    ));
  }

  bool _isAuthorized(HttpRequest request) {    final header = request.headers.value('authorization') ?? '';
    final trimmed = header.trim();
    if (trimmed.length < 7) return false;
    if (trimmed.substring(0, 7).toLowerCase() != 'bearer ') return false;
    return _constantTimeEquals(
      trimmed.substring(7).trim(),
      _accessKey,
    );
  }

  static bool _constantTimeEquals(String a, String b) {
    final x = utf8.encode(a);
    final y = utf8.encode(b);
    var diff = x.length ^ y.length;
    final n = x.length > y.length ? x.length : y.length;
    for (var i = 0; i < n; i++) {
      final xb = i < x.length ? x[i] : 0;
      final yb = i < y.length ? y[i] : 0;
      diff |= xb ^ yb;
    }
    return diff == 0;
  }

  ProxyRoute? _resolveRoute(String model, Map<String, dynamic> payload) {
    final requested = model.trim();
    if (requested.isEmpty) return _fallbackRoute(emptyModel: true);
    final exact = _findRoute(requested);
    if (exact != null) return exact;
    // Some relays append a date suffix (e.g. "deepseek-v4.1-flash-1214") when
    // they echo the model back. Route the longest configured prefix match so
    // the request still lands on the right upstream + key.
    final lower = requested.toLowerCase();
    ProxyRoute? prefix;
    for (final r in _routes) {
      final key = r.model.toLowerCase();
      if (key.isNotEmpty && lower.startsWith(key) && lower.length > key.length) {
        if (prefix == null || r.model.length > prefix.model.length) {
          prefix = r;
        }
      }
    }
    if (prefix != null) return prefix;
    return _fallbackRoute(emptyModel: false, requested: requested);
  }

  /// Last resort when no saved preset matches the request's model: use the
  /// model configured in config.toml (or the first saved route) so the call
  /// goes through instead of failing with "模型不可用". The upstream body
  /// always carries the configured model name.
  ProxyRoute? _fallbackRoute({required bool emptyModel, String requested = ''}) {
    final preferred = _defaultModel.isNotEmpty
        ? _findRoute(_defaultModel)
        : null;
    final fallback = preferred ?? (_routes.isEmpty ? null : _routes.first);
    if (fallback == null) return null;
    return ProxyRoute(
      model: preferred != null ? preferred.model : fallback.model,
      providerId: fallback.providerId,
      baseUrl: fallback.baseUrl,
      apiKey: fallback.apiKey,
      wireApi: fallback.wireApi,
    );
  }

  /// Whether [model] is served by an exact saved route (for UI hints).
  bool hasRouteFor(String model) => _findRoute(model.trim()) != null;

  void _beginTraffic(
    _PendingContext ctx, {
    required String method,
    required String endpoint,
    required String requestBody,
    required String upstreamUrl,
  }) {
    final entry = ProxyTrafficEntry(
      id: ++_trafficSeq,
      at: ctx.startedAt,
      method: method,
      endpoint: endpoint,
      model: ctx.requestedModel.isEmpty ? ctx.route.model : ctx.requestedModel,
      providerId: ctx.route.providerId,
      upstreamUrl: upstreamUrl,
      stream: ctx.stream,
      requestBody: requestBody,
      requestBytes: ctx.requestBytes,
    );
    ctx.traffic = entry;
    entry.note = ctx.routeNote;
    _traffic.insert(0, entry);
    while (_traffic.length > maxTrafficEntries) {
      _traffic.removeLast();
    }
    onTraffic?.call(entry);
  }

  static String _prettyJson(Map<String, dynamic> payload) {
    try {
      return const JsonEncoder.withIndent('  ').convert(payload);
    } catch (_) {
      return payload.toString();
    }
  }

  static String _prettyBody(String text, {required bool isSse}) {
    if (isSse) {
      final trimmed = text.length > maxCapturedBodyChars
          ? text.substring(0, maxCapturedBodyChars)
          : text;
      return trimmed;
    }
    try {
      final decoded = jsonDecode(text);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return text;
    }
  }

  ProxyRoute? _findRoute(String model) {
    for (final r in _routes) {
      if (r.model == model) return r;
    }
    return null;
  }

  String _rewriteModel(Map<String, dynamic> payload, ProxyRoute route) {
    final copy = Map<String, dynamic>.from(payload);
    copy['model'] = route.model;
    return jsonEncode(copy);
  }

  /// Model that actually reaches the upstream for [requested]: exact route
  /// model, prefix-matched route model, or the fallback default model.
  String effectiveUpstreamModel(String requested) {
    final r = _resolveRoute(requested, const {});
    return r?.model ?? '';
  }

  Future<void> _complete(
    _PendingContext ctx,
    int status,
    bool ok,
    String error, {
    ParsedUsage? parsedOverride,
  }) async {
    ctx.stopwatch.stop();
    final parsed = parsedOverride ?? ParsedUsage.zero;
    final traffic = ctx.traffic;
    if (traffic != null) {
      traffic.statusCode ??= status;
      traffic.durationMs = ctx.stopwatch.elapsedMilliseconds;
      if (error.isNotEmpty && traffic.error.isEmpty) {
        traffic.error = error.length > 500 ? error.substring(0, 500) : error;
      }
      if (traffic.responseBody.isEmpty && ctx.responseBytes > 0) {
        traffic.responseBytes = ctx.responseBytes;
      }
    }
    final entry = ProxyRequestLog(
      at: ctx.startedAt,
      model: ctx.route.model,
      providerId: ctx.route.providerId,
      endpoint: ctx.endpoint,
      stream: ctx.stream,
      statusCode: status,
      success: ok,
      durationMs: ctx.stopwatch.elapsedMilliseconds,
      parsed: parsed,
      error: error.length > 500 ? error.substring(0, 500) : error,
      requestBytes: ctx.requestBytes,
      responseBytes: ctx.responseBytes,
    );
    onRequest?.call(entry);
    if (traffic != null) onTraffic?.call(traffic);
    final callback = onUsage;
    if (callback != null) {
      try {
        await callback(entry);
      } catch (e) {
        log?.call('usage callback error: $e');
      }
    }
  }

  Future<void> _handleModels(HttpRequest request) async {
    final models = _routes
        .map((r) => {
              'id': r.model,
              'object': 'model',
              'owned_by': r.providerId,
            })
        .toList();
    await _sendJson(request.response, HttpStatus.ok, {
      'object': 'list',
      'data': models,
    });
  }

  static Future<void> _sendJson(
    HttpResponse response,
    int status,
    Map<String, Object?> body,
  ) async {
    try {
      response.statusCode = status;
      response.headers.set('Content-Type', 'application/json; charset=utf-8');
      response.add(utf8.encode(jsonEncode(body)));
      await response.close();
    } catch (_) {}
  }

  static Future<Uint8List> _readAll(Stream<List<int>> stream) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  static String _extractErrorSnippet(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return compact.length > 300 ? compact.substring(0, 300) : compact;
  }

  /// Parses a `data:` payload from a Responses/Chat SSE event and returns usage
  /// if the event carries it.
  static ParsedUsage? parseUsageEventData(String data) {
    Object? decoded;
    try {
      decoded = jsonDecode(data);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final type = '${decoded['type'] ?? ''}';
    final response = decoded['response'];
    if (response is Map) {
      final usage = response['usage'] ?? decoded['usage'];
      final parsed = parseUsageMap(usage);
      if (parsed != null) {
        return ParsedUsage(
          inputTokens: parsed.inputTokens,
          cachedInputTokens: parsed.cachedInputTokens,
          outputTokens: parsed.outputTokens,
          reasoningOutputTokens: parsed.reasoningOutputTokens,
          totalTokens: parsed.totalTokens,
          terminalEvent: type,
        );
      }
    }
    final usage = decoded['usage'];
    if (usage is Map) {
      final parsed = parseUsageMap(usage);
      if (parsed != null) {
        return ParsedUsage(
          inputTokens: parsed.inputTokens,
          cachedInputTokens: parsed.cachedInputTokens,
          outputTokens: parsed.outputTokens,
          reasoningOutputTokens: parsed.reasoningOutputTokens,
          totalTokens: parsed.totalTokens,
          terminalEvent: type,
        );
      }
    }
    return null;
  }

  /// Parses a whole SSE stream or JSON body (last usage wins).
  static ParsedUsage parseUsagePayload(String text, {bool preferSse = true}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return ParsedUsage.zero;
    if (!preferSse || !trimmed.contains('data:')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          final response = decoded['response'];
          if (response is Map) {
            final parsed = parseUsageMap(response['usage']);
            if (parsed != null) {
              return ParsedUsage(
                inputTokens: parsed.inputTokens,
                cachedInputTokens: parsed.cachedInputTokens,
                outputTokens: parsed.outputTokens,
                reasoningOutputTokens: parsed.reasoningOutputTokens,
                totalTokens: parsed.totalTokens,
                terminalEvent: '${decoded['type'] ?? ''}',
              );
            }
          }
          final parsed = parseUsageMap(decoded['usage']);
          if (parsed != null) {
            return ParsedUsage(
              inputTokens: parsed.inputTokens,
              cachedInputTokens: parsed.cachedInputTokens,
              outputTokens: parsed.outputTokens,
              reasoningOutputTokens: parsed.reasoningOutputTokens,
              totalTokens: parsed.totalTokens,
              terminalEvent: '${decoded['type'] ?? ''}',
            );
          }
        }
      } catch (_) {}
    }
    ParsedUsage result = ParsedUsage.zero;
    for (final line in trimmed.split('\n')) {
      final t = line.trim();
      if (!t.startsWith('data:')) continue;
      final usage = parseUsageEventData(t.substring(5).trim());
      if (usage != null) result = usage;
    }
    return result;
  }

  /// Normalizes Responses API and Chat Completions usage objects.
  static ParsedUsage? parseUsageMap(Object? usage) {
    if (usage is! Map) return null;
    int asInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value) ?? 0;
      return 0;
    }

    // Some relays nest the real usage under `billing_usage.openai_usage`.
    Map? primary = usage;
    final billing = usage['billing_usage'];
    if (billing is Map) {
      final nested = billing['openai_usage'];
      if (nested is Map) {
        primary = nested;
      }
    }

    final input = asInt(primary['input_tokens']) != 0
        ? asInt(primary['input_tokens'])
        : asInt(primary['prompt_tokens']);
    final output = asInt(primary['output_tokens']) != 0
        ? asInt(primary['output_tokens'])
        : asInt(primary['completion_tokens']);
    int total = asInt(primary['total_tokens']);
    if (total == 0) total = input + output;

    var cached = 0;
    final inDetails = primary['input_tokens_details'] ?? primary['prompt_tokens_details'];
    if (inDetails is Map) {
      cached = asInt(inDetails['cached_tokens']);
    }
    var reasoning = 0;
    final outDetails =
        primary['output_tokens_details'] ?? primary['completion_tokens_details'];
    if (outDetails is Map) {
      reasoning = asInt(outDetails['reasoning_tokens']);
    }

    if (input == 0 && output == 0 && total == 0 && cached == 0 && reasoning == 0) {
      return null;
    }
    return ParsedUsage(
      inputTokens: input,
      cachedInputTokens: cached,
      outputTokens: output,
      reasoningOutputTokens: reasoning,
      totalTokens: total,
    );
  }
}
