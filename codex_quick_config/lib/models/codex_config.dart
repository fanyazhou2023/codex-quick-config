import 'dart:io';

import 'package:toml/toml.dart';

/// A provider entry from `[model_providers.<id>]`.
class ProviderConfig {
  const ProviderConfig({
    required this.id,
    this.name = '',
    this.baseUrl = '',
    this.wireApi = '',
    this.apiKey = '',
    this.envKey = '',
  });

  final String id;
  final String name;
  final String baseUrl;
  final String wireApi;
  final String apiKey;
  final String envKey;

  bool get hasBearerToken => apiKey.trim().isNotEmpty;
  bool get hasEnvKey => envKey.trim().isNotEmpty;
}

class ProfileConfig {
  const ProfileConfig({
    required this.name,
    this.model = '',
    this.modelProvider = '',
  });

  final String name;
  final String model;
  final String modelProvider;
}

/// Snapshot of the active Codex config file.
class CodexConfig {
  const CodexConfig({
    required this.path,
    required this.exists,
    this.error,
    this.model = '',
    this.modelProvider = '',
    this.reasoningEffort = '',
    this.providers = const {},
    this.profiles = const [],
    this.modifiedAt,
    this.sizeBytes,
  });

  final String path;
  final bool exists;
  final String? error;

  final String model;
  final String modelProvider;
  final String reasoningEffort;

  final Map<String, ProviderConfig> providers;
  final List<ProfileConfig> profiles;

  final DateTime? modifiedAt;
  final int? sizeBytes;

  bool get hasDefaultModel => model.trim().isNotEmpty;

  /// The provider table for the current default model, if declared explicitly.
  ProviderConfig? get activeProvider => providers[modelProvider];

  factory CodexConfig.missing(String path) =>
      CodexConfig(path: path, exists: false);

  factory CodexConfig.failure(String path, String error, {DateTime? modifiedAt}) =>
      CodexConfig(path: path, exists: true, error: error, modifiedAt: modifiedAt);

  static CodexConfig fromFile(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      return CodexConfig.missing(path);
    }

    DateTime? modifiedAt;
    int? size;
    try {
      final stat = file.statSync();
      modifiedAt = stat.modified;
      size = stat.size;
    } catch (_) {}

    try {
      final content = file.readAsStringSync();
      return CodexConfigCodec.decode(content)
          .copyMeta(path: path, modifiedAt: modifiedAt, sizeBytes: size);
    } catch (e) {
      return CodexConfig.failure(path, e.toString(), modifiedAt: modifiedAt)
          .copyMeta(path: path, modifiedAt: modifiedAt, sizeBytes: size);
    }
  }
}

extension on CodexConfig {
  CodexConfig copyMeta({
    String? path,
    DateTime? modifiedAt,
    int? sizeBytes,
  }) {
    return CodexConfig(
      path: path ?? this.path,
      exists: exists,
      error: error,
      model: model,
      modelProvider: modelProvider,
      reasoningEffort: reasoningEffort,
      providers: providers,
      profiles: profiles,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      sizeBytes: sizeBytes ?? this.sizeBytes,
    );
  }
}

/// Decodes a config.toml string into a [CodexConfig] snapshot.
class CodexConfigCodec {
  static CodexConfig decode(String content, {String path = ''}) {
    final map = tomlMap(content);

    final providers = <String, ProviderConfig>{};
    final rawProviders = map['model_providers'];
    if (rawProviders is Map) {
      rawProviders.forEach((key, value) {
        if (value is Map) {
          providers['$key'] = ProviderConfig(
            id: '$key',
            name: _str(value['name']),
            baseUrl: _str(value['base_url']),
            wireApi: _str(value['wire_api']),
            apiKey: _str(value['experimental_bearer_token']),
            envKey: _str(value['env_key']),
          );
        }
      });
    }

    final profiles = <ProfileConfig>[];
    final rawProfiles = map['profiles'];
    if (rawProfiles is Map) {
      rawProfiles.forEach((key, value) {
        if (value is Map) {
          profiles.add(
            ProfileConfig(
              name: '$key',
              model: _str(value['model']),
              modelProvider: _str(value['model_provider']),
            ),
          );
        }
      });
      profiles.sort((a, b) => a.name.compareTo(b.name));
    }

    return CodexConfig(
      path: path,
      exists: true,
      model: _str(map['model']),
      modelProvider: _str(map['model_provider']),
      reasoningEffort: _str(map['model_reasoning_effort']),
      providers: providers,
      profiles: profiles,
    );
  }

  static String _str(Object? value) => value is String ? value : '';
}

/// Thin wrapper so the codec can use the `toml` package without importing it
/// everywhere.
Map<String, dynamic> tomlMap(String content) {
  return TomlDocument.parse(content).toMap();
}

/// Masks an API key for display: `sk-rwm…cbUY`.
String maskSecret(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.length <= 8) {
    return '${trimmed.substring(0, 2)}••••';
  }
  final head = trimmed.substring(0, 6);
  final tail = trimmed.substring(trimmed.length - 4);
  return '$head••••$tail';
}
