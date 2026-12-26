import 'package:flutter/foundation.dart';

import '../models/custom_model.dart';
import '../models/token_usage.dart';
import 'database_service.dart';

/// Computes dashboard aggregates from the `token_usage` table.
class UsageService {
  UsageService._();

  static String dayKey(DateTime t) {
    final local = t.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }

  static UsageSummary summarize(
    List<TokenUsageRecord> records, {
    List<CustomModel> models = const [],
    int days = 14,
    DateTime? now,
  }) {
    final labels = <String, String>{};
    for (final m in models) {
      final key = m.model.trim();
      if (key.isNotEmpty) labels[key] = m.name.trim().isEmpty ? key : m.name.trim();
    }

    final total = UsageBucket(key: '__total__', label: '合计');
    final modelBuckets = <String, UsageBucket>{};
    final dayBuckets = <String, UsageBucket>{};
    final today = now ?? DateTime.now();

    for (final r in records) {
      total.add(r);
      final modelKey = r.model.trim().isEmpty ? '(未知模型)' : r.model.trim();
      final mb = modelBuckets.putIfAbsent(
        modelKey,
        () => UsageBucket(
          key: modelKey,
          label: labels[modelKey] ?? modelKey,
        ),
      );
      mb.add(r);

      final dk = dayKey(r.createdAt);
      final db = dayBuckets.putIfAbsent(
        dk,
        () => UsageBucket(key: dk, label: dk),
      );
      db.add(r);
    }

    // Fill the recent days so the chart keeps a stable axis.
    final resultDays = <UsageBucket>[];
    final anchor = DateTime(today.year, today.month, today.day);
    for (var i = days - 1; i >= 0; i--) {
      final d = anchor.subtract(Duration(days: i));
      final key = dayKey(d);
      resultDays.add(dayBuckets[key] ?? UsageBucket(key: key, label: key));
    }

    final byModel = modelBuckets.values.toList()
      ..sort((a, b) => b.totalTokens.compareTo(a.totalTokens));

    return UsageSummary(
      total: total,
      byModel: byModel,
      byDay: resultDays,
    );
  }

  /// Recent per-request rows, newest first.
  static List<TokenUsageRecord> filterByRange(
    List<TokenUsageRecord> records, {
    required int days,
    DateTime? now,
  }) {
    if (days <= 0) return records;
    final anchor = (now ?? DateTime.now()).subtract(Duration(days: days));
    return records.where((r) => !r.createdAt.isBefore(anchor)).toList();
  }

  /// Formats a token count with thousands separators.
  static String formatCount(int value) {
    final s = value.abs().toString();
    final out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
      out.write(s[i]);
    }
    return value < 0 ? '-$out' : out.toString();
  }

  static String formatCompact(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(value >= 10000000 ? 1 : 2)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(value >= 10000 ? 1 : 2)}K';
    }
    return '$value';
  }
}

/// ChangeNotifier-friendly snapshot used by the dashboard.
class UsageSnapshot {
  const UsageSnapshot({
    required this.records,
    required this.summary,
    required this.rangeDays,
  });

  final List<TokenUsageRecord> records;
  final UsageSummary summary;
  final int rangeDays;
}

Future<UsageSnapshot> loadUsageSnapshot(
  DatabaseService db, {
  required int rangeDays,
  List<CustomModel> models = const [],
  DateTime? now,
}) async {
  final since = rangeDays > 0
      ? (now ?? DateTime.now()).subtract(Duration(days: rangeDays))
      : null;
  final records = await db.listUsage(since: since, limit: 5000);
  final summary = UsageService.summarize(
    records,
    models: models,
    days: rangeDays > 0 ? rangeDays : 14,
    now: now,
  );
  return UsageSnapshot(records: records, summary: summary, rangeDays: rangeDays);
}

void debugLogUsage(String message) {
  if (kDebugMode) debugPrint('[usage] $message');
}
