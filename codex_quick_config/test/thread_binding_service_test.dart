import 'dart:io';

import 'package:codex_quick_config/models/custom_model.dart';
import 'package:codex_quick_config/services/thread_binding_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _stateSchema = '''
CREATE TABLE threads (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL DEFAULT '',
  model TEXT,
  model_provider TEXT NOT NULL,
  archived INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0
)
''';

Future<Database> _seedStateDb(String path, List<Map<String, Object?>> rows) async {
  final db = await databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await db.execute(_stateSchema);
  for (final row in rows) {
    await db.insert('threads', row);
  }
  return db;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qcc_thread_test');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('detects active threads whose pinned provider mismatches the model', () async {
    final configPath = p.join(dir.path, 'config.toml');
    final db = await _seedStateDb(p.join(dir.path, 'state_5.sqlite'), [
      {
        'id': 't-mismatch',
        'title': '查看计算机',
        'model': 'deepseek-v4.1-flash',
        'model_provider': 'Aiapix_gpt-6-sol',
        'archived': 0,
        'updated_at': 200,
      },
      {
        'id': 't-ok',
        'title': '已对齐',
        'model': 'gpt-6.1-sol',
        'model_provider': 'Aiapix_gpt-6-sol',
        'archived': 0,
        'updated_at': 100,
      },
      {
        'id': 't-archived',
        'title': '已归档',
        'model': 'deepseek-v4.1-flash',
        'model_provider': 'Aiapix_gpt-6-sol',
        'archived': 1,
        'updated_at': 300,
      },
    ]);
    await db.close();

    final map = ThreadBindingService.providerMapFor(models: const [
      CustomModel(
        name: 'DeepSeek',
        model: 'deepseek-v4.1-flash',
        providerId: 'Aiapix_deepseek',
        providerName: 'Aiapix deepseek',
        baseUrl: 'https://aiapix.cn/v1',
        apiKey: 'sk-ds',
      ),
      CustomModel(
        name: 'GPT',
        model: 'gpt-6.1-sol',
        providerId: 'Aiapix_gpt-6-sol',
        providerName: 'gpt',
        baseUrl: 'https://aiapix.cn/v1',
        apiKey: 'sk-gpt',
      ),
    ]);

    final found = await ThreadBindingService.detect(
      configPath: configPath,
      modelProviders: map,
    );
    expect(found.length, 1);
    expect(found.first.threadId, 't-mismatch');
    expect(found.first.currentProvider, 'Aiapix_gpt-6-sol');
    expect(found.first.expectedProvider, 'Aiapix_deepseek');
    expect(found.first.label, '查看计算机');
  });

  test('repair updates only mismatched threads and leaves a backup', () async {
    final configPath = p.join(dir.path, 'config.toml');
    final dbPath = p.join(dir.path, 'state_5.sqlite');
    final db = await _seedStateDb(dbPath, [
      {
        'id': 't1',
        'title': 'A',
        'model': 'deepseek-v4.1-flash',
        'model_provider': 'Aiapix_gpt-6-sol',
      },
      {
        'id': 't2',
        'title': 'B',
        'model': 'gpt-6.1-sol',
        'model_provider': 'Aiapix_gpt-6-sol',
      },
    ]);
    await db.close();

    final mismatches = [
      const ThreadMismatch(
        threadId: 't1',
        title: 'A',
        model: 'deepseek-v4.1-flash',
        currentProvider: 'Aiapix_gpt-6-sol',
        expectedProvider: 'Aiapix_deepseek',
      ),
    ];
    final result = await ThreadBindingService.repair(
      configPath: configPath,
      mismatches: mismatches,
    );
    expect(result.error, isNull);
    expect(result.repaired, 1);
    expect(result.backupPath, isNotNull);
    expect(File(result.backupPath!).existsSync(), isTrue);

    final check = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final rows = await check.query('threads', orderBy: 'id');
    await check.close();
    expect(rows.firstWhere((r) => r['id'] == 't1')['model_provider'], 'Aiapix_deepseek');
    expect(rows.firstWhere((r) => r['id'] == 't2')['model_provider'], 'Aiapix_gpt-6-sol');

    final again = await ThreadBindingService.detect(
      configPath: configPath,
      modelProviders: {'deepseek-v4.1-flash': 'Aiapix_deepseek', 'gpt-6.1-sol': 'Aiapix_gpt-6-sol'},
    );
    expect(again, isEmpty);
  });

  test('profiles in config.toml supply provider ids when no model is saved', () async {
    const source = '''
model_provider = "Aiapix_deepseek"
model = "deepseek-v4.1-flash"

[profiles.Aiapix_deepseek]
model_provider = "Aiapix_deepseek"
model = "deepseek-v4.1-flash"

[profiles.Aiapix_gpt]
model_provider = "Aiapix_gpt-6-sol"
model = "gpt-6.1-sol"
''';
    final profiles = ThreadBindingService.profilesFromToml(source);
    expect(profiles['Aiapix_deepseek']?.model, 'deepseek-v4.1-flash');
    expect(profiles['Aiapix_gpt']?.providerId, 'Aiapix_gpt-6-sol');

    final map = ThreadBindingService.providerMapFor(models: const [], profiles: profiles);
    expect(map['deepseek-v4.1-flash'], 'Aiapix_deepseek');
    expect(map['gpt-6.1-sol'], 'Aiapix_gpt-6-sol');

    // Saved models win over profiles.
    final overridden = ThreadBindingService.providerMapFor(
      models: const [
        CustomModel(
          name: 'DeepSeek',
          model: 'deepseek-v4.1-flash',
          providerId: 'custom_provider',
          providerName: 'custom',
          baseUrl: 'https://example.com/v1',
          apiKey: 'sk',
        ),
      ],
      profiles: profiles,
    );
    expect(overridden['deepseek-v4.1-flash'], 'custom_provider');
  });

  test('missing state database yields no mismatches', () async {
    final found = await ThreadBindingService.detect(
      configPath: p.join(dir.path, 'config.toml'),
      modelProviders: {'deepseek-v4.1-flash': 'Aiapix_deepseek'},
    );
    expect(found, isEmpty);
    final result = await ThreadBindingService.repair(
      configPath: p.join(dir.path, 'config.toml'),
      mismatches: const [],
    );
    expect(result.repaired, 0);
  });

  test('proxy mode: stale threads are detected and re-pinned to codex_proxy', () async {
    final configPath = p.join(dir.path, 'config.toml');
    final dbPath = p.join(dir.path, 'state_5.sqlite');
    final db = await _seedStateDb(dbPath, [
      {
        'id': 't-real',
        'title': '旧会话',
        'model': 'claude-haiku-5-5',
        'model_provider': 'Aiapix_gpt-6-sol',
        'archived': 0,
        'updated_at': 200,
      },
      {
        'id': 't-proxy',
        'title': '已走代理',
        'model': 'deepseek-v4.1-flash',
        'model_provider': 'codex_proxy',
        'archived': 0,
        'updated_at': 100,
      },
      {
        'id': 't-archived',
        'title': '已归档',
        'model': 'gpt-6.1-sol',
        'model_provider': 'Aiapix_gpt-6-sol',
        'archived': 1,
        'updated_at': 300,
      },
    ]);
    await db.close();

    final stale = await ThreadBindingService.detectStaleProxyThreads(
      configPath: configPath,
      proxyProviderId: 'codex_proxy',
    );
    expect(stale.length, 1);
    expect(stale.first.threadId, 't-real');
    expect(stale.first.currentProvider, 'Aiapix_gpt-6-sol');
    expect(stale.first.expectedProvider, 'codex_proxy');

    final result = await ThreadBindingService.repair(
      configPath: configPath,
      mismatches: stale,
    );
    expect(result.error, isNull);
    expect(result.repaired, 1);

    // All active threads now point at the proxy; archived thread untouched.
    expect(
      await ThreadBindingService.countActiveThreadsNotOn(
        configPath: configPath,
        providerId: 'codex_proxy',
      ),
      0,
    );
    final after = await ThreadBindingService.detectStaleProxyThreads(
      configPath: configPath,
      proxyProviderId: 'codex_proxy',
    );
    expect(after, isEmpty);

    final check = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    final rows = await check.rawQuery(
      'SELECT id, model_provider FROM threads WHERE id = ?',
      ['t-archived'],
    );
    expect(rows.single['model_provider'], 'Aiapix_gpt-6-sol');
    await check.close();
  });

  test('pinAllToProvider rewrites every active thread and leaves a backup', () async {
    final configPath = p.join(dir.path, 'config.toml');
    final dbPath = p.join(dir.path, 'state_5.sqlite');
    final db = await _seedStateDb(dbPath, [
      {
        'id': 't1',
        'title': 'A',
        'model': 'gpt-6.1-sol',
        'model_provider': 'Aiapix_gpt-6-sol',
      },
      {
        'id': 't2',
        'title': 'B',
        'model': 'deepseek-v4.1-flash',
        'model_provider': 'Aiapix_deepseek',
      },
      {
        'id': 't3',
        'title': '已归档',
        'model': 'gpt-6.1-sol',
        'model_provider': 'aiapix',
        'archived': 1,
      },
    ]);
    await db.close();

    final result = await ThreadBindingService.pinAllToProvider(
      configPath: configPath,
      providerId: 'codex_proxy',
    );
    expect(result.error, isNull);
    expect(result.repaired, 2);
    expect(result.backupPath, isNotNull);
    expect(File(result.backupPath!).existsSync(), isTrue);

    expect(
      await ThreadBindingService.countActiveThreadsNotOn(
        configPath: configPath,
        providerId: 'codex_proxy',
      ),
      0,
    );

    // Second run is a no-op.
    final again = await ThreadBindingService.pinAllToProvider(
      configPath: configPath,
      providerId: 'codex_proxy',
    );
    expect(again.repaired, 0);
  });

  test('state backups go to .codex/backups, keep 5, and migrate legacy root ones', () async {
    final configPath = p.join(dir.path, 'config.toml');
    final dbPath = p.join(dir.path, 'state_5.sqlite');
    final db = await _seedStateDb(dbPath, [
      {
        'id': 't1',
        'title': 'A',
        'model': 'gpt-6.1-sol',
        'model_provider': 'Aiapix_gpt-6-sol',
      },
    ]);
    await db.close();

    // Simulate leftovers from older builds: root-level backups + sidecars.
    for (final stamp in ['20261225-100000', '20261225-110000']) {
      File(p.join(dir.path, 'state_5.sqlite.qcc-$stamp.bak'))
          .writeAsBytesSync([1, 2, 3]);
      File(p.join(dir.path, 'state_5.sqlite.qcc-$stamp.bak-shm'))
          .writeAsBytesSync([0]);
      File(p.join(dir.path, 'state_5.sqlite.qcc-$stamp.bak-wal'))
          .writeAsBytesSync([0]);
    }

    final first = await ThreadBindingService.pinAllToProvider(
      configPath: configPath,
      providerId: 'codex_proxy',
    );
    expect(first.error, isNull);
    expect(first.backupPath, isNotNull);
    expect(first.backupPath, contains(p.join('backups', 'state_5.sqlite.qcc-')));
    expect(File(first.backupPath!).existsSync(), isTrue);

    // Legacy backups moved into backups/, sidecars gone, root clean.
    final backupDir = Directory(p.join(dir.path, 'backups'));
    List<File> backups() => backupDir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).endsWith('.bak'))
        .toList();
    expect(backups().length, 3);
    final rootLeftovers = Directory(dir.path)
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith('state_5.sqlite.qcc-'));
    expect(rootLeftovers, isEmpty);
    final sidecars = [...Directory(dir.path).listSync(), ...backupDir.listSync()]
        .whereType<File>()
        .where((f) => p.basename(f.path).contains('.qcc-') && !f.path.endsWith('.bak'));
    expect(sidecars, isEmpty);

    // Fill the folder with newer backups, then repair once more: only the
    // newest 5 survive.
    for (var i = 0; i < 5; i++) {
      File(p.join(backupDir.path, 'state_5.sqlite.qcc-20261226-00000$i.bak'))
          .writeAsBytesSync([1]);
    }
    final second = await ThreadBindingService.pinAllToProvider(
      configPath: configPath,
      providerId: 'codex_proxy',
    );
    expect(second.error, isNull);
    expect(backups().length, ThreadBindingService.maxStateBackups);
  });
}
