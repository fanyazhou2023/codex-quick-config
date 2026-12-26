import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Result of a connectivity probe against an OpenAI-compatible endpoint.
class ConnectionTestResult {
  ConnectionTestResult({
    required this.ok,
    required this.title,
    required this.detail,
    this.latencyMs,
    this.endpoint,
    this.statusCode,
    this.snippet,
  });

  final bool ok;
  final String title;
  final String detail;
  final int? latencyMs;
  final String? endpoint;
  final int? statusCode;

  /// Short excerpt of the response/error body to help diagnose failures.
  final String? snippet;

  String get summary {
    final parts = <String>[];
    if (latencyMs != null) parts.add('${latencyMs}ms');
    if (statusCode != null) parts.add('HTTP $statusCode');
    if (parts.isEmpty) return detail;
    return '$detail（${parts.join(' · ')}）';
  }
}

/// Sends a minimal request to verify URL, API key and model id before the
/// model is written into config.toml.
class ConnectionTester {
  static const int _maxBodyChars = 600;

  static Future<ConnectionTestResult> test({
    required String baseUrl,
    required String model,
    required String wireApi,
    required String apiKey,
    String providerId = '',
    String providerName = '',
    String reasoningEffort = '',
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final trimmedBase = baseUrl.trim();
    final trimmedModel = model.trim();

    if (trimmedModel.isEmpty) {
      return ConnectionTestResult(ok: false, title: '缺少模型 ID', detail: '请先填写模型 ID');
    }

    if (trimmedBase.isEmpty) {
      if (providerId.trim() == 'openai') {
        return ConnectionTestResult(
          ok: false,
          title: '无法测试',
          detail: '内置 openai 服务商使用 Codex 登录态，请在 Codex 中验证；如自备中转请填写 Base URL 与 API Key',
        );
      }
      return ConnectionTestResult(ok: false, title: '缺少 Base URL', detail: '请填写以 http:// 或 https:// 开头的地址');
    }

    final uri = Uri.tryParse(trimmedBase);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https')) || uri.host.isEmpty) {
      return ConnectionTestResult(ok: false, title: 'Base URL 无效', detail: '需以 http:// 或 https:// 开头，例如 https://aiapix.cn/v1');
    }

    final normalizedBase = trimmedBase.endsWith('/')
        ? trimmedBase.substring(0, trimmedBase.length - 1)
        : trimmedBase;
    final useResponses = wireApi.trim() == 'responses';
    final endpoint = useResponses
        ? '$normalizedBase/responses'
        : '$normalizedBase/chat/completions';

    final body = useResponses
        ? <String, Object?>{
            'model': trimmedModel,
            'input': 'ping',
            'max_output_tokens': 16,
            'stream': false,
          }
        : <String, Object?>{
            'model': trimmedModel,
            'messages': [
              {'role': 'user', 'content': 'ping'},
            ],
            'max_tokens': 16,
            'stream': false,
          };

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (apiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${apiKey.trim()}';
    }

    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = timeout;
    final stopwatch = Stopwatch()..start();
    try {
      final request = await client.postUrl(Uri.parse(endpoint)).timeout(timeout);
      headers.forEach(request.headers.set);
      final payload = utf8.encode(jsonEncode(body));
      request.contentLength = payload.length;
      request.add(payload);

      final response = await request.close().timeout(timeout);
      final text = await response.transform(utf8.decoder).join().timeout(timeout);
      stopwatch.stop();

      final status = response.statusCode;
      final snippet = _snippet(text);
      final parsed = _tryDecode(text);

      if (status >= 200 && status < 300) {
        final apiError = _extractApiError(parsed);
        if (apiError != null) {
          return ConnectionTestResult(
            ok: false,
            title: '连接成功，但接口返回错误',
            detail: apiError,
            latencyMs: stopwatch.elapsedMilliseconds,
            endpoint: endpoint,
            statusCode: status,
            snippet: snippet,
          );
        }
        final reply = _extractReply(parsed);
        final detail = reply == null || reply.isEmpty
            ? '连接正常，模型已响应'
            : '连接正常，模型已响应：${_snippet(reply, 80)}';
        return ConnectionTestResult(
          ok: true,
          title: '连接成功',
          detail: detail,
          latencyMs: stopwatch.elapsedMilliseconds,
          endpoint: endpoint,
          statusCode: status,
          snippet: snippet,
        );
      }

      final apiError = _extractApiError(parsed);
      final reason = apiError ?? _snippet(text, 200);
      return ConnectionTestResult(
        ok: false,
        title: _titleForStatus(status),
        detail: reason.isEmpty ? '服务端返回 HTTP $status' : reason,
        latencyMs: stopwatch.elapsedMilliseconds,
        endpoint: endpoint,
        statusCode: status,
        snippet: snippet,
      );
    } on TimeoutException {
      stopwatch.stop();
      return ConnectionTestResult(
        ok: false,
        title: '连接超时',
        detail: '超过 ${timeout.inSeconds} 秒未收到响应，请检查网络或 Base URL',
        latencyMs: stopwatch.elapsedMilliseconds,
        endpoint: endpoint,
      );
    } on HandshakeException catch (e) {
      stopwatch.stop();
      return ConnectionTestResult(
        ok: false,
        title: 'TLS 握手失败',
        detail: e.message,
        latencyMs: stopwatch.elapsedMilliseconds,
        endpoint: endpoint,
      );
    } on SocketException catch (e) {
      stopwatch.stop();
      final message = e.message.trim();
      return ConnectionTestResult(
        ok: false,
        title: '无法连接服务器',
        detail: message.isEmpty ? '请检查 Base URL 与网络' : message,
        latencyMs: stopwatch.elapsedMilliseconds,
        endpoint: endpoint,
      );
    } on HttpException catch (e) {
      stopwatch.stop();
      return ConnectionTestResult(
        ok: false,
        title: 'HTTP 请求失败',
        detail: e.message,
        latencyMs: stopwatch.elapsedMilliseconds,
        endpoint: endpoint,
      );
    } catch (e) {
      stopwatch.stop();
      return ConnectionTestResult(
        ok: false,
        title: '测试失败',
        detail: '$e',
        latencyMs: stopwatch.elapsedMilliseconds,
        endpoint: endpoint,
      );
    } finally {
      client.close(force: true);
    }
  }

  static String _titleForStatus(int status) {
    switch (status) {
      case 400:
        return '请求被拒绝（HTTP 400）';
      case 401:
        return '认证失败（HTTP 401）';
      case 403:
        return '无权限或分组不可用（HTTP 403）';
      case 404:
        return '接口不存在（HTTP 404）';
      case 429:
        return '请求过于频繁或额度不足（HTTP 429）';
      default:
        if (status >= 500) return '服务端错误（HTTP $status）';
        return '请求失败（HTTP $status）';
    }
  }

  static Object? _tryDecode(String text) {
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  static String? _extractApiError(Object? parsed) {
    if (parsed is! Map) return null;
    final error = parsed['error'];
    if (error is Map) {
      final message = error['message'];
      final code = error['code'] ?? error['type'];
      if (message != null && '$message'.trim().isNotEmpty) {
        return code == null ? '$message' : '$message（$code）';
      }
      if (code != null) return '$code';
      return error.toString();
    }
    if (error is String && error.trim().isNotEmpty) {
      final message = parsed['message'];
      if (message is String && message.trim().isNotEmpty) {
        return '${message.trim()}（${error.trim()}）';
      }
      return error;
    }
    final message = parsed['message'];
    if (message is String && message.trim().isNotEmpty && parsed['choices'] == null) {
      return message;
    }
    return null;
  }

  static String? _extractReply(Object? parsed) {
    if (parsed is! Map) return null;
    // Chat Completions shape.
    final choices = parsed['choices'];
    if (choices is List && choices.isNotEmpty) {
      final first = choices.first;
      if (first is Map) {
        final message = first['message'];
        if (message is Map) {
          final content = message['content'];
          if (content is String) return content.trim();
          if (content is List) return _textFromParts(content);
        }
        final delta = first['delta'];
        if (delta is Map && delta['content'] is String) {
          return (delta['content'] as String).trim();
        }
      }
    }
    // Responses API shape.
    final outputText = parsed['output_text'];
    if (outputText is String && outputText.trim().isNotEmpty) {
      return outputText.trim();
    }
    final output = parsed['output'];
    if (output is List) {
      final buffer = StringBuffer();
      for (final item in output) {
        if (item is Map) {
          final content = item['content'];
          if (content is List) {
            final text = _textFromParts(content);
            if (text.isNotEmpty) buffer.write(text);
          }
        }
      }
      final combined = buffer.toString().trim();
      if (combined.isNotEmpty) return combined;
    }
    return null;
  }

  static String _textFromParts(List<dynamic> parts) {
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is Map) {
        final text = part['text'];
        if (text is String) buffer.write(text);
      } else if (part is String) {
        buffer.write(part);
      }
    }
    return buffer.toString().trim();
  }

  static String _snippet(String text, [int limit = _maxBodyChars]) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= limit) return compact;
    return '${compact.substring(0, limit)}…';
  }
}
