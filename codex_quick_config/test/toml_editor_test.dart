import 'package:codex_quick_config/models/codex_config.dart';
import 'package:codex_quick_config/services/toml_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toml/toml.dart';

const sample = '''
notify = [ "C:\\\\Tools\\\\codex-computer-use.exe", "turn-ended" ]
model_provider = "aiapix"
model = "gpt-6.1-sol"
model_reasoning_effort = "high"

[marketplaces.openai-bundled]
source_type = "local"
source = '\\\\?\\C:\\Users\\DELL\\.codex\\.tmp\\bundled-marketplaces\\openai-bundled'

[plugins."pdf@openai-primary-runtime"]
enabled = true

[mcp_servers.node_repl]
args = []
command = 'C:\\Tools\\node_repl.exe'
startup_timeout_sec = 120

[mcp_servers.node_repl.env]
NODE_REPL_NODE_PATH = 'C:\\Tools\\node.exe'
NODE_REPL_LAZY_TRUSTED_WORKER = "0"

[desktop]
selected-avatar-id = "null-signal"

[windows]
sandbox = "elevated"

[model_providers.aiapix]
name = "Aiapix"
base_url = "https://aiapix.cn/v1"
wire_api = "responses"
experimental_bearer_token = "sk-old"

[profiles.aiapix]
model_provider = "aiapix"
model = "gpt-6.1-sol"

[profiles.openai]
model_provider = "openai"
model = "gpt-6.1-sol"

[features]
memories = true
''';

void main() {
  group('TomlEditor.applyProxyMode', () {
    test('writes codex_proxy provider and keeps existing providers intact', () {
      final result = TomlEditor.applyProxyMode(
        source: sample,
        proxyProviderId: 'codex_proxy',
        proxyProviderName: 'Codex 本地代理',
        proxyBaseUrl: 'http://127.0.0.1:17890/v1',
        model: 'deepseek-v4.1-flash',
        reasoningEffort: 'medium',
      );
      final map = TomlDocument.parse(result.content).toMap();
      expect(map['model_provider'], 'codex_proxy');
      expect(map['model'], 'deepseek-v4.1-flash');
      expect(map['model_reasoning_effort'], 'medium');
      final providers = map['model_providers'] as Map;
      expect((providers['codex_proxy'] as Map)['base_url'],
          'http://127.0.0.1:17890/v1');
      expect((providers['codex_proxy'] as Map)['wire_api'], 'responses');
      expect((providers['codex_proxy'] as Map).containsKey('experimental_bearer_token'),
          isFalse);
      // Existing real providers and unrelated sections survive untouched.
      expect((providers['aiapix'] as Map)['base_url'], 'https://aiapix.cn/v1');
      expect(result.content.contains('experimental_bearer_token = "sk-old"'), isTrue);
      expect(result.content.contains('[mcp_servers.node_repl]'), isTrue);
      expect(result.content.contains('selected-avatar-id = "null-signal"'), isTrue);
    });

    test('switching proxy model updates model but keeps proxy provider', () {
      final first = TomlEditor.applyProxyMode(
        source: sample,
        proxyProviderId: 'codex_proxy',
        proxyProviderName: 'Codex 本地代理',
        proxyBaseUrl: 'http://127.0.0.1:17890/v1',
        model: 'deepseek-v4.1-flash',
        reasoningEffort: 'medium',
      );
      final second = TomlEditor.applyProxyMode(
        source: first.content,
        proxyProviderId: 'codex_proxy',
        proxyProviderName: 'Codex 本地代理',
        proxyBaseUrl: 'http://127.0.0.1:17890/v1',
        model: 'claude-haiku-5-5',
        reasoningEffort: 'high',
      );
      final map = TomlDocument.parse(second.content).toMap();
      expect(map['model_provider'], 'codex_proxy');
      expect(map['model'], 'claude-haiku-5-5');
      expect(map['model_reasoning_effort'], 'high');
      expect(
        ((map['model_providers'] as Map)['codex_proxy'] as Map)['base_url'],
        'http://127.0.0.1:17890/v1',
      );
    });

    test('proxy provider table is not duplicated on repeated writes', () {
      var content = sample;
      for (var i = 0; i < 3; i++) {
        content = TomlEditor.applyProxyMode(
          source: content,
          proxyProviderId: 'codex_proxy',
          proxyProviderName: 'Codex 本地代理',
          proxyBaseUrl: 'http://127.0.0.1:17890/v1',
          model: 'm$i',
          reasoningEffort: 'medium',
        ).content;
      }
      expect(RegExp(r'^\[model_providers\.codex_proxy\]$', multiLine: true)
          .allMatches(content).length, 1);
      final topModelLines = content
          .split('\n')
          .takeWhile((l) => !l.trimLeft().startsWith('['))
          .where((l) => RegExp(r'^model\s*=').hasMatch(l.trim()))
          .toList();
      expect(topModelLines.length, 1);
      expect(topModelLines.single, 'model = "m2"');
    });
  });

  group('TomlEditor.applyDefaultModel', () {
    test('updates existing provider and preserves unrelated content', () {
      final result = TomlEditor.applyDefaultModel(
        source: sample,
        model: 'deepseek-v4.1-flash',
        providerId: 'aiapix',
        providerName: 'Aiapix',
        baseUrl: 'https://aiapix.cn/v1',
        wireApi: 'chat',
        apiKey: 'sk-new',
        reasoningEffort: 'medium',
      );

      final map = TomlDocument.parse(result.content).toMap();
      expect(map['model'], 'deepseek-v4.1-flash');
      expect(map['model_provider'], 'aiapix');
      expect(map['model_reasoning_effort'], 'medium');

      final provider =
          (map['model_providers'] as Map)['aiapix'] as Map<String, dynamic>;
      expect(provider['name'], 'Aiapix');
      expect(provider['base_url'], 'https://aiapix.cn/v1');
      expect(provider['wire_api'], 'chat');
      expect(provider['experimental_bearer_token'], 'sk-new');

      final profiles = map['profiles'] as Map;
      expect((profiles['aiapix'] as Map)['model'], 'deepseek-v4.1-flash');
      expect((profiles['openai'] as Map)['model'], 'gpt-6.1-sol');

      // Unrelated blocks must survive verbatim.
      expect(result.content.contains('[plugins."pdf@openai-primary-runtime"]'), isTrue);
      expect(result.content.contains('NODE_REPL_NODE_PATH'), isTrue);
      expect(result.content.contains('selected-avatar-id = "null-signal"'), isTrue);
      expect(result.content.contains('sandbox = "elevated"'), isTrue);
      expect(result.content.contains('turn-ended'), isTrue);
      expect(result.content.contains('memories = true'), isTrue);
      expect(result.changes, isNotEmpty);
    });

    test('creates new provider table when missing', () {
      final result = TomlEditor.applyDefaultModel(
        source: sample,
        model: 'deepseek-v4.1-flash',
        providerId: 'aiapix_deepseek',
        providerName: 'Aiapix DeepSeek',
        baseUrl: 'https://aiapix.cn/v1',
        wireApi: 'responses',
        apiKey: 'sk-ds',
        reasoningEffort: '',
      );

      final map = TomlDocument.parse(result.content).toMap();
      expect(map['model'], 'deepseek-v4.1-flash');
      expect(map['model_provider'], 'aiapix_deepseek');
      expect(map.containsKey('model_reasoning_effort'), isFalse);

      final provider = (map['model_providers'] as Map)['aiapix_deepseek']
          as Map<String, dynamic>;
      expect(provider['name'], 'Aiapix DeepSeek');
      expect(provider['base_url'], 'https://aiapix.cn/v1');
      expect(provider['wire_api'], 'responses');
      expect(provider['experimental_bearer_token'], 'sk-ds');

      final profile =
          (map['profiles'] as Map)['aiapix_deepseek'] as Map<String, dynamic>;
      expect(profile['model_provider'], 'aiapix_deepseek');
      expect(profile['model'], 'deepseek-v4.1-flash');
      expect(result.content.contains('[profiles.openai]'), isTrue);
    });

    test('keeps CRLF line endings', () {
      final crlf = sample.replaceAll('\n', '\r\n');
      final result = TomlEditor.applyDefaultModel(
        source: crlf,
        model: 'm1',
        providerId: 'aiapix',
        providerName: 'Aiapix',
        baseUrl: 'https://x.cn/v1',
        wireApi: 'responses',
        apiKey: '',
        reasoningEffort: 'high',
      );
      expect(result.content.contains('\r\n'), isTrue);
      expect(RegExp(r'(?<!\r)\n').hasMatch(result.content), isFalse);
    });

    test('quotes provider ids that are not bare keys', () {
      final result = TomlEditor.applyDefaultModel(
        source: sample,
        model: 'm2',
        providerId: 'relay.main',
        providerName: 'Relay',
        baseUrl: 'https://relay.cn/v1',
        wireApi: 'responses',
        apiKey: 'k',
        reasoningEffort: '',
      );
      expect(result.content.contains('[model_providers."relay.main"]'), isTrue);
      final map = TomlDocument.parse(result.content).toMap();
      expect((map['model_providers'] as Map)['relay.main'], isA<Map>());
    });

    test('rejects invalid result without throwing parse errors', () {
      expect(
        () => TomlEditor.applyDefaultModel(
          source: '[broken',
          model: 'm',
          providerId: 'p',
          providerName: 'P',
          baseUrl: 'https://x.cn',
          wireApi: 'responses',
          apiKey: '',
          reasoningEffort: '',
        ),
        throwsA(anything),
      );
    });
  });

  group('CodexConfigCodec', () {
    test('reads current default model and providers', () {
      final config = CodexConfigCodec.decode(sample);
      expect(config.model, 'gpt-6.1-sol');
      expect(config.modelProvider, 'aiapix');
      expect(config.reasoningEffort, 'high');
      expect(config.providers['aiapix']!.baseUrl, 'https://aiapix.cn/v1');
      expect(config.providers['aiapix']!.hasBearerToken, isTrue);
      expect(config.profiles.length, 2);
      expect(maskSecret('sk-rwmNsT1bZEPdyUUD6ijXg3EoZC5wnuTPnnTdrArzcbUY5O9A'),
          'sk-rwm••••5O9A');
    });
  });
}
