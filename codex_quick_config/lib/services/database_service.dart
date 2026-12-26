import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/custom_model.dart';
import '../models/token_usage.dart';

/// Local persistence. The database lives next to the executable so the
/// whole program folder stays self-contained and easy to maintain.
class DatabaseService {
  DatabaseService._(this._db, this.databasePath);

  final Database _db;
  final String databasePath;

  static DatabaseService? _instance;
  static DatabaseService get instance => _instance!;

  static Future<DatabaseService> open({String? pathOverride}) async {
    final path = pathOverride ?? await resolveDatabasePath();
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS custom_models (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              model TEXT NOT NULL,
              provider_id TEXT NOT NULL,
              provider_name TEXT NOT NULL DEFAULT '',
              base_url TEXT NOT NULL DEFAULT '',
              wire_api TEXT NOT NULL DEFAULT 'responses',
              api_key TEXT NOT NULL DEFAULT '',
              reasoning_effort TEXT NOT NULL DEFAULT '',
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS app_settings (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
          await _createUsageTable(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _createUsageTable(db);
          }
        },
      ),
    );
    final service = DatabaseService._(db, path);
    _instance = service;
    return service;
  }

  static Future<void> _createUsageTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS token_usage (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        created_at TEXT NOT NULL,
        model TEXT NOT NULL DEFAULT '',
        provider_id TEXT NOT NULL DEFAULT '',
        endpoint TEXT NOT NULL DEFAULT '/responses',
        stream INTEGER NOT NULL DEFAULT 1,
        input_tokens INTEGER NOT NULL DEFAULT 0,
        cached_input_tokens INTEGER NOT NULL DEFAULT 0,
        output_tokens INTEGER NOT NULL DEFAULT 0,
        reasoning_output_tokens INTEGER NOT NULL DEFAULT 0,
        total_tokens INTEGER NOT NULL DEFAULT 0,
        duration_ms INTEGER NOT NULL DEFAULT 0,
        status_code INTEGER NOT NULL DEFAULT 0,
        success INTEGER NOT NULL DEFAULT 1,
        error TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_token_usage_created
      ON token_usage (created_at)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_token_usage_model
      ON token_usage (model)
    ''');
  }

  /// Prefer the executable's folder; fall back to LocalAppData when that
  /// folder is not writable (e.g. installed under Program Files).
  static Future<String> resolveDatabasePath() async {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final probe = File(p.join(exeDir, '.qcc_write_probe'));
      probe.writeAsStringSync('ok');
      probe.deleteSync();
      return p.join(exeDir, 'codex_quick_config.db');
    } catch (_) {
      final base = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Directory.systemTemp.path;
      final dir = Directory(p.join(base, 'CodexQuickConfig'));
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return p.join(dir.path, 'codex_quick_config.db');
    }
  }

  Future<List<CustomModel>> listModels() async {
    final rows = await _db.query('custom_models', orderBy: 'updated_at DESC, id DESC');
    return rows.map(CustomModel.fromMap).toList();
  }

  Future<CustomModel> insertModel(CustomModel model) async {
    final now = DateTime.now();
    final data = model.copyWith(createdAt: now, updatedAt: now).toMap()
      ..remove('id');
    final id = await _db.insert('custom_models', data);
    return model.copyWith(
      id: id,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<void> updateModel(CustomModel model) async {
    if (model.id == null) {
      throw ArgumentError('updateModel requires an id');
    }
    final data = model.copyWith(updatedAt: DateTime.now()).toMap()..remove('id');
    await _db.update(
      'custom_models',
      data,
      where: 'id = ?',
      whereArgs: [model.id],
    );
  }

  Future<void> deleteModel(int id) async {
    await _db.delete('custom_models', where: 'id = ?', whereArgs: [id]);
  }

  Future<String?> getSetting(String key) async {
    final rows = await _db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    await _db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> insertUsage(TokenUsageRecord record) {
    return _db.insert('token_usage', record.toMap());
  }

  Future<List<TokenUsageRecord>> listUsage({
    String? model,
    DateTime? since,
    int limit = 2000,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (model != null && model.isNotEmpty) {
      where.add('model = ?');
      args.add(model);
    }
    if (since != null) {
      where.add('created_at >= ?');
      args.add(since.toUtc().toIso8601String());
    }
    final rows = await _db.query(
      'token_usage',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'created_at DESC, id DESC',
      limit: limit,
    );
    return rows.map(TokenUsageRecord.fromMap).toList();
  }

  Future<int> clearUsage() async {
    return _db.delete('token_usage');
  }

  Future<void> close() async {
    await _db.close();
    _instance = null;
  }
}
