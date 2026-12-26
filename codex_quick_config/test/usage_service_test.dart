import 'dart:io';

import 'package:codex_quick_config/models/custom_model.dart';
import 'package:codex_quick_config/models/token_usage.dart';
import 'package:codex_quick_config/services/database_service.dart';
import 'package:codex_quick_config/services/usage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

TokenUsageRecord _rec({
  required String model,
  required DateTime at,
  int input = 100,
  int cached = 0,
  int output = 50,
  int reasoning = 0,
  int total = 150,
  bool success = true,
}) {
  return TokenUsageRecord(
    createdAt: at,
    model: model,
    providerId: 'prov_$model',
    inputTokens: input,
    cachedInputTokens: cached,
    outputTokens: output,
    reasoningOutputTokens: reasoning,
    totalTokens: total,
    success: success,
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('summarize aggregates total, per-model and per-day buckets', () {
    final now = DateTime(2026, 12, 25, 12);
    final records = [
      _rec(model: 'gpt-a', at: now, input: 100, cached: 20, output: 40, total: 140),
      _rec(model: 'gpt-a', at: now, input: 50, cached: 0, output: 10, total: 60),
      _rec(model: 'deepseek-b', at: now.subtract(const Duration(days: 1)),
          input: 200, output: 100, total: 300, reasoning: 30),
      _rec(model: 'deepseek-b', at: now.subtract(const Duration(days: 1)),
          input: 0, output: 0, total: 0, success: false),
    ];

    final summary = UsageService.summarize(
      records,
      models: const [
        CustomModel(name: 'GPT 6.1', model: 'gpt-a', providerId: 'p1'),
        CustomModel(name: 'DeepSeek', model: 'deepseek-b', providerId: 'p2'),
      ],
      days: 7,
      now: now,
    );

    expect(summary.total.requests, 4);
    expect(summary.total.failed, 1);
    expect(summary.total.inputTokens, 350);
    expect(summary.total.cachedInputTokens, 20);
    expect(summary.total.freshInputTokens, 330);
    expect(summary.total.outputTokens, 150);
    expect(summary.total.reasoningOutputTokens, 30);
    expect(summary.total.totalTokens, 500);

    expect(summary.byModel.length, 2);
    // deepseek-b has more total tokens so sorts first.
    expect(summary.byModel[0].key, 'deepseek-b');
    expect(summary.byModel[0].label, 'DeepSeek');
    expect(summary.byModel[0].totalTokens, 300);
    expect(summary.byModel[0].failed, 1);
    expect(summary.byModel[1].key, 'gpt-a');
    expect(summary.byModel[1].label, 'GPT 6.1');
    expect(summary.byModel[1].requests, 2);
    expect(summary.byModel[1].totalTokens, 200);

    // 7-day axis ends today; yesterday's bucket holds deepseek-b.
    expect(summary.byDay.length, 7);
    expect(summary.byDay.last.key, '2026-12-25');
    expect(summary.byDay.last.totalTokens, 200);
    expect(summary.byDay[5].key, '2026-12-24');
    expect(summary.byDay[5].totalTokens, 300);
    expect(summary.byDay.first.totalTokens, 0);
  });

  test('summary for only today has a single populated day', () {
    final now = DateTime(2026, 12, 25, 9);
    final summary = UsageService.summarize(
      [_rec(model: 'm', at: now)],
      days: 1,
      now: now,
    );
    expect(summary.byDay.length, 1);
    expect(summary.byDay.single.totalTokens, 150);
  });

  test('formatCount adds thousands separators', () {
    expect(UsageService.formatCount(0), '0');
    expect(UsageService.formatCount(999), '999');
    expect(UsageService.formatCount(1000), '1,000');
    expect(UsageService.formatCount(1234567), '1,234,567');
    expect(UsageService.formatCompact(950), '950');
    expect(UsageService.formatCompact(1234), '1.23K');
    expect(UsageService.formatCompact(1234567), '1.23M');
  });

  test('filterByRange drops old records', () {
    final now = DateTime(2026, 12, 25, 12);
    final records = [
      _rec(model: 'm', at: now),
      _rec(model: 'm', at: now.subtract(const Duration(days: 10))),
      _rec(model: 'm', at: now.subtract(const Duration(days: 2))),
    ];
    expect(UsageService.filterByRange(records, days: 7, now: now).length, 2);
    expect(UsageService.filterByRange(records, days: 30, now: now).length, 3);
    expect(UsageService.filterByRange(records, days: 0, now: now).length, 3);
  });

  test('database persists usage records and upgrades v1 schema', () async {
    final dir = Directory.systemTemp.createTempSync('qcc_usage_db');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final dbPath = p.join(dir.path, 'app.db');

    // Simulate a v1 database without the token_usage table.
    final legacy = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE custom_models (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              model TEXT NOT NULL,
              provider_id TEXT NOT NULL,
              provider_name TEXT NOT NULL DEFAULT '',
              base_url TEXT NOT NULL DEFAULT '',
              wire_api TEXT NOT NULL DEFAULT 'responses',
              api_key TEXT NOT NULL DEFAULT '',
              reasoning_effort TEXT NOT NULL DEFAULT '',
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)
          ''');
        },
      ),
    );
    await legacy.close();

    final db = await DatabaseService.open(pathOverride: dbPath);
    addTearDown(() async => db.close());

    final now = DateTime.now();
    await db.insertUsage(_rec(model: 'gpt-a', at: now, total: 140));
    await db.insertUsage(
        _rec(model: 'gpt-a', at: now.subtract(const Duration(days: 2)), total: 60));
    await db.insertUsage(_rec(model: 'deepseek-b', at: now, total: 300));

    final all = await db.listUsage();
    expect(all.length, 3);
    final onlyModel = await db.listUsage(model: 'gpt-a');
    expect(onlyModel.length, 2);
    expect(onlyModel.every((r) => r.model == 'gpt-a'), isTrue);
    final recent = await db.listUsage(since: now.subtract(const Duration(days: 1)));
    expect(recent.length, 2);
    // newest first
    expect(recent.first.createdAt.isAfter(recent.last.createdAt) ||
        recent.first.createdAt == recent.last.createdAt, isTrue);

    expect(await db.clearUsage(), 3);
    expect((await db.listUsage()).isEmpty, isTrue);
  });
}
