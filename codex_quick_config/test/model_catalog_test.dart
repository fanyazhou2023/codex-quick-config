import 'dart:convert';
import 'dart:io';

import 'package:codex_quick_config/models/custom_model.dart';
import 'package:codex_quick_config/services/codex_config_service.dart';
import 'package:codex_quick_config/services/model_catalog_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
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
  test('catalog includes active model first and keeps required fields', () {
    final active = const CustomModel(
      name: 'DeepSeek V4 Flash',
      model: 'deepseek-v4.1-flash',
      providerId: 'Aiapix_deepseek',
      providerName: 'Aiapix deepseek',
      baseUrl: 'https://aiapix.cn/v1',
      reasoningEffort: 'medium',
    );
    final saved = [
      const CustomModel(
        name: 'OpenAI 官方',
        model: 'gpt-6.1-sol',
        providerId: 'openai',
        wireApi: 'responses',
      ),
      active,
    ];

    final json = ModelCatalogBuilder.buildJson(active: active, saved: saved);
    final models = (jsonDecode(json)['models'] as List).cast<Map>();

    expect(models.length, 2, reason: 'duplicate slug must be collapsed');
    expect(models.first['slug'], 'deepseek-v4.1-flash');
    expect(models.first['display_name'], 'DeepSeek V4 Flash');
    expect(models.first['priority'], 0);
    expect(models.first['visibility'], 'list');
    expect(models.first['supported_in_api'], isTrue);
    expect(models.first['shell_type'], 'unified_exec');
    expect(models.first['support_verbosity'], isFalse);
    expect(models.first['truncation_policy'], {'mode': 'tokens', 'limit': 10000});
    expect(models.first['experimental_supported_tools'], isEmpty);

    final levels =
        (models.first['supported_reasoning_levels'] as List).cast<Map>();
    expect(levels.map((e) => e['effort']), containsAll(['low', 'medium', 'high']));
    expect(models.first['default_reasoning_level'], 'medium');

    final messages = models.first['model_messages'] as Map;
    expect(
      messages.keys,
      containsAll([
        'async_compaction',
        'persistent_instructions',
        'instructions_template',
        'approvals',
        'collaboration_modes',
        'auto_review',
        'multi_agent',
        'guardian_v2',
        'confirmation_policies',
      ]),
    );

    expect(models[1]['slug'], 'gpt-6.1-sol');
    expect(models[1]['priority'], 1);
    expect(models[1]['default_reasoning_level'], 'medium');
  });

  test('setDefault writes model_catalog_json and generates the catalog file',
      () async {
    final dir = Directory.systemTemp.createTempSync('qcc_catalog_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cfg = File(p.join(dir.path, 'config.toml'))
      ..writeAsStringSync(sampleConfig);

    const deepseek = CustomModel(
      name: 'DeepSeek V4 Flash',
      model: 'deepseek-v4.1-flash',
      providerId: 'Aiapix_deepseek',
      providerName: 'Aiapix deepseek',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-ds',
      reasoningEffort: 'medium',
    );

    final result = await CodexConfigService.setDefault(
      configPath: cfg.path,
      model: deepseek,
      saved: [deepseek],
    );

    final expectedCatalog = p.join(dir.path, 'custom_models_catalog.json');
    expect(result.catalogPath, expectedCatalog);
    expect(result.catalogCount, 1);
    expect(File(expectedCatalog).existsSync(), isTrue,
        reason: 'catalog should exist at $expectedCatalog');

    final map = TomlDocument.parse(cfg.readAsStringSync()).toMap();
    expect(map['model'], 'deepseek-v4.1-flash');
    expect(map['model_provider'], 'Aiapix_deepseek');
    expect(map['model_catalog_json'], expectedCatalog);

    final catalog = jsonDecode(File(expectedCatalog).readAsStringSync());
    final models = (catalog['models'] as List).cast<Map>();
    expect(models.length, 1);
    expect(models.first['slug'], 'deepseek-v4.1-flash');
    expect(models.first['display_name'], 'DeepSeek V4 Flash');

    // Existing content stays intact.
    final text = cfg.readAsStringSync();
    expect(text.contains('[mcp_servers.node_repl]'), isTrue);
    expect(text.contains('experimental_bearer_token = "sk-old"'), isTrue, reason: text);
    expect(result.changes.any((c) => c.contains('model_catalog_json')), isTrue,
        reason: result.changes.join(' | '));
  });

  test('previewChanges reports model_catalog_json without writing', () {
    final dir = Directory.systemTemp.createTempSync('qcc_preview_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cfg = File(p.join(dir.path, 'config.toml'))
      ..writeAsStringSync(sampleConfig);

    final changes = CodexConfigService.previewChanges(
      configPath: cfg.path,
      model: const CustomModel(
        name: 'DeepSeek',
        model: 'deepseek-v4.1-flash',
        providerId: 'Aiapix_deepseek',
        baseUrl: 'https://aiapix.cn/v1',
      ),
    );

    expect(changes.any((c) => c.contains('model_catalog_json')), isTrue,
        reason: changes.join(' | '));
    expect(File(p.join(dir.path, 'custom_models_catalog.json')).existsSync(),
        isFalse);
    expect(cfg.readAsStringSync(), sampleConfig);
  });
}
