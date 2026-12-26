import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/codex_config.dart';
import '../models/custom_model.dart';
import 'model_catalog_builder.dart';
import 'toml_editor.dart';

class ConfigWriteException implements Exception {
  ConfigWriteException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ApplyResult {
  ApplyResult({
    required this.changes,
    this.backupPath,
    this.catalogPath,
    this.catalogCount = 0,
  });
  final List<String> changes;
  final String? backupPath;
  final String? catalogPath;
  final int catalogCount;
}

/// Result of switching Codex between direct mode and proxy mode.
class ProxyModeResult {
  ProxyModeResult({
    required this.enabled,
    this.changes = const [],
    this.backupPath,
    this.catalogPath,
    this.catalogCount = 0,
    this.proxyProviderId = '',
  });
  final bool enabled;
  final List<String> changes;
  final String? backupPath;
  final String? catalogPath;
  final int catalogCount;
  final String proxyProviderId;
}

class CodexConfigService {
  /// `%CODEX_HOME%\config.toml`, else `%USERPROFILE%\.codex\config.toml`.
  static String resolveDefaultConfigPath() {
    final env = Platform.environment;
    final codexHome = env['CODEX_HOME']?.trim();
    if (codexHome != null && codexHome.isNotEmpty) {
      return p.join(codexHome, 'config.toml');
    }
    final home = env['USERPROFILE'] ?? env['HOME'] ?? '';
    return p.join(home, '.codex', 'config.toml');
  }

  static CodexConfig read(String path) => CodexConfig.fromFile(path);

  /// Computes the change summary without touching the file.
  static List<String> previewChanges({
    required String configPath,
    required CustomModel model,
    List<CustomModel> saved = const [],
  }) {
    final file = File(configPath);
    if (!file.existsSync()) {
      throw ConfigWriteException('配置文件不存在：$configPath');
    }
    final raw = utf8.decode(file.readAsBytesSync());
    final content = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
    try {
      return TomlEditor.applyDefaultModel(
        source: content,
        model: model.model,
        providerId: model.providerId,
        providerName: model.providerName,
        baseUrl: model.baseUrl,
        wireApi: model.wireApi,
        apiKey: model.apiKey,
        reasoningEffort: model.reasoningEffort,
        modelCatalogJson: ModelCatalogBuilder.catalogPathFor(configPath),
      ).changes;
    } on TomlEditException catch (e) {
      throw ConfigWriteException('无法生成有效配置：${e.message}');
    }
  }

  static Future<ApplyResult> setDefault({
    required String configPath,
    required CustomModel model,
    List<CustomModel> saved = const [],
  }) async {
    final file = File(configPath);
    if (!file.existsSync()) {
      throw ConfigWriteException('配置文件不存在：$configPath');
    }

    final bytes = await file.readAsBytes();
    final hasBom = bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF;
    final raw = utf8.decode(bytes);
    final content = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;

    final TomlEditResult edited;
    try {
      edited = TomlEditor.applyDefaultModel(
        source: content,
        model: model.model,
        providerId: model.providerId,
        providerName: model.providerName,
        baseUrl: model.baseUrl,
        wireApi: model.wireApi,
        apiKey: model.apiKey,
        reasoningEffort: model.reasoningEffort,
        modelCatalogJson: ModelCatalogBuilder.catalogPathFor(configPath),
      );
    } on TomlEditException catch (e) {
      throw ConfigWriteException('无法生成有效配置：${e.message}');
    }

    final output = (hasBom ? '\uFEFF' : '') + edited.content;

    final catalogPath = ModelCatalogBuilder.catalogPathFor(configPath);
    final catalogJson = ModelCatalogBuilder.buildJson(
      active: model,
      saved: saved,
    );
    final catalogModels = (jsonDecode(catalogJson)['models'] as List).length;
    await _atomicWrite(File(catalogPath), catalogJson);

    String? backupPath;
    try {
      if (raw != output) {
        backupPath = '$configPath.bak';
        await File(backupPath).writeAsBytes(bytes, flush: true);
      }
    } catch (_) {
      // A failed backup must not block the write, but keep going.
      backupPath = null;
    }

    await _atomicWrite(file, output);
    return ApplyResult(
      changes: edited.changes,
      backupPath: backupPath,
      catalogPath: catalogPath,
      catalogCount: catalogModels,
    );
  }

  static const String proxyProviderId = 'codex_proxy';
  static const String proxyProviderName = 'Codex 本地代理';
  static const String defaultProxyHost = '127.0.0.1';
  static const int defaultProxyPort = 17890;

  /// Whether the config's active provider is the local proxy.
  static bool isProxyMode(CodexConfig config) =>
      config.exists &&
      config.error == null &&
      config.modelProvider == proxyProviderId &&
      config.providers.containsKey(proxyProviderId);

  /// Switches config.toml to proxy mode: Codex talks to the local proxy
  /// (base_url = proxyBaseUrl) for every model. The model catalog is
  /// regenerated so the Codex picker lists every saved model.
  static Future<ProxyModeResult> enableProxyMode({
    required String configPath,
    required String proxyBaseUrl,
    required List<CustomModel> saved,
    CustomModel? active,
    String? reasoningEffort,
    String proxyApiKey = '',
  }) async {
    final file = File(configPath);
    if (!file.existsSync()) {
      throw ConfigWriteException('配置文件不存在：$configPath');
    }
    final bytes = await file.readAsBytes();
    final hasBom = bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF;
    final raw = utf8.decode(bytes);
    final content = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;

    final TomlEditResult edited;
    try {
      edited = TomlEditor.applyProxyMode(
        source: content,
        proxyProviderId: proxyProviderId,
        proxyProviderName: proxyProviderName,
        proxyBaseUrl: proxyBaseUrl,
        model: active?.model ?? '',
        reasoningEffort: reasoningEffort ?? active?.reasoningEffort,
        proxyApiKey: proxyApiKey,
      );
    } on TomlEditException catch (e) {
      throw ConfigWriteException('无法生成有效配置：${e.message}');
    }

    final output = (hasBom ? '\uFEFF' : '') + edited.content;

    final catalogPath = ModelCatalogBuilder.catalogPathFor(configPath);
    final activeForCatalog = active ?? _firstModel(saved);
    var catalogModels = 0;
    if (activeForCatalog != null) {
      final catalogJson = ModelCatalogBuilder.buildJson(
        active: activeForCatalog,
        saved: saved,
      );
      catalogModels = (jsonDecode(catalogJson)['models'] as List).length;
      await _atomicWrite(File(catalogPath), catalogJson);
    }

    String? backupPath;
    try {
      if (raw != output) {
        backupPath = '$configPath.bak';
        await File(backupPath).writeAsBytes(bytes, flush: true);
      }
    } catch (_) {
      backupPath = null;
    }
    await _atomicWrite(file, output);

    return ProxyModeResult(
      enabled: true,
      changes: edited.changes,
      backupPath: backupPath,
      catalogPath: catalogPath,
      catalogCount: catalogModels,
      proxyProviderId: proxyProviderId,
    );
  }

  /// Updates only the proxy provider's base_url and access key in config.toml.
  /// Never touches `model`, `model_reasoning_effort` or the model catalog, so
  /// saving proxy settings cannot change the active model.
  static Future<ProxyModeResult> updateProxyProvider({
    required String configPath,
    required String proxyBaseUrl,
    String proxyApiKey = '',
  }) async {
    final file = File(configPath);
    if (!file.existsSync()) {
      throw ConfigWriteException('配置文件不存在：$configPath');
    }
    final bytes = await file.readAsBytes();
    final hasBom = bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF;
    final raw = utf8.decode(bytes);
    final content = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;

    final TomlEditResult edited;
    try {
      edited = TomlEditor.applyProxyProvider(
        source: content,
        proxyProviderId: proxyProviderId,
        proxyProviderName: proxyProviderName,
        proxyBaseUrl: proxyBaseUrl,
        proxyApiKey: proxyApiKey,
      );
    } on TomlEditException catch (e) {
      throw ConfigWriteException('无法生成有效配置：${e.message}');
    }
    final output = (hasBom ? '\uFEFF' : '') + edited.content;

    String? backupPath;
    try {
      if (raw != output) {
        backupPath = '$configPath.bak';
        await File(backupPath).writeAsBytes(bytes, flush: true);
      }
    } catch (_) {
      backupPath = null;
    }
    await _atomicWrite(file, output);

    return ProxyModeResult(
      enabled: true,
      changes: edited.changes,
      backupPath: backupPath,
      proxyProviderId: proxyProviderId,
    );
  }

  /// Prepares the model switching in proxy mode without changing the provider:
  /// writes the selected model into config.toml and refreshes the catalog so
  /// the Codex picker shows the saved models. The provider stays
  /// `codex_proxy` (or the proxy entry), so no new provider/key is written.
  static Future<ProxyModeResult> switchProxyModel({
    required String configPath,
    required CustomModel model,
    required List<CustomModel> saved,
    String proxyBaseUrl = '',
    String proxyApiKey = '',
  }) async {
    final file = File(configPath);
    if (!file.existsSync()) {
      throw ConfigWriteException('配置文件不存在：$configPath');
    }
    final bytes = await file.readAsBytes();
    final hasBom = bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF;
    final raw = utf8.decode(bytes);
    final content = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;

    final TomlEditResult edited;
    try {
      edited = TomlEditor.applyProxyMode(
        source: content,
        proxyProviderId: proxyProviderId,
        proxyProviderName: proxyProviderName,
        proxyBaseUrl: proxyBaseUrl.trim().isNotEmpty
            ? proxyBaseUrl.trim()
            : (_existingProxyBaseUrl(content) ?? ''),
        model: model.model,
        reasoningEffort: model.reasoningEffort,
        proxyApiKey: proxyApiKey,
      );
    } on TomlEditException catch (e) {
      throw ConfigWriteException('无法生成有效配置：${e.message}');
    }
    final output = (hasBom ? '\uFEFF' : '') + edited.content;

    final catalogPath = ModelCatalogBuilder.catalogPathFor(configPath);
    final catalogJson = ModelCatalogBuilder.buildJson(
      active: model,
      saved: saved,
    );
    final catalogModels = (jsonDecode(catalogJson)['models'] as List).length;
    await _atomicWrite(File(catalogPath), catalogJson);

    String? backupPath;
    try {
      if (raw != output) {
        backupPath = '$configPath.bak';
        await File(backupPath).writeAsBytes(bytes, flush: true);
      }
    } catch (_) {
      backupPath = null;
    }
    await _atomicWrite(file, output);

    return ProxyModeResult(
      enabled: true,
      changes: edited.changes,
      backupPath: backupPath,
      catalogPath: catalogPath,
      catalogCount: catalogModels,
      proxyProviderId: proxyProviderId,
    );
  }

  static String? _existingProxyBaseUrl(String content) {
    try {
      final map = tomlMap(content);
      final providers = map['model_providers'];
      if (providers is Map) {
        final entry = providers[proxyProviderId];
        if (entry is Map) {
          final url = '${entry['base_url'] ?? ''}'.trim();
          if (url.isNotEmpty) return url;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Restores direct mode: the provider named by [model.providerId] is written
  /// back into config.toml so Codex talks to the real upstream again.
  static Future<ProxyModeResult> disableProxyMode({
    required String configPath,
    required CustomModel model,
    required List<CustomModel> saved,
  }) async {
    final result = await setDefault(
      configPath: configPath,
      model: model,
      saved: saved,
    );
    return ProxyModeResult(
      enabled: false,
      changes: result.changes,
      backupPath: result.backupPath,
      catalogPath: result.catalogPath,
      catalogCount: result.catalogCount,
    );
  }

  static CustomModel? _firstModel(List<CustomModel> saved) =>
      saved.isEmpty ? null : saved.first;

  static Future<void> _atomicWrite(File target, String content) async {
    final temp = File('${target.path}.qc_tmp');
    try {
      await temp.writeAsString(content, flush: true);
      try {
        await temp.rename(target.path);
        return;
      } catch (_) {
        // Fall through to a direct write on platforms where rename-over fails.
      }
    } finally {
      if (temp.existsSync()) {
        try {
          temp.deleteSync();
        } catch (_) {}
      }
    }
    await target.writeAsString(content, flush: true);
  }
}
