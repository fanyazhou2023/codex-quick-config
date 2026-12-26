/// One proxied request's token accounting.
class TokenUsageRecord {
  const TokenUsageRecord({
    this.id,
    required this.createdAt,
    required this.model,
    required this.providerId,
    this.endpoint = '/responses',
    this.stream = true,
    this.inputTokens = 0,
    this.cachedInputTokens = 0,
    this.outputTokens = 0,
    this.reasoningOutputTokens = 0,
    this.totalTokens = 0,
    this.durationMs = 0,
    this.statusCode = 0,
    this.success = true,
    this.error = '',
  });

  final int? id;
  final DateTime createdAt;
  final String model;
  final String providerId;
  final String endpoint;
  final bool stream;
  final int inputTokens;

  /// Input tokens served from the provider's prompt cache.
  final int cachedInputTokens;
  final int outputTokens;
  final int reasoningOutputTokens;
  final int totalTokens;
  final int durationMs;
  final int statusCode;
  final bool success;
  final String error;

  int get billableInput => inputTokens < 0 ? 0 : inputTokens;
  int get billableOutput => outputTokens < 0 ? 0 : outputTokens;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'created_at': createdAt.toUtc().toIso8601String(),
        'model': model,
        'provider_id': providerId,
        'endpoint': endpoint,
        'stream': stream ? 1 : 0,
        'input_tokens': inputTokens,
        'cached_input_tokens': cachedInputTokens,
        'output_tokens': outputTokens,
        'reasoning_output_tokens': reasoningOutputTokens,
        'total_tokens': totalTokens,
        'duration_ms': durationMs,
        'status_code': statusCode,
        'success': success ? 1 : 0,
        'error': error,
      };

  factory TokenUsageRecord.fromMap(Map<String, Object?> map) {
    return TokenUsageRecord(
      id: map['id'] as int?,
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '')?.toLocal() ??
              DateTime.now(),
      model: (map['model'] as String?) ?? '',
      providerId: (map['provider_id'] as String?) ?? '',
      endpoint: (map['endpoint'] as String?) ?? '/responses',
      stream: (map['stream'] as int? ?? 1) == 1,
      inputTokens: (map['input_tokens'] as int?) ?? 0,
      cachedInputTokens: (map['cached_input_tokens'] as int?) ?? 0,
      outputTokens: (map['output_tokens'] as int?) ?? 0,
      reasoningOutputTokens: (map['reasoning_output_tokens'] as int?) ?? 0,
      totalTokens: (map['total_tokens'] as int?) ?? 0,
      durationMs: (map['duration_ms'] as int?) ?? 0,
      statusCode: (map['status_code'] as int?) ?? 0,
      success: (map['success'] as int? ?? 1) == 1,
      error: (map['error'] as String?) ?? '',
    );
  }
}

/// Aggregated totals for one model (or one day).
class UsageBucket {
  UsageBucket({
    required this.key,
    required this.label,
    this.requests = 0,
    this.failed = 0,
    this.inputTokens = 0,
    this.cachedInputTokens = 0,
    this.outputTokens = 0,
    this.reasoningOutputTokens = 0,
    this.totalTokens = 0,
  });

  final String key;
  final String label;
  int requests;
  int failed;
  int inputTokens;
  int cachedInputTokens;
  int outputTokens;
  int reasoningOutputTokens;
  int totalTokens;

  int get freshInputTokens =>
      inputTokens > cachedInputTokens ? inputTokens - cachedInputTokens : 0;

  void add(TokenUsageRecord r) {
    requests++;
    if (!r.success) failed++;
    inputTokens += r.billableInput;
    cachedInputTokens += r.cachedInputTokens;
    outputTokens += r.billableOutput;
    reasoningOutputTokens += r.reasoningOutputTokens;
    totalTokens += r.totalTokens;
  }
}

/// Aggregates usage rows for the dashboard.
class UsageSummary {
  UsageSummary({
    required this.total,
    required this.byModel,
    required this.byDay,
  });

  final UsageBucket total;
  final List<UsageBucket> byModel;
  final List<UsageBucket> byDay;
}
