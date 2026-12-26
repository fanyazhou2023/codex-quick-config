import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/custom_model.dart';
import 'codex_desktop_process.dart';

/// A Codex Desktop conversation whose pinned `model_provider` no longer matches
/// the provider that owns its current `model`.
///
/// Codex binds a thread to the provider it was created with. Changing only the
/// model inside an old thread keeps the old provider (and its API key), so the
/// relay answers 404 "model is not configured for any group".
class ThreadMismatch {
  const ThreadMismatch({
    required this.threadId,
    required this.title,
    required this.model,
    required this.currentProvider,
    required this.expectedProvider,
  });

  final String threadId;
  final String title;
  final String model;
  final String currentProvider;
  final String expectedProvider;

  String get label {
    final t = title.trim();
    return t.isEmpty ? threadId : t;
  }
}

class ThreadRepairResult {
  ThreadRepairResult({
    required this.repaired,
    this.backupPath,
    this.error,
    this.requiresCodexRestart = false,
  });

  final int repaired;
  final String? backupPath;
  final String? error;

  /// True when Codex Desktop is running: its in-memory copy of the thread
  /// keeps the old provider until the app is restarted.
  final bool requiresCodexRestart;
}

/// Reads and repairs Codex Desktop's thread store (`state_5.sqlite`).
class ThreadBindingService {
  static String codexHomeFor(String configPath) => p.dirname(configPath);

  static String stateDbPathFor(String configPath) =>
      p.join(codexHomeFor(configPath), 'state_5.sqlite');

  static Future<List<ThreadMismatch>> detect({
    required String configPath,
    required Map<String, String> modelProviders,
  }) async {
    final dbPath = stateDbPathFor(configPath);
    if (!File(dbPath).existsSync()) return const [];
    final normalized = <String, String>{};
    modelProviders.forEach((model, provider) {
      final m = model.trim();
      final pr = provider.trim();
      if (m.isNotEmpty && pr.isNotEmpty) normalized[m] = pr;
    });
    if (normalized.isEmpty) return const [];

    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      final rows = await db.rawQuery(
        'SELECT id, title, model, model_provider FROM threads '
        'WHERE archived = 0 AND model IS NOT NULL AND model <> "" '
        'ORDER BY updated_at DESC',
      );
      final mismatches = <ThreadMismatch>[];
      for (final row in rows) {
        final model = (row['model'] as String? ?? '').trim();
        final provider = (row['model_provider'] as String? ?? '').trim();
        final expected = normalized[model];
        if (expected == null || expected == provider) continue;
        mismatches.add(ThreadMismatch(
          threadId: row['id'] as String,
          title: row['title'] as String? ?? '',
          model: model,
          currentProvider: provider,
          expectedProvider: expected,
        ));
      }
      return mismatches;
    } finally {
      await db.close();
    }
  }

  static Future<ThreadRepairResult> repair({
    required String configPath,
    required List<ThreadMismatch> mismatches,
  }) async {
    if (mismatches.isEmpty) return ThreadRepairResult(repaired: 0);
    final dbPath = stateDbPathFor(configPath);
    final dbFile = File(dbPath);
    if (!dbFile.existsSync()) {
      return ThreadRepairResult(repaired: 0, error: '未找到 Codex 会话数据库：$dbPath');
    }

    final backupPath = await _backupStateDb(configPath, dbFile);

    Database? db;
    try {
      db = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      var repaired = 0;
      await db.transaction((txn) async {
        for (final m in mismatches) {
          final count = await txn.rawUpdate(
            'UPDATE threads SET model_provider = ? WHERE id = ? AND model = ?',
            [m.expectedProvider, m.threadId, m.model],
          );
          repaired += count;
        }
      });
      return ThreadRepairResult(
        repaired: repaired,
        backupPath: backupPath,
        requiresCodexRestart: await isCodexDesktopRunning(),
      );
    } catch (e) {
      return ThreadRepairResult(repaired: 0, backupPath: backupPath, error: '$e');
    } finally {
      await db?.close();
    }
  }

  /// Active threads that are not yet pinned to the proxy provider. In proxy
  /// mode Codex resumes each thread with its own `model_provider`, so these
  /// still call the real upstream directly and fail with 404 "模型不可用".
  static Future<List<ThreadMismatch>> detectStaleProxyThreads({
    required String configPath,
    required String proxyProviderId,
  }) async {
    final dbPath = stateDbPathFor(configPath);
    if (!File(dbPath).existsSync()) return const [];
    final target = proxyProviderId.trim();
    if (target.isEmpty) return const [];
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      final rows = await db.rawQuery(
        'SELECT id, title, model, model_provider FROM threads '
        'WHERE archived = 0 AND model_provider <> ? '
        'ORDER BY updated_at DESC',
        [target],
      );
      return [
        for (final row in rows)
          ThreadMismatch(
            threadId: row['id'] as String,
            title: row['title'] as String? ?? '',
            model: (row['model'] as String? ?? '').trim(),
            currentProvider: (row['model_provider'] as String? ?? '').trim(),
            expectedProvider: target,
          ),
      ];
    } finally {
      await db.close();
    }
  }

  /// Number of active threads whose pinned provider differs from [providerId].
  static Future<int> countActiveThreadsNotOn({
    required String configPath,
    required String providerId,
  }) async {
    final dbPath = stateDbPathFor(configPath);
    if (!File(dbPath).existsSync()) return 0;
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      final rows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM threads '
        'WHERE archived = 0 AND model_provider <> ?',
        [providerId.trim()],
      );
      return (rows.first['c'] as int?) ?? 0;
    } finally {
      await db.close();
    }
  }

  /// Re-pins every active thread to [providerId] so Codex Desktop resumes all
  /// conversations through that provider. Used when entering proxy mode: Codex
  /// keeps using each thread's own pinned `model_provider` on resume instead of
  /// the one in config.toml, so threads left on real providers would keep
  /// calling upstream directly (and fail with 404 "模型不可用").
  static Future<ThreadRepairResult> pinAllToProvider({
    required String configPath,
    required String providerId,
  }) async {
    final target = providerId.trim();
    if (target.isEmpty) return ThreadRepairResult(repaired: 0);
    final dbPath = stateDbPathFor(configPath);
    final dbFile = File(dbPath);
    if (!dbFile.existsSync()) {
      return ThreadRepairResult(repaired: 0, error: '未找到 Codex 会话数据库：$dbPath');
    }

    final backupPath = await _backupStateDb(configPath, dbFile);

    Database? db;
    try {
      db = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      var repaired = 0;
      await db.transaction((txn) async {
        repaired = await txn.rawUpdate(
          'UPDATE threads SET model_provider = ? '
          'WHERE archived = 0 AND model_provider <> ?',
          [target, target],
        );
      });
      return ThreadRepairResult(
        repaired: repaired,
        backupPath: backupPath,
        requiresCodexRestart: await isCodexDesktopRunning(),
      );
    } catch (e) {
      return ThreadRepairResult(repaired: 0, backupPath: backupPath, error: '$e');
    } finally {
      await db?.close();
    }
  }

  /// Maps model id -> provider id from the saved custom models and, as a
  /// fallback, from profiles declared in the config file.
  static Map<String, String> providerMapFor({
    required List<CustomModel> models,
    Map<String, ({String model, String providerId})> profiles = const {},
  }) {
    final map = <String, String>{};
    for (final entry in profiles.entries) {
      final model = entry.value.model.trim();
      final provider = entry.value.providerId.trim();
      if (model.isNotEmpty && provider.isNotEmpty) map[model] = provider;
    }
    for (final m in models) {
      final model = m.model.trim();
      final provider = m.providerId.trim();
      if (model.isNotEmpty && provider.isNotEmpty) map[model] = provider;
    }
    return map;
  }

  /// Whether a Codex Desktop process is running; a running app keeps the old
  /// provider in memory, so the user must restart it after a repair.
  static Future<bool> isCodexDesktopRunning() => CodexDesktopProcess.isRunning();

  /// Number of timestamped state DB backups kept in `<.codex>/backups`.
  static const int maxStateBackups = 5;

  /// Copies `state_5.sqlite` into `<.codex>/backups/` before a repair.
  ///
  /// Backups used to land next to `state_5.sqlite`, so every repair left a
  /// 320 KB `.bak` plus `-shm`/`-wal` sidecars in the Codex root. They now go
  /// into a subfolder, the oldest ones beyond [maxStateBackups] are removed
  /// (together with their sidecars), and legacy root-level backups are moved
  /// into that folder once.
  static Future<String?> _backupStateDb(String configPath, File dbFile) async {
    final home = codexHomeFor(configPath);
    final backupDir = Directory(p.join(home, 'backups'));
    try {
      if (!backupDir.existsSync()) backupDir.createSync(recursive: true);
      _migrateLegacyBackups(home, backupDir);
      final stamp = _timestamp(DateTime.now());
      final backupPath = p.join(backupDir.path, 'state_5.sqlite.qcc-$stamp.bak');
      await dbFile.copy(backupPath);
      _pruneBackups(backupDir);
      return backupPath;
    } catch (_) {
      return null;
    }
  }

  static final RegExp _backupName =
      RegExp(r'^state_5\.sqlite\.qcc-(\d{8}-\d{6})\.bak$');

  /// Moves `state_5.sqlite.qcc-*.bak` left in the Codex root by older builds
  /// into [backupDir], deleting their `-shm`/`-wal` sidecars (a plain copy of
  /// a WAL database never needs them, and an empty `-wal` only confuses).
  static void _migrateLegacyBackups(String home, Directory backupDir) {
    final dir = Directory(home);
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final m = _backupName.firstMatch(name);
      if (m == null) continue;
      final target = File(p.join(backupDir.path, name));
      try {
        if (!target.existsSync()) {
          entity.renameSync(target.path);
        } else {
          entity.deleteSync();
        }
      } catch (_) {}
      _deleteSidecars(entity.path);
    }
  }

  static void _pruneBackups(Directory backupDir) {
    final backups = <({File file, String stamp})>[];
    for (final entity in backupDir.listSync()) {
      if (entity is! File) continue;
      final m = _backupName.firstMatch(p.basename(entity.path));
      if (m == null) continue;
      backups.add((file: entity, stamp: m.group(1)!));
    }
    backups.sort((a, b) => b.stamp.compareTo(a.stamp));
    for (final old in backups.skip(maxStateBackups)) {
      try {
        old.file.deleteSync();
      } catch (_) {}
      _deleteSidecars(old.file.path);
    }
  }

  static void _deleteSidecars(String basePath) {
    for (final suffix in ['-shm', '-wal']) {
      final side = File('$basePath$suffix');
      if (side.existsSync()) {
        try {
          side.deleteSync();
        } catch (_) {}
      }
    }
  }

  static String _timestamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  /// Parses `[profiles.<name>]` blocks (model + model_provider) from a TOML
  /// source string; used to resolve providers when no saved model matches.
  static Map<String, ({String model, String providerId})> profilesFromToml(String source) {
    final out = <String, ({String model, String providerId})>{};
    final lines = const LineSplitter().convert(source);
    String? name;
    String model = '';
    String provider = '';
    void flush() {
      if (name != null && model.isNotEmpty && provider.isNotEmpty) {
        out[name] = (model: model, providerId: provider);
      }
    }

    final header = RegExp(r'^\[profiles\.(.+)\]\s*$');
    final kv = RegExp(r'^\s*([A-Za-z_]+)\s*=\s*"([^"]*)"\s*$');
    for (final line in lines) {
      final h = header.firstMatch(line.trim());
      if (h != null) {
        flush();
        name = h.group(1)!.trim().replaceAll('"', '');
        model = '';
        provider = '';
        continue;
      }
      if (line.trim().startsWith('[')) {
        flush();
        name = null;
        continue;
      }
      if (name == null) continue;
      final m = kv.firstMatch(line);
      if (m == null) continue;
      if (m.group(1) == 'model') model = m.group(2)!;
      if (m.group(1) == 'model_provider') provider = m.group(2)!;
    }
    flush();
    return out;
  }
}
