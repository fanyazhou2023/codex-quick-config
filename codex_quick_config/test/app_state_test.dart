import 'dart:convert';
import 'dart:io';

import 'package:codex_quick_config/models/custom_model.dart';
import 'package:codex_quick_config/services/codex_config_service.dart';
import 'package:codex_quick_config/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toml/toml.dart';

const sampleConfig = '''
model_provider = "aiapix"
model = "gpt-6.1-sol"
model_reasoning_effort = "high"

[mcp_servers.node_repl]
command = 'C:\\Tools\\node_repl.exe'

[model_providers.aiapix]
name = "Aiapix"
base_url = "https://aiapix.cn/v1"
wire_api = "responses"
experimental_bearer_token = "sk-old"
''';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('full flow: save presets, set default, persist across restart', () async {
    final dir = Directory.systemTemp.createTempSync('qcc_state_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final cfg = File(p.join(dir.path, 'config.toml'))
      ..writeAsStringSync(sampleConfig);
    final dbPath = p.join(dir.path, 'app.db');

    final state = await AppState.create(
      configOverride: cfg.path,
      databaseOverride: dbPath,
      codexRunningCheck: () async => false,
    );
    addTearDown(() async {
      state.dispose();
      await state.db.close();
    });

    expect(state.config.model, 'gpt-6.1-sol');
    expect(state.models, isEmpty);
    expect(state.buildPresetFromConfig()!.providerId, 'aiapix');

    final saved = await state.saveModel(const CustomModel(
      name: 'DeepSeek V4 Flash',
      model: 'deepseek-v4.1-flash',
      providerId: 'aiapix_deepseek',
      providerName: 'Aiapix DeepSeek',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-ds',
      reasoningEffort: 'medium',
    ));
    expect(saved.id, isNotNull);
    expect(state.isCurrentDefault(saved), isFalse);

    final result = await state.applyDefault(saved);
    expect(result.changes, isNotEmpty);
    expect(state.config.model, 'deepseek-v4.1-flash');
    expect(state.config.modelProvider, 'aiapix_deepseek');
    expect(state.config.reasoningEffort, 'medium');
    expect(state.isCurrentDefault(saved), isTrue);
    expect(state.activeModel?.id, saved.id);

    final written = cfg.readAsStringSync();
    final map = TomlDocument.parse(written).toMap();
    expect(map['model'], 'deepseek-v4.1-flash');
    expect(written.contains('[mcp_servers.node_repl]'), isTrue);
    expect(written.contains('experimental_bearer_token = "sk-old"'), isTrue);
    expect(File('${cfg.path}.bak').existsSync(), isTrue);

    await state.changeConfigPath(cfg.path);

    // Simulate an app restart against the same database.
    final state2 = await AppState.create(
      databaseOverride: dbPath,
      codexRunningCheck: () async => false,
    );
    addTearDown(() async {
      state2.dispose();
      await state2.db.close();
    });
    expect(state2.configPath, cfg.path);
    expect(state2.models.length, 1);
    expect(state2.models.first.name, 'DeepSeek V4 Flash');
    expect(state2.models.first.apiKey, 'sk-ds');
    expect(state2.config.model, 'deepseek-v4.1-flash');
    expect(state2.isCurrentDefault(state2.models.first), isTrue);
  });

  test('proxy mode: enable, hot switch without restart, exit restores direct', () async {
    final dir = Directory.systemTemp.createTempSync('qcc_proxy_state_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cfg = File(p.join(dir.path, 'config.toml'))
      ..writeAsStringSync(sampleConfig);
    final dbPath = p.join(dir.path, 'app.db');

    final state = await AppState.create(
      configOverride: cfg.path,
      databaseOverride: dbPath,
      codexRunningCheck: () async => false,
    );
    addTearDown(() async {
      state.dispose();
      await state.db.close();
    });

    final gpt = await state.saveModel(const CustomModel(
      name: 'GPT',
      model: 'gpt-6.1-sol',
      providerId: 'aiapix',
      providerName: 'Aiapix',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-gpt',
      reasoningEffort: 'high',
    ));
    final ds = await state.saveModel(const CustomModel(
      name: 'DeepSeek',
      model: 'deepseek-v4.1-flash',
      providerId: 'aiapix_deepseek',
      providerName: 'Aiapix DeepSeek',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-ds',
      reasoningEffort: 'medium',
    ));

    expect(state.isProxyMode, isFalse);
    expect(state.mode, AppMode.direct);

    final enabled = await state.enableProxyMode(active: gpt);
    expect(enabled.enabled, isTrue);
    expect(state.isProxyMode, isTrue);
    expect(state.mode, AppMode.proxy);
    expect(state.proxyRunning, isTrue);
    expect(state.config.modelProvider, 'codex_proxy');
    expect(state.config.model, 'gpt-6.1-sol');
    expect(state.activeModel?.id, gpt.id);

    // Catalog lists both models, and config keeps the real provider intact.
    final catalog = File(p.join(dir.path, 'custom_models_catalog.json'))
        .readAsStringSync();
    expect(catalog, contains('gpt-6.1-sol'));
    expect(catalog, contains('deepseek-v4.1-flash'));
    final written = cfg.readAsStringSync();
    expect(written, contains('experimental_bearer_token = "sk-old"'));
    expect(written, contains('base_url = "http://127.0.0.1:'));
    expect(written, contains('[model_providers.codex_proxy]'));

    // Hot switch: only the model changes, provider stays on the proxy.
    final switched = await state.switchProxyModel(ds);
    expect(switched.enabled, isTrue);
    expect(state.isProxyMode, isTrue);
    expect(state.config.modelProvider, 'codex_proxy');
    expect(state.config.model, 'deepseek-v4.1-flash');
    expect(state.activeModel?.id, ds.id);
    expect(state.isCurrentDefault(ds), isTrue);
    expect(state.isCurrentDefault(gpt), isFalse);

    // Thread mismatches are suppressed in proxy mode.
    expect(state.threadMismatches, isEmpty);

    // Exit proxy mode: real provider is written back and proxy stops.
    final exited = await state.disableProxyMode(ds);
    expect(exited.enabled, isFalse);
    expect(state.isProxyMode, isFalse);
    expect(state.mode, AppMode.direct);
    expect(state.config.modelProvider, 'aiapix_deepseek');
    expect(state.config.model, 'deepseek-v4.1-flash');
    expect(state.proxyRunning, isFalse);
  });

  test('proxy settings: key is written to config.toml and saved port/key apply at once', () async {
    final dir = Directory.systemTemp.createTempSync('qcc_proxy_settings_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cfg = File(p.join(dir.path, 'config.toml'))
      ..writeAsStringSync(sampleConfig);
    final dbPath = p.join(dir.path, 'app.db');

    var disposedFirst = false;
    final state = await AppState.create(
      configOverride: cfg.path,
      databaseOverride: dbPath,
      codexRunningCheck: () async => false,
    );
    addTearDown(() async {
      if (!disposedFirst) state.dispose();
      await state.db.close();
    });

    expect(state.proxyHost, '127.0.0.1');
    expect(state.proxyPort, CodexConfigService.defaultProxyPort);
    expect(state.proxyAccessKey, isEmpty);
    expect(AppState.validateProxyPort('abc'), isNotNull);
    expect(AppState.validateProxyPort('80'), isNotNull);
    expect(AppState.validateProxyPort('17890'), isNull);
    expect(AppState.validateProxyAccessKey('short'), isNotNull);
    expect(AppState.validateProxyAccessKey('good key with space'), isNotNull);
    expect(AppState.validateProxyAccessKey('abcdefgh1234'), isNull);

    final gpt = await state.saveModel(const CustomModel(
      name: 'GPT',
      model: 'gpt-6.1-sol',
      providerId: 'aiapix',
      providerName: 'Aiapix',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-gpt',
      reasoningEffort: 'high',
    ));
    await state.enableProxyMode(active: gpt);

    await state.saveProxySettings(
      host: '127.0.0.1',
      port: state.proxy.effectivePort,
      accessKey: 'my-secret-key-42',
    );
    expect(state.proxyAccessKey, 'my-secret-key-42');
    // Saving proxy settings must never change the active model.
    expect(state.config.model, 'gpt-6.1-sol');
    // A model not in the saved list (selected inside Codex) is kept as-is.
    await state.saveModel(const CustomModel(
      name: 'Second',
      model: 'second-model',
      providerId: 'aiapix',
      providerName: 'Aiapix',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-second',
    ));
    await state.saveProxySettings(
      host: '127.0.0.1',
      port: state.proxy.effectivePort,
      accessKey: 'my-secret-key-42',
    );
    expect(state.config.model, 'gpt-6.1-sol');
    // config.toml now carries the key so Codex authenticates to the proxy.
    var map = TomlDocument.parse(cfg.readAsStringSync()).toMap();
    var provider =
        (map['model_providers'] as Map)['codex_proxy'] as Map;
    expect(provider['experimental_bearer_token'], 'my-secret-key-42');
    expect(provider['base_url'], state.proxyBaseUrl);
    expect(cfg.readAsStringSync(),
        contains('experimental_bearer_token = "sk-old"'));

    // Restart: settings persist, and the proxy accepts the saved key.
    state.dispose();
    disposedFirst = true;
    final state2 = await AppState.create(
      configOverride: cfg.path,
      databaseOverride: dbPath,
      codexRunningCheck: () async => false,
    );
    addTearDown(() async {
      state2.dispose();
      await state2.db.close();
    });
    expect(state2.proxyAccessKey, 'my-secret-key-42');
    expect(state2.proxyPort, state.proxy.effectivePort);
    expect(state2.proxyRunning, isTrue);
    final port = state2.proxy.effectivePort;
    final client = HttpClient();
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:$port/v1/models'));
    final res = await req.close();
    expect(res.statusCode, 401);
    await res.drain<void>();
    final req2 = await client.getUrl(Uri.parse('http://127.0.0.1:$port/v1/models'));
    req2.headers.set('Authorization', 'Bearer my-secret-key-42');
    final res2 = await req2.close();
    expect(res2.statusCode, 200);
    await res2.drain<void>();
    client.close(force: true);
  });

  test('occupied port falls back to an ephemeral port and warns, also after host change', () async {
    final dir = Directory.systemTemp.createTempSync('qcc_proxy_fallback_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cfg = File(p.join(dir.path, 'config.toml'))
      ..writeAsStringSync(sampleConfig);
    final dbPath = p.join(dir.path, 'app.db');

    final state = await AppState.create(
      configOverride: cfg.path,
      databaseOverride: dbPath,
      codexRunningCheck: () async => false,
    );
    addTearDown(() async {
      state.dispose();
      await state.db.close();
    });

    final blocker = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(blocker.close);
    final busyPort = blocker.port;

    final gpt = await state.saveModel(const CustomModel(
      name: 'GPT',
      model: 'gpt-6.1-sol',
      providerId: 'aiapix',
      providerName: 'Aiapix',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-gpt',
      reasoningEffort: 'high',
    ));
    await state.enableProxyMode(active: gpt);

    await state.saveProxySettings(
      host: '127.0.0.1',
      port: busyPort,
      accessKey: 'key-for-fallback-1',
    );
    expect(state.proxyRunning, isTrue);
    expect(state.proxy.effectivePort, isNot(busyPort));
    expect(state.proxyFallbackNote, isNotEmpty);

    // Changing the bind host rebuilds the server instance; the warning must
    // still be produced (the log callback must be wired on the new instance).
    await state.saveProxySettings(
      host: '0.0.0.0',
      port: busyPort,
      accessKey: 'key-for-fallback-1',
    );
    expect(state.proxyRunning, isTrue);
    expect(state.proxy.effectivePort, isNot(busyPort));
    expect(state.proxyFallbackNote, isNotEmpty);
  });

  test('proxy mode keeps Codex model catalog in sync when presets change', () async {
    final dir = Directory.systemTemp.createTempSync('qcc_proxy_catalog_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cfg = File(p.join(dir.path, 'config.toml'))
      ..writeAsStringSync(sampleConfig);
    final dbPath = p.join(dir.path, 'app.db');

    final state = await AppState.create(
      configOverride: cfg.path,
      databaseOverride: dbPath,
      codexRunningCheck: () async => false,
    );
    addTearDown(() async {
      state.dispose();
      await state.db.close();
    });

    final gpt = await state.saveModel(const CustomModel(
      name: 'GPT',
      model: 'gpt-6.1-sol',
      providerId: 'aiapix',
      baseUrl: 'https://aiapix.cn/v1',
      apiKey: 'sk-gpt',
    ));
    await state.enableProxyMode(active: gpt);

    List<String> catalogSlugs() {
      final path = p.join(dir.path, 'custom_models_catalog.json');
      final decoded = jsonDecode(File(path).readAsStringSync()) as Map;
      return (decoded['models'] as List)
          .map((e) => (e as Map)['slug'] as String)
          .toList();
    }

    expect(catalogSlugs(), ['gpt-6.1-sol']);
    expect(state.proxy.defaultModel, 'gpt-6.1-sol');

    // Adding a preset refreshes the catalog so it appears in Codex's picker.
    final ds = await state.saveModel(const CustomModel(
      name: 'DeepSeek',
      model: 'deepseek-v4.1-flash',
      providerId: 'aiapix_deepseek',
      baseUrl: 'https://aiapix.cn/v1',
      apiKey: 'sk-ds',
    ));
    expect(catalogSlugs(), containsAll(['gpt-6.1-sol', 'deepseek-v4.1-flash']));
    expect(state.proxy.hasRouteFor('deepseek-v4.1-flash'), isTrue);

    // "Set as default" in proxy mode keeps the proxy and only changes model.
    await state.saveModel(ds, setAsDefault: true);
    expect(state.config.modelProvider, 'codex_proxy');
    expect(state.config.model, 'deepseek-v4.1-flash');
    expect(state.proxy.defaultModel, 'deepseek-v4.1-flash');

    // Deleting a preset removes it from the catalog too.
    await state.deleteModel(ds.id!);
    expect(catalogSlugs(), ['gpt-6.1-sol']);
  });

  test('proxy mode re-pins stale threads so old conversations route via proxy', () async {
    final dir = Directory.systemTemp.createTempSync('qcc_proxy_threads_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cfg = File(p.join(dir.path, 'config.toml'))
      ..writeAsStringSync(sampleConfig);
    final dbPath = p.join(dir.path, 'app.db');

    // Seed a Codex state DB with an old thread pinned to a real provider.
    final stateDb = await databaseFactoryFfi.openDatabase(
      p.join(dir.path, 'state_5.sqlite'),
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await stateDb.execute('''
      CREATE TABLE threads (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL DEFAULT '',
        model TEXT,
        model_provider TEXT NOT NULL,
        archived INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await stateDb.insert('threads', {
      'id': 't-old',
      'title': '旧会话',
      'model': 'gpt-6.1-sol',
      'model_provider': 'Aiapix_gpt-6-sol',
      'archived': 0,
      'updated_at': 100,
    });
    await stateDb.close();

    final state = await AppState.create(
      configOverride: cfg.path,
      databaseOverride: dbPath,
      codexRunningCheck: () async => false,
    );
    addTearDown(() async {
      state.dispose();
      await state.db.close();
    });

    final gpt = await state.saveModel(const CustomModel(
      name: 'GPT',
      model: 'gpt-6.1-sol',
      providerId: 'aiapix',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-gpt',
    ));

    // Direct mode: saveModel triggers a re-detect; the old thread is a mismatch.
    await state.reloadConfig();
    expect(state.threadMismatches, isNotEmpty);

    await state.enableProxyMode(active: gpt);
    expect(state.threadMismatches, isEmpty);

    final check = await databaseFactoryFfi.openDatabase(
      p.join(dir.path, 'state_5.sqlite'),
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    final rows = await check.rawQuery(
      'SELECT model_provider FROM threads WHERE id = ?',
      ['t-old'],
    );
    expect(rows.single['model_provider'], 'codex_proxy');
    await check.close();
  });
}
