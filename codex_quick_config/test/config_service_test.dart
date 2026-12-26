import 'dart:convert';
import 'dart:io';

import 'package:codex_quick_config/models/custom_model.dart';
import 'package:codex_quick_config/services/codex_config_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:toml/toml.dart';

const sampleConfig = '''
notify = [ "C:\\\\Tools\\\\codex.exe", "turn-ended" ]
model_provider = "aiapix"
model = "gpt-6.1-sol"
model_reasoning_effort = "high"

[plugins."pdf@openai-primary-runtime"]
enabled = true

[mcp_servers.node_repl]
args = []
command = 'C:\\Tools\\node_repl.exe'

[mcp_servers.node_repl.env]
CODEX_HOME = 'C:\\Users\\DELL\\.codex'

[desktop]
selected-avatar-id = "null-signal"

[model_providers.aiapix]
name = "Aiapix"
base_url = "https://aiapix.cn/v1"
wire_api = "responses"
experimental_bearer_token = "sk-old"

[profiles.aiapix]
model_provider = "aiapix"
model = "gpt-6.1-sol"
''';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('qcc_cfg_test');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('writes default model into the real file and keeps a backup', () async {
    final file = File(p.join(tempDir.path, 'config.toml'));
    file.writeAsStringSync(sampleConfig);

    final model = const CustomModel(
      name: 'DeepSeek',
      model: 'deepseek-v4.1-flash',
      providerId: 'aiapix_deepseek',
      providerName: 'Aiapix DeepSeek',
      baseUrl: 'https://aiapix.cn/v1',
      wireApi: 'responses',
      apiKey: 'sk-ds',
      reasoningEffort: 'medium',
    );

    final result = await CodexConfigService.setDefault(
      configPath: file.path,
      model: model,
    );

    final map = TomlDocument.parse(file.readAsStringSync()).toMap();
    expect(map['model'], 'deepseek-v4.1-flash');
    expect(map['model_provider'], 'aiapix_deepseek');
    expect(map['model_reasoning_effort'], 'medium');
    expect(
      ((map['model_providers'] as Map)['aiapix_deepseek'] as Map)['base_url'],
      'https://aiapix.cn/v1',
    );
    expect(
      ((map['profiles'] as Map)['aiapix_deepseek'] as Map)['model'],
      'deepseek-v4.1-flash',
    );

    // Unrelated configuration intact.
    final text = file.readAsStringSync();
    expect(text.contains('[mcp_servers.node_repl.env]'), isTrue);
    expect(text.contains('selected-avatar-id = "null-signal"'), isTrue);
    expect(text.contains('[plugins."pdf@openai-primary-runtime"]'), isTrue);

    expect(result.backupPath, isNotNull);
    final backup = File(result.backupPath!);
    expect(backup.existsSync(), isTrue);
    expect(backup.readAsStringSync(), sampleConfig);
    expect(result.changes, isNotEmpty);
  });

  test('builtin openai provider does not add a provider table', () async {
    final file = File(p.join(tempDir.path, 'config.toml'));
    file.writeAsStringSync(sampleConfig);

    await CodexConfigService.setDefault(
      configPath: file.path,
      model: const CustomModel(
        name: 'OpenAI GPT',
        model: 'gpt-6.1-sol',
        providerId: 'openai',
        providerName: 'OpenAI',
        wireApi: 'responses',
      ),
    );

    final map = TomlDocument.parse(file.readAsStringSync()).toMap();
    expect(map['model_provider'], 'openai');
    final providers = map['model_providers'] as Map;
    expect(providers.containsKey('openai'), isFalse);
    expect(providers.containsKey('aiapix'), isTrue);
  });

  test('missing config file is reported', () async {
    expect(
      () => CodexConfigService.setDefault(
        configPath: p.join(tempDir.path, 'nope.toml'),
        model: const CustomModel(
          name: 'x',
          model: 'x',
          providerId: 'x',
          baseUrl: 'https://x.cn',
        ),
      ),
      throwsA(isA<ConfigWriteException>()),
    );
  });

  test('preserves UTF-8 BOM when present', () async {
    final file = File(p.join(tempDir.path, 'config.toml'));
    final bytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(sampleConfig)];
    file.writeAsBytesSync(bytes);

    await CodexConfigService.setDefault(
      configPath: file.path,
      model: const CustomModel(
        name: 'DeepSeek',
        model: 'deepseek-v4.1-flash',
        providerId: 'aiapix',
        baseUrl: 'https://aiapix.cn/v1',
        wireApi: 'responses',
      ),
    );

    final raw = File(file.path).readAsBytesSync();
    expect(raw.take(3).toList(), [0xEF, 0xBB, 0xBF]);
    final content = utf8.decode(raw.skip(3).toList());
    expect(TomlDocument.parse(content).toMap()['model'], 'deepseek-v4.1-flash');
  });
}
