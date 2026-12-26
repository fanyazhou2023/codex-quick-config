/// One live traffic record captured by the local proxy: request, upstream
/// response and (for SSE) the streamed events.
class ProxyTrafficEntry {
  ProxyTrafficEntry({
    required this.id,
    required this.at,
    required this.method,
    required this.endpoint,
    required this.model,
    required this.providerId,
    required this.upstreamUrl,
    required this.stream,
    required this.requestBody,
    this.statusCode,
    this.durationMs,
    this.responseBody = '',
    this.error = '',
    this.note = '',
    this.unauthorized = false,
    this.requestBytes = 0,
    this.responseBytes = 0,
  });

  final int id;
  final DateTime at;
  final String method;
  final String endpoint;
  final String model;
  final String providerId;
  final String upstreamUrl;
  final bool stream;

  /// Pretty-printed JSON of the request body (or raw text when not JSON).
  final String requestBody;

  int? statusCode;
  int? durationMs;
  String responseBody;
  String error;

  /// Routing remark, e.g. when the model wasn't a saved preset and the request
  /// was forwarded with the default model instead.
  String note;

  /// True when the request was rejected before reaching any upstream (e.g.
  /// missing/invalid access key). No token usage is recorded for these.
  final bool unauthorized;
  final int requestBytes;
  int responseBytes;

  bool get finished => statusCode != null || error.isNotEmpty;
  bool get success => finished && error.isEmpty &&
      (statusCode ?? 0) >= 200 && (statusCode ?? 0) < 300;

  /// Short response excerpt for list rows.
  String get summary {
    if (error.isNotEmpty) return error;
    final compact = responseBody.replaceAll(RegExp(r'\s+'), ' ').trim();
    return compact.length > 160 ? '${compact.substring(0, 160)}…' : compact;
  }

  void updateResponse(String body, {int? status, int? duration}) {
    if (status != null) statusCode = status;
    if (duration != null) durationMs = duration;
    responseBody = body;
  }
}
