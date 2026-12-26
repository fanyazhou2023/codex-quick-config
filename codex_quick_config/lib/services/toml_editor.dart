import 'package:toml/toml.dart';

class TomlEditException implements Exception {
  TomlEditException(this.message);
  final String message;
  @override
  String toString() => message;
}

class TomlEditResult {
  TomlEditResult(this.content, this.changes);
  final String content;
  final List<String> changes;
}

/// Performs minimal, line-based edits on a Codex `config.toml` so that all
/// unrelated content (plugins, mcp servers, marketplaces, comments…) is kept
/// byte-for-byte.
class TomlEditor {
  static TomlEditResult applyDefaultModel({
    required String source,
    required String model,
    required String providerId,
    required String providerName,
    required String baseUrl,
    required String wireApi,
    required String apiKey,
    required String reasoningEffort,
    String? modelCatalogJson,
    String? viaProviderId,
    String? viaProviderName,
    String? viaBaseUrl,
    String? viaApiKey,
  }) {
    final proxyProviderId = viaProviderId?.trim() ?? '';
    final useProxy = proxyProviderId.isNotEmpty;
    final effectiveProviderId = useProxy ? proxyProviderId : providerId;
    final effectiveProviderName = useProxy
        ? ((viaProviderName?.trim().isNotEmpty ?? false)
            ? viaProviderName!.trim()
            : 'Codex 本地代理')
        : providerName;
    final effectiveBaseUrl = useProxy ? (viaBaseUrl?.trim() ?? '') : baseUrl;
    final effectiveApiKey = useProxy ? (viaApiKey?.trim() ?? '') : apiKey;
    final effectiveWireApi = wireApi.trim().isEmpty ? 'responses' : wireApi;

    final hasCrlf = source.contains('\r\n');
    final normalized = source.replaceAll('\r\n', '\n');
    final endsWithNewline = normalized.endsWith('\n');
    var lines = normalized.split('\n');
    if (endsWithNewline) lines.removeLast();

    final before = _safeMap(source);

    lines = _setTopLevelKey(lines, 'model', model);
    lines = _setTopLevelKey(lines, 'model_provider', effectiveProviderId);
    lines = _setTopLevelKey(
      lines,
      'model_reasoning_effort',
      reasoningEffort.trim().isEmpty ? null : reasoningEffort.trim(),
    );
    lines = _setTopLevelKey(
      lines,
      'model_catalog_json',
      (modelCatalogJson == null || modelCatalogJson.trim().isEmpty)
          ? null
          : modelCatalogJson.trim(),
    );

    final providerKeys = <String, String>{
      'name': effectiveProviderName.trim().isEmpty
          ? effectiveProviderId
          : effectiveProviderName.trim(),
      if (effectiveBaseUrl.trim().isNotEmpty)
        'base_url': effectiveBaseUrl.trim(),
      if (effectiveWireApi.isNotEmpty) 'wire_api': effectiveWireApi,
      if (effectiveApiKey.trim().isNotEmpty)
        'experimental_bearer_token': effectiveApiKey.trim(),
    };
    final usesBuiltinOpenAi = !useProxy &&
        providerId == 'openai' &&
        baseUrl.trim().isEmpty &&
        apiKey.trim().isEmpty;
    if (!usesBuiltinOpenAi) {
      lines = _upsertTable(
        lines,
        ['model_providers', effectiveProviderId],
        providerKeys,
      );
    }

    lines = _upsertTable(lines, ['profiles', effectiveProviderId], {
      'model_provider': effectiveProviderId,
      'model': model,
    });

    var result = lines.join('\n');
    if (endsWithNewline) result += '\n';
    if (hasCrlf) result = result.replaceAll('\n', '\r\n');

    _validate(
      result,
      model: model,
      providerId: effectiveProviderId,
      expectProviderTable: !usesBuiltinOpenAi,
    );

    return TomlEditResult(result, _describeChanges(before, result));
  }

  /// Points Codex at the local proxy provider while keeping every other
  /// setting byte-for-byte. Used when entering proxy (hot-switch) mode.
  /// [proxyApiKey] is the proxy's own access key; non-empty writes it as
  /// `experimental_bearer_token`, empty removes it.
  ///
  /// Only the provider's address and key are touched; all other keys in the
  /// existing `[model_providers.codex_proxy]` table are preserved.
  static TomlEditResult applyProxyMode({
    required String source,
    required String proxyProviderId,
    required String proxyProviderName,
    required String proxyBaseUrl,
    required String model,
    String? reasoningEffort,
    String proxyApiKey = '',
  }) {
    final hasCrlf = source.contains('\r\n');
    final normalized = source.replaceAll('\r\n', '\n');
    final endsWithNewline = normalized.endsWith('\n');
    var lines = normalized.split('\n');
    if (endsWithNewline) lines.removeLast();

    final before = _safeMap(source);

    lines = _updateProxyProviderLines(
      lines,
      proxyProviderId: proxyProviderId,
      proxyProviderName: proxyProviderName,
      proxyBaseUrl: proxyBaseUrl,
      proxyApiKey: proxyApiKey,
    );
    lines = _setTopLevelKey(lines, 'model_provider', proxyProviderId);
    if (model.trim().isNotEmpty) {
      lines = _setTopLevelKey(lines, 'model', model.trim());
    }
    if (reasoningEffort != null && reasoningEffort.trim().isNotEmpty) {
      lines = _setTopLevelKey(lines, 'model_reasoning_effort', reasoningEffort.trim());
    }

    var result = lines.join('\n');
    if (endsWithNewline) result += '\n';
    if (hasCrlf) result = result.replaceAll('\n', '\r\n');

    final map = _safeMap(result);
    if (map['model_provider'] != proxyProviderId) {
      throw TomlEditException('校验失败：model_provider 未写入代理');
    }
    final providers = map['model_providers'];
    if (providers is! Map || providers[proxyProviderId] is! Map) {
      throw TomlEditException('校验失败：缺少 [model_providers.$proxyProviderId]');
    }
    return TomlEditResult(result, _describeChanges(before, result));
  }

  /// Updates only the proxy provider's address and access key in place. The
  /// active model, reasoning effort and all other settings stay untouched.
  static TomlEditResult applyProxyProvider({
    required String source,
    required String proxyProviderId,
    required String proxyProviderName,
    required String proxyBaseUrl,
    String proxyApiKey = '',
  }) {
    final hasCrlf = source.contains('\r\n');
    final normalized = source.replaceAll('\r\n', '\n');
    final endsWithNewline = normalized.endsWith('\n');
    var lines = normalized.split('\n');
    if (endsWithNewline) lines.removeLast();

    lines = _updateProxyProviderLines(
      lines,
      proxyProviderId: proxyProviderId,
      proxyProviderName: proxyProviderName,
      proxyBaseUrl: proxyBaseUrl,
      proxyApiKey: proxyApiKey,
    );

    var result = lines.join('\n');
    if (endsWithNewline) result += '\n';
    if (hasCrlf) result = result.replaceAll('\n', '\r\n');

    final providers = _safeMap(result)['model_providers'];
    if (providers is! Map || providers[proxyProviderId] is! Map) {
      throw TomlEditException('校验失败：缺少 [model_providers.$proxyProviderId]');
    }
    return TomlEditResult(result, const []);
  }

  static List<String> _updateProxyProviderLines(
    List<String> lines, {
    required String proxyProviderId,
    required String proxyProviderName,
    required String proxyBaseUrl,
    required String proxyApiKey,
  }) {
    final path = ['model_providers', proxyProviderId];
    final name = proxyProviderName.trim().isEmpty
        ? 'Codex 本地代理'
        : proxyProviderName.trim();
    var result = lines;
    if (_findTableIndex(result, path) == null) {
      result = _upsertTable(result, path, {
        'name': name,
        'base_url': proxyBaseUrl,
        'wire_api': 'responses',
      });
    } else {
      result = _setTableKeyIfPresent(result, path, 'name', name);
      result = _setTableKeyIfPresent(result, path, 'base_url', proxyBaseUrl);
      result = _setTableKeyIfPresent(result, path, 'wire_api', 'responses');
    }
    return _setTableKeyOrRemove(
      result,
      path,
      'experimental_bearer_token',
      proxyApiKey.trim().isEmpty ? null : proxyApiKey.trim(),
    );
  }

  static Map<String, dynamic> _safeMap(String content) {
    return TomlDocument.parse(content).toMap();
  }

  static void _validate(
    String content, {
    required String model,
    required String providerId,
    required bool expectProviderTable,
  }) {
    final Map<String, dynamic> map;
    try {
      map = TomlDocument.parse(content).toMap();
    } catch (e) {
      throw TomlEditException('修改后 TOML 解析失败：$e');
    }
    if (map['model'] != model) {
      throw TomlEditException('校验失败：model 未写入预期值');
    }
    if (map['model_provider'] != providerId) {
      throw TomlEditException('校验失败：model_provider 未写入预期值');
    }
    final providers = map['model_providers'];
    if (expectProviderTable &&
        providers is Map &&
        providers[providerId] is! Map) {
      throw TomlEditException('校验失败：缺少 [model_providers.$providerId]');
    }
  }

  static List<String> _describeChanges(
    Map<String, dynamic> before,
    String afterContent,
  ) {
    final after = _safeMap(afterContent);
    final changes = <String>[];
    void diff(String label, String key) {
      final oldValue = '${before[key] ?? ''}';
      final newValue = '${after[key] ?? ''}';
      if (oldValue != newValue) changes.add('$label：$oldValue → $newValue');
    }

    diff('默认模型', 'model');
    diff('供应商', 'model_provider');
    diff('推理强度', 'model_reasoning_effort');
    diff('模型目录(model_catalog_json)', 'model_catalog_json');
    return changes;
  }

  static String _tableHeader(List<String> parts) {
    final encoded = parts.map(_quoteKey).join('.');
    return '[$encoded]';
  }

  static String _quoteKey(String key) {
    if (RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(key) && key.isNotEmpty) {
      return key;
    }
    return _tomlString(key);
  }

  static String _tomlString(String value) {
    final buffer = StringBuffer('"');
    for (final rune in value.runes) {
      switch (rune) {
        case 0x08:
          buffer.write(r'\b');
        case 0x09:
          buffer.write(r'\t');
        case 0x0A:
          buffer.write(r'\n');
        case 0x0C:
          buffer.write(r'\f');
        case 0x0D:
          buffer.write(r'\r');
        case 0x22:
          buffer.write(r'\"');
        case 0x5C:
          buffer.write(r'\\');
        default:
          if (rune < 0x20 || rune == 0x7F) {
            buffer.write('\\u${rune.toRadixString(16).padLeft(4, '0')}');
          } else {
            buffer.writeCharCode(rune);
          }
      }
    }
    buffer.write('"');
    return buffer.toString();
  }

  static Map<int, List<String>> _sectionHeaders(List<String> lines) {
    final headers = <int, List<String>>{};
    var multi = '';
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (multi.isNotEmpty) {
        if (line.contains(multi)) multi = '';
        continue;
      }
      final triple = _tripleQuoteOpener(line);
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('[') && !trimmed.startsWith('[[ ')) {
        final match = RegExp(r'^\s*(\[\[?)(.*?)(\]\]?)\s*(?:#.*)?$').firstMatch(line);
        if (match != null) {
          final inner = match.group(2)?.trim() ?? '';
          try {
            final parts = TomlKey.parse(inner).parts.map((p) => p.name).toList();
            headers[i] = parts;
          } catch (_) {
            // Not a key we can parse; still treat as a section boundary.
            headers[i] = const ['__unparsed__'];
          }
        }
      }
      if (triple != null) multi = triple;
    }
    return headers;
  }

  static String? _tripleQuoteOpener(String line) {
    for (final delimiter in const ['"""', "'''"]) {
      final first = line.indexOf(delimiter);
      if (first < 0) continue;
      final second = line.indexOf(delimiter, first + 3);
      if (second < 0) return delimiter;
    }
    return null;
  }

  static int _topLevelEnd(List<String> lines) {
    final headers = _sectionHeaders(lines);
    if (headers.isEmpty) return lines.length;
    return headers.keys.reduce((a, b) => a < b ? a : b);
  }

  static List<String> _setTopLevelKey(
    List<String> lines,
    String key,
    String? value,
  ) {
    final end = _topLevelEnd(lines);
    final pattern = RegExp('^(\\s*)${RegExp.escape(key)}\\s*=');
    final result = List<String>.from(lines);
    for (var i = 0; i < end; i++) {
      if (pattern.hasMatch(result[i])) {
        if (value == null) {
          result.removeAt(i);
        } else {
          final indent = pattern.firstMatch(result[i])!.group(1) ?? '';
          result[i] = '$indent$key = ${_tomlString(value)}';
        }
        return result;
      }
    }
    if (value == null) return result;

    final keyPattern = RegExp(r'^\s*(?:[A-Za-z0-9_-]+|"(?:[^"\\]|\\.)*"|\x27[^\x27]*\x27)\s*=');
    var insertAt = 0;
    for (var i = 0; i < end; i++) {
      final trimmed = result[i].trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      if (keyPattern.hasMatch(result[i])) insertAt = i + 1;
    }
    result.insert(insertAt, '$key = ${_tomlString(value)}');
    return result;
  }

  static List<String> _upsertTable(
    List<String> lines,
    List<String> path,
    Map<String, String> keys,
  ) {
    var result = List<String>.from(lines);
    final headers = _sectionHeaders(result);
    int? headerIndex;
    for (final entry in headers.entries) {
      if (_samePath(entry.value, path)) {
        headerIndex = entry.key;
        break;
      }
    }

    if (headerIndex == null) {
      while (result.isNotEmpty && result.last.trim().isEmpty) {
        result.removeLast();
      }
      if (result.isNotEmpty) result.add('');
      result.add(_tableHeader(path));
      for (final entry in keys.entries) {
        result.add('${_quoteKey(entry.key)} = ${_tomlString(entry.value)}');
      }
      return result;
    }

    for (final entry in keys.entries) {
      result = _setTableKey(result, headerIndex, entry.key, entry.value);
    }
    return result;
  }

  static List<String> _setTableKey(
    List<String> lines,
    int headerIndex,
    String key,
    String value,
  ) {
    final result = List<String>.from(lines);
    final headers = _sectionHeaders(result);
    final end = headers.keys
        .where((index) => index > headerIndex)
        .fold<int>(result.length, (min, index) => index < min ? index : min);

    final pattern = RegExp('^\\s*${RegExp.escape(key)}\\s*=');
    for (var i = headerIndex + 1; i < end; i++) {
      if (pattern.hasMatch(result[i])) {
        result[i] = '${_quoteKey(key)} = ${_tomlString(value)}';
        return result;
      }
    }

    var insertAt = headerIndex + 1;
    for (var i = headerIndex + 1; i < end; i++) {
      if (result[i].trim().isNotEmpty) insertAt = i + 1;
    }
    result.insert(insertAt, '${_quoteKey(key)} = ${_tomlString(value)}');
    return result;
  }

  /// Updates [key] only when it already exists in the table; new keys are not
  /// added, so user-added fields (e.g. `supports_websockets`) stay intact.
  static List<String> _setTableKeyIfPresent(
    List<String> lines,
    List<String> path,
    String key,
    String value,
  ) {
    final result = List<String>.from(lines);
    final headerIndex = _findTableIndex(result, path);
    if (headerIndex == null) return result;
    final headers = _sectionHeaders(result);
    final end = headers.keys
        .where((index) => index > headerIndex)
        .fold<int>(result.length, (min, index) => index < min ? index : min);
    final pattern = RegExp('^\\s*${RegExp.escape(key)}\\s*=');
    for (var i = headerIndex + 1; i < end; i++) {
      if (pattern.hasMatch(result[i])) {
        result[i] = '${_quoteKey(key)} = ${_tomlString(value)}';
        return result;
      }
    }
    return result;
  }

  /// Sets [key] in the table at [path], or removes it when [value] is null.
  static List<String> _setTableKeyOrRemove(
    List<String> lines,
    List<String> path,
    String key,
    String? value,
  ) {
    if (value != null) {
      final headerIndex = _findTableIndex(lines, path);
      if (headerIndex == null) return _upsertTable(lines, path, {key: value});
      return _setTableKey(lines, headerIndex, key, value);
    }
    var result = List<String>.from(lines);
    final headerIndex = _findTableIndex(result, path);
    if (headerIndex == null) return result;
    final headers = _sectionHeaders(result);
    final end = headers.keys
        .where((index) => index > headerIndex)
        .fold<int>(result.length, (min, index) => index < min ? index : min);
    final pattern = RegExp('^\\s*${RegExp.escape(key)}\\s*=');
    for (var i = headerIndex + 1; i < end; i++) {
      if (pattern.hasMatch(result[i])) {
        result.removeAt(i);
        break;
      }
    }
    return result;
  }

  static int? _findTableIndex(List<String> lines, List<String> path) {
    for (final entry in _sectionHeaders(lines).entries) {
      if (_samePath(entry.value, path)) return entry.key;
    }
    return null;
  }

  static bool _samePath(List<String> actual, List<String> expected) {
    if (actual.length != expected.length) return false;
    for (var i = 0; i < actual.length; i++) {
      if (actual[i] != expected[i]) return false;
    }
    return true;
  }
}
