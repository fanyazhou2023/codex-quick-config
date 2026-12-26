import 'dart:io';

import 'package:codex_quick_config/models/custom_model.dart';
import 'package:codex_quick_config/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  DatabaseService? service;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('qcc_db_test');
  });

  tearDown(() async {
    await service?.close();
    service = null;
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('persists models and settings', () async {
    final dbPath = p.join(tempDir.path, 'test.db');
    service = await DatabaseService.open(pathOverride: dbPath);
    final svc = service!;

    expect(File(dbPath).existsSync(), isTrue);

    final saved = await svc.insertModel(const CustomModel(
      name: 'DeepSeek',
      model: 'deepseek-v4.1-flash',
      providerId: 'aiapix_deepseek',
      providerName: 'Aiapix DeepSeek',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-test',
      reasoningEffort: 'high',
    ));
    expect(saved.id, isNotNull);

    var models = await svc.listModels();
    expect(models.length, 1);
    expect(models.first.model, 'deepseek-v4.1-flash');
    expect(models.first.apiKey, 'sk-test');

    await svc.updateModel(saved.copyWith(name: 'DeepSeek V4'));
    models = await svc.listModels();
    expect(models.first.name, 'DeepSeek V4');

    await svc.setSetting('config_path', r'C:\Users\DELL\.codex\config.toml');
    expect(await svc.getSetting('config_path'),
        r'C:\Users\DELL\.codex\config.toml');

    await svc.deleteModel(saved.id!);
    expect(await svc.listModels(), isEmpty);
  });
}
