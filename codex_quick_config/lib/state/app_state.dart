import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/codex_config.dart';
import '../models/custom_model.dart';
import '../models/proxy_traffic_entry.dart';
import '../models/token_usage.dart';
import '../services/codex_config_service.dart';
import '../services/codex_desktop_process.dart';
import '../services/codex_proxy_server.dart';
import '../services/database_service.dart';
import '../services/model_catalog_builder.dart';
import '../services/thread_binding_service.dart';
import '../services/usage_service.dart';

enum AppMode { direct, proxy }

class AppState extends ChangeNotifier {
  AppState._(this._db, this._configPath, this._config, this._models) {
    _wireProxy(_proxy);
  }

  void _wireProxy(CodexProxyServer server) {
    server.onUsage = _recordProxyUsage;
    server.onTraffic = _onProxyTraffic;
    server.log = _onProxyLog;
  }

  void _onProxyLog(String message) {
    if (message.startsWith('port ') && message.contains('in use')) {
      _proxyFallbackNote =
          '端口 $_proxyPort 已被占用，代理临时改用 ${_proxy.effectivePort}；请到「代理设置」更换端口';
    }
  }

  CodexProxyServer _createProxyServer(String host, int port, String accessKey) {
    final server = CodexProxyServer(host: host, port: port);
    server.accessKey = accessKey;
    _wireProxy(server);
    return server;
  }

  /// Whether Codex Desktop is running; injectable so tests do not depend on
  /// the real machine's process state.
  Future<bool> Function() codexRunningCheck = CodexDesktopProcess.isRunning;

  final DatabaseService _db;
  String _configPath;
  CodexConfig _config;
  List<CustomModel> _models;
  List<ThreadMismatch> _threadMismatches = const [];

  bool _busy = false;
  String? _lastError;
  Timer? _watchTimer;
  DateTime? _lastSeenModified;
  DateTime? _lastSeenThreadsModified;
  bool _writing = false;

  CodexProxyServer _proxy =
      CodexProxyServer(port: CodexConfigService.defaultProxyPort);
  String _proxyHost = CodexConfigService.defaultProxyHost;
  int _proxyPort = CodexConfigService.defaultProxyPort;
  String _proxyAccessKey = '';
  String _proxyFallbackNote = '';
  List<TokenUsageRecord> _recentUsage = const [];
  int _usageRangeDays = 14;
  Timer? _usageRefreshTimer;
  DateTime? _lastUsageAt;

  /// Bumped whenever a proxied request starts, streams data or finishes, so
  /// the message log dialog can repaint without rebuilding the whole app.
  final ValueNotifier<int> proxyTrafficRevision = ValueNotifier<int>(0);

  void _onProxyTraffic(ProxyTrafficEntry entry) {
    proxyTrafficRevision.value++;
  }

  List<ProxyTrafficEntry> get proxyTraffic => _proxy.traffic;

  void clearProxyTraffic() {
    _proxy.clearTraffic();
    proxyTrafficRevision.value++;
  }

  DatabaseService get db => _db;
  String get configPath => _configPath;
  CodexConfig get config => _config;
  List<CustomModel> get models => _models;
  List<ThreadMismatch> get threadMismatches => _threadMismatches;
  bool get busy => _busy;
  String? get lastError => _lastError;
  String get databasePath => _db.databasePath;

  CodexProxyServer get proxy => _proxy;
  List<TokenUsageRecord> get recentUsage => _recentUsage;
  int get usageRangeDays => _usageRangeDays;
  DateTime? get lastUsageAt => _lastUsageAt;

  bool get proxyRunning => _proxy.isRunning;
  String get proxyBaseUrl => _proxy.baseUrl;

  /// Configured listen host (127.0.0.1 = local only, 0.0.0.0 = reachable from
  /// other machines on the network).
  String get proxyHost => _proxyHost;
  int get proxyPort => _proxyPort;
  String get proxyAccessKey => _proxyAccessKey;

  /// True when the proxy is listening on all interfaces (exposed to LAN).
  bool get proxyExposed => _proxyHost == '0.0.0.0' || _proxyHost == '::';

  /// Warning shown when a port was busy and the proxy fell back to another
  /// port; empty otherwise.
  String get proxyFallbackNote => _proxyFallbackNote;

  /// Every LAN IPv4 address of this machine (for showing external access URLs).
  List<String> get lanAddresses => List.unmodifiable(_lanAddresses);

  /// Refreshes [_lanAddresses] asynchronously; safe to call fire-and-forget.
  Future<void> refreshLanAddresses() async {
    try {
      final addresses = <String>[];
      final interfaces =
          await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          if (!addresses.contains(ip)) addresses.add(ip);
        }
      }
      _lanAddresses = addresses;
    } catch (_) {}
  }

  static List<String> _lanAddresses = const [];

  /// True when config.toml points Codex at the local proxy provider.
  bool get isProxyMode => CodexConfigService.isProxyMode(_config);

  AppMode get mode => isProxyMode ? AppMode.proxy : AppMode.direct;

  static Future<AppState> create({
    String? configOverride,
    String? databaseOverride,
    Future<bool> Function()? codexRunningCheck,
  }) async {
    final db = await DatabaseService.open(pathOverride: databaseOverride);
    String path;
    if (configOverride != null && configOverride.trim().isNotEmpty) {
      path = configOverride.trim();
    } else {
      final savedPath = await db.getSetting('config_path');
      path = (savedPath != null && savedPath.trim().isNotEmpty)
          ? savedPath
          : CodexConfigService.resolveDefaultConfigPath();
    }
    final config = CodexConfigService.read(path);
    final models = await db.listModels();
    final state = AppState._(db, path, config, models);
    if (codexRunningCheck != null) state.codexRunningCheck = codexRunningCheck;
    state._lastSeenModified = config.modifiedAt;
    await state._loadProxySettings();
    await state.refreshLanAddresses();
    await state._detectThreadMismatches();
    await state._loadUsage();
    state._syncProxyRoutes();
    if (state.isProxyMode) {
      await state._ensureProxyRunning();
      // Older builds enabled proxy mode without re-pinning existing threads;
      // surface them so the user can fix them in one click.
      await state._detectThreadMismatches();
    }
    state._startWatching();
    state._startUsageTicker();
    return state;
  }

  void _startUsageTicker() {
    _usageRefreshTimer?.cancel();
    _usageRefreshTimer = Timer.periodic(const Duration(seconds: 35), (_) async {
      await _loadUsage();
    });
  }

  Future<void> _loadUsage() async {
    try {
      final snapshot = await loadUsageSnapshot(
        _db,
        rangeDays: _usageRangeDays,
        models: _models,
      );
      final changed = snapshot.records.length != _recentUsage.length ||
          (snapshot.records.isNotEmpty &&
              _recentUsage.isNotEmpty &&
              snapshot.records.first.id != _recentUsage.first.id);
      _recentUsage = snapshot.records;
      if (changed) notifyListeners();
    } catch (_) {}
  }

  Future<void> setUsageRange(int days) async {
    if (days == _usageRangeDays) return;
    _usageRangeDays = days;
    await _loadUsage();
    notifyListeners();
  }

  UsageSummary get usageSummary => UsageService.summarize(
        _recentUsage,
        models: _models,
        days: _usageRangeDays > 0 ? _usageRangeDays : 14,
      );

  Future<void> clearUsage() async {
    await _db.clearUsage();
    _recentUsage = const [];
    notifyListeners();
  }

  Future<void> _recordProxyUsage(ProxyRequestLog entry) async {
    final now = DateTime.now();
    try {
      await _db.insertUsage(TokenUsageRecord(
        createdAt: now,
        model: entry.model,
        providerId: entry.providerId,
        endpoint: entry.endpoint,
        stream: entry.stream,
        inputTokens: entry.parsed.inputTokens,
        cachedInputTokens: entry.parsed.cachedInputTokens,
        outputTokens: entry.parsed.outputTokens,
        reasoningOutputTokens: entry.parsed.reasoningOutputTokens,
        totalTokens: entry.parsed.totalTokens,
        durationMs: entry.durationMs,
        statusCode: entry.statusCode,
        success: entry.success,
        error: entry.error,
      ));
    } catch (_) {}
    _lastUsageAt = now;
    _recentUsage = await _db.listUsage(since: _usageSince(), limit: 5000);
    notifyListeners();
  }

  DateTime? _usageSince() => _usageRangeDays > 0
      ? DateTime.now().subtract(Duration(days: _usageRangeDays))
      : null;

  void _syncProxyRoutes() {
    final routes = <ProxyRoute>[];
    for (final m in _models) {
      if (m.model.trim().isEmpty || m.baseUrl.trim().isEmpty) continue;
      routes.add(ProxyRoute(
        model: m.model,
        providerId: m.providerId,
        baseUrl: m.baseUrl,
        apiKey: m.apiKey,
        wireApi: m.wireApi,
      ));
    }
    _proxy.updateRoutes(routes);
    _proxy.defaultModel = _config.model;
  }

  Future<void> _loadProxySettings() async {
    final host = (await _db.getSetting('proxy_host'))?.trim();
    final portText = (await _db.getSetting('proxy_port'))?.trim();
    final key = (await _db.getSetting('proxy_access_key'))?.trim();
    _proxyHost = (host == null || host.isEmpty)
        ? CodexConfigService.defaultProxyHost
        : host;
    final parsedPort = int.tryParse(portText ?? '');
    _proxyPort = (parsedPort != null && parsedPort >= 1024 && parsedPort <= 65535)
        ? parsedPort
        : CodexConfigService.defaultProxyPort;
    _proxyAccessKey = (key ?? '').isEmpty ? '' : key!;
    await _applyProxyRuntimeSettings();
  }

  Future<void> _applyProxyRuntimeSettings() async {
    _proxyFallbackNote = '';
    final previousHost = _proxy.host;
    if (previousHost != _proxyHost) {
      // Changing the bind interface requires a rebind; restart if running.
      final running = _proxy.isRunning;
      await _proxy.stop();
      _proxy = _createProxyServer(_proxyHost, _proxyPort, _proxyAccessKey);
      if (running) await _proxy.start();
      return;
    }
    await _proxy.applySettings(port: _proxyPort, accessKey: _proxyAccessKey);
  }

  Future<void> _ensureProxyRunning() async {
    if (!_proxy.isRunning) {
      await _proxy.start();
      notifyListeners();
    }
  }

  /// Previews what entering proxy mode would write.
  List<String> previewProxyMode() {
    final keyNote = '（config.toml 会写入访问密钥，其它程序无密钥访问会被拒绝）';
    return [
      '当前模式：${isProxyMode ? '代理热切换' : '直接写配置'}',
      if (isProxyMode) '退出代理模式将把 model_provider 写回所选模型的真实服务商',
      '代理地址：$proxyBaseUrl（Codex 只连接本机代理，不再写各模型密钥）',
      if (_proxyAccessKey.isNotEmpty)
        '访问密钥：已设置$keyNote',
      if (_proxyAccessKey.isEmpty)
        '访问密钥：未设置（本机任意程序都可调用代理，建议到「代理设置」设置密钥）',
      '模型目录：${_models.length} 个已保存模型（在 Codex 选择器里切换即时生效，无需重启）',
    ];
  }

  /// Validates proxy server settings without persisting them.
  static String? validateProxyPort(String text) {
    final v = text.trim();
    final port = int.tryParse(v);
    if (port == null) return '端口需为数字';
    if (port < 1024 || port > 65535) return '端口范围 1024–65535';
    return null;
  }

  static String? validateProxyAccessKey(String key) {
    final v = key.trim();
    if (v.isEmpty) return null;
    if (v.length < 8) return '访问密钥至少 8 位';
    if (RegExp(r'\s').hasMatch(v)) return '访问密钥不能包含空格或换行';
    return null;
  }

  /// Saves proxy listen host / port / access key to the local DB and applies
  /// them immediately (rebinds the listener; updates config.toml when in proxy
  /// mode so Codex picks up the new URL and key on its next request).
  Future<void> saveProxySettings({
    required String host,
    required int port,
    required String accessKey,
  }) async {
    final key = accessKey.trim();
    final normalizedHost = host.trim().isEmpty
        ? CodexConfigService.defaultProxyHost
        : host.trim();
    await _db.setSetting('proxy_host', normalizedHost);
    await _db.setSetting('proxy_port', '$port');
    await _db.setSetting('proxy_access_key', key);
    _proxyHost = normalizedHost;
    _proxyPort = port;
    _proxyAccessKey = key;

    final wasRunning = _proxy.isRunning;
    await _applyProxyRuntimeSettings();
    if (wasRunning || isProxyMode) await _ensureProxyRunning();
    if (isProxyMode) {
      await _writeProxyProviderToConfig();
    }
    notifyListeners();
  }

  /// Updates `[model_providers.codex_proxy]` (base_url + key only). In proxy
  /// mode the model and reasoning effort stay untouched: switching the model
  /// is Codex's job via its picker, not a side effect of saving settings.
  Future<void> _writeProxyProviderToConfig() async {
    final hasActive = activeModel != null;
    if (!hasActive && _models.isEmpty) return;
    await CodexConfigService.updateProxyProvider(
      configPath: _configPath,
      proxyBaseUrl: proxyBaseUrl,
      proxyApiKey: _proxyAccessKey,
    );
    await reloadConfig();
  }

  /// Enables proxy mode: starts the local proxy, writes `codex_proxy` as the
  /// Codex provider, and refreshes the catalog. Takes effect for new requests
  /// without restarting Codex; existing threads keep working because the
  /// proxy routes by model name.
  Future<ProxyModeResult> enableProxyMode({CustomModel? active}) async {
    if (await codexRunningCheck()) {
      throw ConfigWriteException('检测到 Codex Desktop 正在运行，请先完全退出后再切换到代理模式');
    }
    _writing = true;
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      _syncProxyRoutes();
      await _ensureProxyRunning();
      final result = await CodexConfigService.enableProxyMode(
        configPath: _configPath,
        proxyBaseUrl: proxyBaseUrl,
        saved: _models,
        active: active ?? _models.firstOrNull,
        reasoningEffort: _config.reasoningEffort,
        proxyApiKey: _proxyAccessKey,
      );
      // Codex resumes each thread with its own pinned model_provider, not the
      // one from config.toml. Re-pin every active thread to the proxy so old
      // conversations also route through the local proxy and can hot-switch.
      await ThreadBindingService.pinAllToProvider(
        configPath: _configPath,
        providerId: CodexConfigService.proxyProviderId,
      );
      await reloadConfig();
      // Every thread now goes through the proxy; no more mismatch hints.
      _threadMismatches = const [];
      return result;
    } catch (e) {
      _lastError = e.toString();
      rethrow;
    } finally {
      _writing = false;
      _busy = false;
      notifyListeners();
    }
  }

  /// Leaves proxy mode and restores direct writes for [model].
  Future<ProxyModeResult> disableProxyMode(CustomModel model) async {
    if (await codexRunningCheck()) {
      throw ConfigWriteException('检测到 Codex Desktop 正在运行，请先完全退出后再退出代理模式');
    }
    _writing = true;
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await CodexConfigService.disableProxyMode(
        configPath: _configPath,
        model: model,
        saved: _models,
      );
      // Threads were pinned to the proxy while in proxy mode; put each active
      // thread back on the real provider that owns its model, otherwise they
      // would keep calling the (now stopped) local proxy.
      await _repinThreadsFromDirectConfig();
      await reloadConfig();
      await _proxy.stop();
      return result;
    } catch (e) {
      _lastError = e.toString();
      rethrow;
    } finally {
      _writing = false;
      _busy = false;
      notifyListeners();
    }
  }

  /// Proxy-mode "set default": writes the chosen model into config.toml and
  /// catalog, keeping Codex pointed at the local proxy. No Codex restart is
  /// needed: the next request is routed by the model name in the request.
  ///
  /// In proxy mode this is optional: switching inside Codex's own model picker
  /// already hot-switches (the proxy routes by each request's model field), so
  /// this only syncs config.toml's `model` and refreshes the catalog.
  Future<ProxyModeResult> switchProxyModel(CustomModel model) async {
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      _syncProxyRoutes();
      await _ensureProxyRunning();
      final result = await CodexConfigService.switchProxyModel(
        configPath: _configPath,
        model: model,
        saved: _models,
        proxyBaseUrl: proxyBaseUrl,
        proxyApiKey: _proxyAccessKey,
      );
      await reloadConfig();
      return result;
    } catch (e) {
      _lastError = e.toString();
      rethrow;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// After leaving proxy mode, points every thread pinned to the proxy back to
  /// the real provider of its current model (from saved models / profiles).
  Future<void> _repinThreadsFromDirectConfig() async {
    try {
      final profiles = _profileProvidersFromSource(_configPath);
      final map = ThreadBindingService.providerMapFor(
        models: _models,
        profiles: profiles,
      );
      final mismatches = await ThreadBindingService.detect(
        configPath: _configPath,
        modelProviders: map,
      );
      final stale = mismatches
          .where((m) => m.currentProvider == CodexConfigService.proxyProviderId)
          .toList();
      if (stale.isNotEmpty) {
        await ThreadBindingService.repair(
          configPath: _configPath,
          mismatches: stale,
        );
      }
    } catch (_) {}
  }

  void _startWatching() {
    _watchTimer?.cancel();
    _lastSeenThreadsModified = _threadsFileModified();
    _watchTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_writing) return;
      var changed = false;
      final file = File(_configPath);
      if (!file.existsSync()) {
        if (_config.exists) {
          await reloadConfig();
          return;
        }
      } else {
        DateTime? modified;
        try {
          modified = file.statSync().modified;
        } catch (_) {}
        if (modified != null &&
            (_lastSeenModified == null || modified.isAfter(_lastSeenModified!))) {
          _lastSeenModified = modified;
          await reloadConfig();
          return;
        }
      }
      // Codex can write the thread store (new model / provider binding) without
      // touching config.toml, so watch it separately for mismatch banner updates.
      final threadsModified = _threadsFileModified();
      if (threadsModified != null &&
          (_lastSeenThreadsModified == null ||
              threadsModified.isAfter(_lastSeenThreadsModified!))) {
        _lastSeenThreadsModified = threadsModified;
        changed = await _detectThreadMismatches();
      }
      if (changed) notifyListeners();
    });
  }

  DateTime? _threadsFileModified() {
    try {
      final dbPath = ThreadBindingService.stateDbPathFor(_configPath);
      final dbFile = File(dbPath);
      if (!dbFile.existsSync()) return null;
      var latest = dbFile.statSync().modified;
      // Codex runs SQLite in WAL mode: fresh writes may only touch -wal first.
      final wal = File('$dbPath-wal');
      if (wal.existsSync()) {
        final m = wal.statSync().modified;
        if (m.isAfter(latest)) latest = m;
      }
      // statSync modified is local wall time; compare as local DateTime.
      return latest.toLocal();
    } catch (_) {
      return null;
    }
  }

  Future<void> reloadConfig() async {
    final next = CodexConfigService.read(_configPath);
    _config = next;
    _lastSeenModified = next.modifiedAt;
    _syncProxyRoutes();
    if (isProxyMode) {
      await _ensureProxyRunning();
    }
    await _detectThreadMismatches();
    notifyListeners();
  }

  Future<void> changeConfigPath(String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return;
    _configPath = trimmed;
    await _db.setSetting('config_path', trimmed);
    await reloadConfig();
    notifyListeners();
  }

  Future<bool> _detectThreadMismatches() async {
    // Proxy mode: Codex resumes each thread with its own pinned provider, so
    // threads still pinned to a real provider bypass the local proxy and fail
    // with 404 "模型不可用". Surface them as mismatches to be re-pinned.
    if (isProxyMode) {
      try {
        final rows = await ThreadBindingService.detectStaleProxyThreads(
          configPath: _configPath,
          proxyProviderId: CodexConfigService.proxyProviderId,
        );
        final changed = !_sameMismatches(_threadMismatches, rows);
        _threadMismatches = rows;
        return changed;
      } catch (_) {
        final changed = _threadMismatches.isNotEmpty;
        _threadMismatches = const [];
        return changed;
      }
    }
    try {
      final profiles = _config.exists && _config.error == null
          ? _profileProvidersFromSource(_configPath)
          : const <String, ({String model, String providerId})>{};
      final map = ThreadBindingService.providerMapFor(
        models: _models,
        profiles: profiles,
      );
      final next = await ThreadBindingService.detect(
        configPath: _configPath,
        modelProviders: map,
      );
      final changed = !_sameMismatches(_threadMismatches, next);
      _threadMismatches = next;
      return changed;
    } catch (_) {
      final changed = _threadMismatches.isNotEmpty;
      _threadMismatches = const [];
      return changed;
    }
  }

  static bool _sameMismatches(
    List<ThreadMismatch> a,
    List<ThreadMismatch> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.threadId != y.threadId ||
          x.model != y.model ||
          x.currentProvider != y.currentProvider ||
          x.expectedProvider != y.expectedProvider) {
        return false;
      }
    }
    return true;
  }

  static Map<String, ({String model, String providerId})> _profileProvidersFromSource(
    String configPath,
  ) {
    try {
      final file = File(configPath);
      if (!file.existsSync()) return const {};
      final raw = utf8.decode(file.readAsBytesSync());
      final content = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
      return ThreadBindingService.profilesFromToml(content);
    } catch (_) {
      return const {};
    }
  }

  Future<ThreadRepairResult> repairThreadBindings() async {
    _busy = true;
    notifyListeners();
    try {
      final result = await ThreadBindingService.repair(
        configPath: _configPath,
        mismatches: _threadMismatches,
      );
      await _detectThreadMismatches();
      return result;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Repairs mismatched thread bindings, then stops and restarts Codex
  /// Desktop when it is running so its in-memory copy picks up the new
  /// provider without the user restarting anything by hand.
  Future<ThreadRepairResult> repairAndRestartCodex() async {
    final wasRunning = await CodexDesktopProcess.isRunning();
    final exePath =
        wasRunning ? await CodexDesktopProcess.runningExecutablePath() : null;
    // Stop Codex first: a running app can flush its in-memory (old) provider
    // back into state_5.sqlite on exit and undo the repair.
    if (wasRunning) {
      final stopped = await CodexDesktopProcess.stop();
      if (!stopped) {
        return ThreadRepairResult(
          repaired: 0,
          error: '无法关闭 Codex Desktop，请手动退出后再修复',
          requiresCodexRestart: true,
        );
      }
    }
    final result = await repairThreadBindings();
    if (result.error != null || result.repaired == 0) {
      if (wasRunning) {
        await CodexDesktopProcess.start(executablePath: exePath);
      }
      return result;
    }
    if (!wasRunning) return result;
    final restarted = await CodexDesktopProcess.start(executablePath: exePath);
    return ThreadRepairResult(
      repaired: result.repaired,
      backupPath: result.backupPath,
      error: result.error,
      requiresCodexRestart: !restarted,
    );
  }

  Future<CustomModel> saveModel(CustomModel model, {bool setAsDefault = false}) async {
    CustomModel saved;
    if (model.id == null) {
      saved = await _db.insertModel(model);
    } else {
      await _db.updateModel(model);
      saved = model;
    }
    _models = await _db.listModels();
    _syncProxyRoutes();
    await _detectThreadMismatches();
    if (isProxyMode) await _refreshProxyCatalog();
    notifyListeners();
    if (setAsDefault) {
      if (isProxyMode) {
        await switchProxyModel(saved);
      } else {
        await applyDefault(saved);
      }
    }
    return saved;
  }
  Future<void> deleteModel(int id) async {
    await _db.deleteModel(id);
    _models = await _db.listModels();
    _syncProxyRoutes();
    await _detectThreadMismatches();
    if (isProxyMode) await _refreshProxyCatalog();
    notifyListeners();
  }

  /// Keeps Codex's model picker (model_catalog_json) in sync with the saved
  /// presets while in proxy mode. Only rewrites the catalog file, never
  /// touches config.toml, so it works while Codex is running.
  Future<void> _refreshProxyCatalog() async {
    try {
      final file = File(_configPath);
      if (!file.existsSync()) return;
      final raw = await file.readAsString();
      String? catalogPath;
      final match = RegExp(r'^\s*model_catalog_json\s*=\s*"((?:[^"\\]|\\.)*)"',
              multiLine: true)
          .firstMatch(raw);
      if (match != null) {
        catalogPath = _unescapeTomlPath(match.group(1)!);
      }
      final preferred = _models.where((m) => m.model == _config.model);
      final target = (catalogPath != null && catalogPath.trim().isNotEmpty)
          ? catalogPath
          : ModelCatalogBuilder.catalogPathFor(_configPath);
      final json = ModelCatalogBuilder.buildJson(
        active: preferred.isNotEmpty
            ? preferred.first
            : (_models.isNotEmpty ? _models.first : null),
        saved: _models,
      );
      final outFile = File(target);
      final tmp = File('$target.qc_tmp');
      await tmp.writeAsString(json, flush: true);
      try {
        await tmp.rename(target);
      } catch (_) {
        await outFile.writeAsString(json, flush: true);
        if (tmp.existsSync()) tmp.deleteSync();
      }
    } catch (_) {}
  }

  static String _unescapeTomlPath(String raw) {
    final out = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      if (ch == r'\' && i + 1 < raw.length) {
        final next = raw[i + 1];
        if (next == r'\' || next == '"') {
          out.write(next);
          i++;
          continue;
        }
      }
      out.write(ch);
    }
    return out.toString();
  }

  Future<ApplyResult> applyDefault(CustomModel model) async {
    if (await codexRunningCheck()) {
      throw ConfigWriteException('Codex Desktop 正在运行，请先完全退出 Codex 后再设为默认');
    }
    _writing = true;
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await CodexConfigService.setDefault(
        configPath: _configPath,
        model: model,
        saved: _models,
      );
      await reloadConfig();
      return result;
    } catch (e) {
      _lastError = e.toString();
      rethrow;
    } finally {
      _writing = false;
      _busy = false;
      notifyListeners();
    }
  }

  bool isCurrentDefault(CustomModel model) {
    if (!_config.exists || _config.error != null) return false;
    if (isProxyMode) {
      // Proxy mode: config.toml only carries the model name; the provider is
      // always the local proxy, so match on the model alone.
      return model.model == _config.model;
    }
    return model.matchesDefault(
      model: _config.model,
      providerId: _config.modelProvider,
    );
  }

  CustomModel? get activeModel {
    for (final model in _models) {
      if (isCurrentDefault(model)) return model;
    }
    return null;
  }

  /// Builds an unsaved preset from whatever the config file currently uses.
  CustomModel? buildPresetFromConfig() {
    if (!_config.exists || _config.error != null) return null;
    if (!_config.hasDefaultModel) return null;
    final provider = _config.activeProvider;
    final name = (provider != null && provider.name.isNotEmpty)
        ? provider.name
        : _config.model;
    return CustomModel(
      name: name,
      model: _config.model,
      providerId: _config.modelProvider,
      providerName: provider?.name ?? '',
      baseUrl: provider?.baseUrl ?? '',
      wireApi: provider?.wireApi.isNotEmpty == true ? provider!.wireApi : 'responses',
      apiKey: provider?.apiKey ?? '',
      reasoningEffort: _config.reasoningEffort,
    );
  }

  Future<void> refreshAll() async {
    await reloadConfig();
    _models = await _db.listModels();
    await _detectThreadMismatches();
    notifyListeners();
  }

  @override
  void dispose() {
    _watchTimer?.cancel();
    _usageRefreshTimer?.cancel();
    proxyTrafficRevision.dispose();
    _proxy.stop();
    super.dispose();
  }
}
